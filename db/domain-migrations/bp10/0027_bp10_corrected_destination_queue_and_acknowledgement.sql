BEGIN;
SET LOCAL ROLE sw_police_owner;

CREATE TABLE sw_police.dispatch_route_update_queue (
 update_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
 assessment_id uuid NOT NULL REFERENCES sw_police.dispatch_route_assessment(assessment_id),
 incident_id integer NOT NULL CHECK(incident_id>0),
 unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
 location_id bigint NOT NULL,
 location_ref text NOT NULL,
 location_type text NOT NULL,
 actor_ref text NOT NULL,
 authority_ref text NOT NULL,
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^dispatch-route-correction:[a-f0-9]{40}$'),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX dispatch_route_update_queue_deployment_tick_idx
 ON sw_police.dispatch_route_update_queue(deployment_id,effective_tick DESC,created_at DESC);

CREATE TABLE sw_police.dispatch_route_update_acknowledgement (
 acknowledgement_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 update_id uuid NOT NULL REFERENCES sw_police.dispatch_route_update_queue(update_id),
 deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
 assessment_id uuid NOT NULL REFERENCES sw_police.dispatch_route_assessment(assessment_id),
 membership_id uuid NOT NULL,
 person_id integer NOT NULL CHECK(person_id>0),
 actor_ref text NOT NULL,
 authority_ref text NOT NULL,
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 event_id bigint NOT NULL,
 idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^dispatch-route-ack:[a-f0-9]{40}$'),
 acknowledged_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(update_id,membership_id)
);
CREATE INDEX dispatch_route_update_ack_deployment_idx
 ON sw_police.dispatch_route_update_acknowledgement(deployment_id,effective_tick DESC);

CREATE FUNCTION sw_police.reject_dispatch_route_update_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,sw_police
AS $bp10_route_update$
BEGIN RAISE EXCEPTION 'dispatch route update history is append-only'; END
$bp10_route_update$;
CREATE TRIGGER dispatch_route_update_queue_append_only
BEFORE UPDATE OR DELETE ON sw_police.dispatch_route_update_queue
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_route_update_mutation();
CREATE TRIGGER dispatch_route_update_ack_append_only
BEFORE UPDATE OR DELETE ON sw_police.dispatch_route_update_acknowledgement
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_route_update_mutation();

CREATE FUNCTION sw_police.record_dispatch_route_correction(
 p_deployment_id uuid,p_incident_id integer,p_unit_id text,p_actor_ref text,
 p_effective_tick bigint,p_evidence jsonb,p_idempotency_key text,p_location_ref text,
 p_location_type text,p_raw_description text,p_confidence text,p_source_ref text
) RETURNS TABLE(update_id uuid,assessment_id uuid,location_id bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_incident,sw_geo
AS $bp10_correction$
DECLARE
 v_runtime sw_runtime.state%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_incident_ref text; v_incident_status text;
 v_prior sw_police.dispatch_route_update_queue%ROWTYPE;
 v_spatial_id integer; v_spatial_id integer; v_location_id bigint; v_assessment record; v_route_key text;
BEGIN
 IF p_deployment_id IS NULL OR p_incident_id IS NULL OR p_incident_id<1
    OR p_unit_id IS NULL OR length(trim(p_unit_id))=0 OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_location_ref IS NULL OR length(trim(p_location_ref))=0
    OR p_location_type IS DISTINCT FROM 'canonical_spatial'
    OR p_raw_description IS NULL OR length(trim(p_raw_description))=0
    OR p_confidence IS NULL OR p_source_ref IS NULL OR length(trim(p_source_ref))=0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^dispatch-route-correction:[a-f0-9]{40}$' THEN
  RAISE EXCEPTION 'invalid corrected dispatch destination request';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR v_runtime.world_tick<>p_effective_tick THEN
  RAISE EXCEPTION 'route correction requires the current running player-present tick';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=p_deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.unit_id<>p_unit_id
    OR v_deployment.status NOT IN ('authorised','issued','acknowledged','mobilising','active','paused')
    OR v_deployment.start_tick>p_effective_tick THEN
  RAISE EXCEPTION 'corrected destination must reference the matching active deployment';
 END IF;
 SELECT incident_ref,status INTO v_incident_ref,v_incident_status
 FROM sw_incident.incident WHERE incident_id=p_incident_id;
 IF NOT FOUND OR v_deployment.task_ref IS DISTINCT FROM v_incident_ref
    OR v_incident_status IN ('CLOSED','CANCELLED','DUPLICATE_LINKED') THEN
  RAISE EXCEPTION 'corrected destination incident does not match the active deployment';
 END IF;
 IF p_actor_ref LIKE 'officer-person:%' THEN
  IF NOT sw_police.bp08_command_authority_matches_unit(v_deployment.unit_id,p_actor_ref,v_deployment.authority_ref,p_effective_tick) THEN
   RAISE EXCEPTION 'corrected destination actor lacks BP05 unit command authority';
  END IF;
 ELSIF v_deployment.authority_ref IS DISTINCT FROM
       'npc-director-authority:'||substring(p_actor_ref from length('npc-director:')+1) THEN
  RAISE EXCEPTION 'corrected destination NPC Director authority does not match';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_deployment_event e
               WHERE e.deployment_id=p_deployment_id AND e.event_kind='authorised' AND e.actor_ref=p_actor_ref) THEN
  RAISE EXCEPTION 'corrected destination actor does not match deployment authorisation';
 END IF;
 SELECT a.spatial_id INTO v_spatial_id
 FROM sw_geo.bp02_address a
 WHERE a.source_id=p_location_ref
   AND a.operational_status='ACTIVE_IN_GAME'
   AND a.record->>'canonical'='true';
 IF NOT FOUND OR v_spatial_id IS NULL THEN
  RAISE EXCEPTION 'corrected destination must resolve to an active canonical BP02 address';
 END IF;
 SELECT a.spatial_id INTO v_spatial_id
 FROM sw_geo.bp02_address a
 WHERE a.source_id=p_location_ref
   AND a.operational_status='ACTIVE_IN_GAME'
   AND a.record->>'canonical'='true';
 IF NOT FOUND OR v_spatial_id IS NULL THEN
  RAISE EXCEPTION 'corrected destination must resolve to an active canonical BP02 address';
 END IF;
 SELECT * INTO v_prior FROM sw_police.dispatch_route_update_queue
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF (v_prior.deployment_id,v_prior.incident_id,v_prior.unit_id,v_prior.location_ref,v_prior.actor_ref,v_prior.effective_tick)
   IS DISTINCT FROM (p_deployment_id,p_incident_id,p_unit_id,p_location_ref,p_actor_ref,p_effective_tick) THEN
   RAISE EXCEPTION 'route correction idempotency key conflicts with prior update';
  END IF;
  RETURN QUERY SELECT v_prior.update_id,v_prior.assessment_id,v_prior.location_id,true; RETURN;
 END IF;
 v_location_id:=sw_incident.add_incident_location(
  p_incident_id,'primary','canonical_spatial',p_location_ref,v_spatial_id,p_raw_description,p_confidence,
  p_actor_ref,v_deployment.authority_ref,p_source_ref,p_source_ref||':address',p_idempotency_key||':location'
 );
 v_route_key:='dispatch-route:'||right(p_idempotency_key,40);
 SELECT * INTO v_assessment FROM sw_police.record_dispatch_route_assessment(
  p_deployment_id,p_incident_id,p_unit_id,p_actor_ref,p_effective_tick,p_evidence,v_route_key
 );
 INSERT INTO sw_police.dispatch_route_update_queue(
  deployment_id,assessment_id,incident_id,unit_id,location_id,location_ref,location_type,
  actor_ref,authority_ref,effective_tick,idempotency_key
 ) VALUES (
  p_deployment_id,v_assessment.assessment_id,p_incident_id,p_unit_id,v_location_id,p_location_ref,
  'canonical_spatial',p_actor_ref,v_deployment.authority_ref,p_effective_tick,p_idempotency_key
 ) RETURNING dispatch_route_update_queue.update_id INTO update_id;
 assessment_id:=v_assessment.assessment_id; location_id:=v_location_id; replayed:=false; RETURN NEXT;
END
$bp10_correction$;

CREATE FUNCTION sw_police.acknowledge_dispatch_route_update(
 p_update_id uuid,p_actor_ref text,p_authority_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(acknowledgement_id uuid,event_id bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_incident,sw_auth
AS $bp10_ack$
DECLARE
 v_runtime sw_runtime.state%ROWTYPE;
 v_update sw_police.dispatch_route_update_queue%ROWTYPE;
 v_prior sw_police.dispatch_route_update_acknowledgement%ROWTYPE;
 v_person_id integer; v_membership_id uuid; v_event_id bigint;
 p_assessment_id uuid; current_route record; v_latest_assessment uuid;
BEGIN
 IF p_update_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0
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
  IF v_prior.update_id<>p_update_id OR v_prior.actor_ref<>p_actor_ref OR v_prior.effective_tick<>p_effective_tick THEN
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
  'BP11:route-update-ack:'||p_update_id::text,p_update_id::text,v_update.unit_id,
  v_membership_id::text,NULL,'Assigned deployment crew acknowledged the corrected destination route.',
  p_idempotency_key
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
$bp10_ack$;

REVOKE ALL ON TABLE sw_police.dispatch_route_update_queue,
 sw_police.dispatch_route_update_acknowledgement FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON TABLE sw_police.dispatch_route_update_queue,
 sw_police.dispatch_route_update_acknowledgement TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_dispatch_route_correction(uuid,integer,text,text,bigint,jsonb,text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_route_correction(uuid,integer,text,text,bigint,jsonb,text,text,text,text,text,text),
 sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint) TO sw_game_command;
COMMIT;
