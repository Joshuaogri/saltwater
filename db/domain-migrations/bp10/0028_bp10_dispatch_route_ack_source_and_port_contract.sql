BEGIN;
SET LOCAL ROLE sw_police_owner;
DROP FUNCTION sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint);
CREATE FUNCTION sw_police.acknowledge_dispatch_route_update(
 p_update_id uuid,p_actor_ref text,p_authority_ref text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(acknowledgement_id uuid,event_id bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_incident,sw_auth
AS $bp10_ack_v2$
DECLARE
 v_runtime sw_runtime.state%ROWTYPE;
 v_update sw_police.dispatch_route_update_queue%ROWTYPE;
 v_prior sw_police.dispatch_route_update_acknowledgement%ROWTYPE;
 v_person_id integer; v_membership_id uuid; v_event_id bigint;
 p_assessment_id uuid; current_route record; v_latest_assessment uuid;
BEGIN
 IF p_update_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0
    OR p_source_ref IS NULL OR length(trim(p_source_ref))=0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^dispatch-route-ack:[a-f0-9]{40}$'
    OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid corrected route acknowledgement';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_update_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR v_runtime.world_tick<>p_effective_tick THEN
  RAISE EXCEPTION 'route acknowledgement requires the exact current running player-present tick';
 END IF;
 SELECT * INTO v_update FROM sw_police.dispatch_route_update_queue
 WHERE update_id=p_update_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'corrected route update not found'; END IF;
 IF v_update.authority_ref IS DISTINCT FROM p_authority_ref THEN
  RAISE EXCEPTION 'route acknowledgement authority does not match the issued update';
 END IF;
 IF v_update.effective_tick>p_effective_tick THEN
  RAISE EXCEPTION 'crew cannot acknowledge a route update before it was issued';
 END IF;
 p_assessment_id:=v_update.assessment_id;
 SELECT a.assessment_id INTO current_route
 FROM sw_police.dispatch_route_assessment a WHERE a.assessment_id=p_assessment_id;
 IF current_route.assessment_id IS NULL THEN RAISE EXCEPTION 'corrected route assessment is missing'; END IF;
 SELECT a.assessment_id INTO v_latest_assessment
 FROM sw_police.dispatch_route_assessment a
 WHERE a.deployment_id=v_update.deployment_id
 ORDER BY a.effective_tick DESC,a.recorded_at DESC,a.assessment_id DESC LIMIT 1;
 IF v_latest_assessment IS DISTINCT FROM current_route.assessment_id THEN
  RAISE EXCEPTION 'crew can acknowledge only the latest corrected route';
 END IF;
 SELECT * INTO v_prior FROM sw_police.dispatch_route_update_acknowledgement
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.update_id<>p_update_id OR v_prior.actor_ref<>p_actor_ref
     OR v_prior.effective_tick<>p_effective_tick OR v_prior.assessment_id<>p_assessment_id THEN
   RAISE EXCEPTION 'route acknowledgement idempotency key conflicts with prior acknowledgement';
  END IF;
  RETURN QUERY SELECT v_prior.acknowledgement_id,v_prior.event_id,true; RETURN;
 END IF;
 v_person_id:=substring(p_actor_ref from length('officer-person:')+1)::integer;
 SELECT dm.membership_id INTO v_membership_id
 FROM sw_police.unit_deployment_member dm
 JOIN sw_police.unit_membership m USING(membership_id)
 JOIN sw_police.personnel_service_current service USING(personnel_id)
 WHERE dm.deployment_id=v_update.deployment_id
   AND service.person_id=v_person_id
   AND dm.assigned_tick<=p_effective_tick
   AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
   AND m.effective_from_tick<=p_effective_tick
   AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
   AND service.service_state IN ('active','probationary')
   AND NOT sw_auth.is_player_person_bound(service.person_id)
 ORDER BY dm.assigned_tick DESC LIMIT 1;
 IF NOT FOUND THEN RAISE EXCEPTION 'only a currently assigned deployment crew member may acknowledge the corrected route'; END IF;
 IF EXISTS(SELECT 1 FROM sw_police.dispatch_route_update_acknowledgement a
           WHERE a.update_id=p_update_id AND a.membership_id=v_membership_id) THEN
  RAISE EXCEPTION 'deployment crew member has already acknowledged this corrected route';
 END IF;
 v_event_id:=sw_incident.record_operational_timeline_event(
  v_update.incident_id,'DISPATCH_ROUTE_UPDATE_ACKNOWLEDGED',p_actor_ref,p_authority_ref,
  p_source_ref,p_update_id::text,v_update.unit_id,v_membership_id::text,NULL,
  'Assigned deployment crew acknowledged the corrected destination route.',p_idempotency_key
 );
 INSERT INTO sw_police.dispatch_route_update_acknowledgement(
  update_id,deployment_id,assessment_id,membership_id,person_id,actor_ref,authority_ref,
  effective_tick,event_id,idempotency_key
 ) VALUES (
  p_update_id,v_update.deployment_id,v_update.assessment_id,v_membership_id,v_person_id,
  p_actor_ref,p_authority_ref,p_effective_tick,v_event_id,p_idempotency_key
 ) RETURNING dispatch_route_update_acknowledgement.acknowledgement_id
 INTO acknowledgement_id;
 event_id:=v_event_id; replayed:=false; RETURN NEXT;
END
$bp10_ack_v2$;
REVOKE ALL ON FUNCTION sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,text,bigint)
 TO sw_game_command;
COMMIT;
