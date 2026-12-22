-- BP08 controlled operational status and unit lifecycle/dissolution gates.
BEGIN;

CREATE TABLE sw_police.unit_lifecycle_event (
 unit_lifecycle_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 event_kind text NOT NULL CHECK(event_kind IN ('suspended','reactivated','closed')),
 prior_state text NOT NULL CHECK(prior_state IN ('active','suspended','closed')),
 resulting_state text NOT NULL CHECK(resulting_state IN ('active','suspended','closed')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL, authority_ref text NOT NULL, reason text NOT NULL, source_ref text NOT NULL
);
CREATE TRIGGER unit_lifecycle_event_immutable
 BEFORE UPDATE OR DELETE ON sw_police.unit_lifecycle_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_unit_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('UNIT_SUSPENDED','BP08 operational unit suspended'),
 ('UNIT_REACTIVATED','BP08 operational unit reactivated'),
 ('UNIT_CLOSED','BP08 operational unit closed after dissolution checks')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.set_unit_operational_status(
 p_unit_id text,p_status text,p_actor_ref text,p_authority_ref text,p_reason text,
 p_location_ref text,p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(unit_id text,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_unit sw_police.unit_profile%ROWTYPE; v_event bigint; v_prior sw_police.unit_status_event%ROWTYPE;
BEGIN
 IF p_unit_id IS NULL OR p_status NOT IN ('available','committed','deployed','unavailable','out_of_service','training','administrative')
 OR p_actor_ref IS NULL OR p_authority_ref IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 unit status command'; END IF;
 SELECT * INTO v_unit FROM sw_police.unit_profile u WHERE u.unit_id=p_unit_id FOR UPDATE;
 IF NOT FOUND OR v_unit.lifecycle_state='closed' THEN RAISE EXCEPTION 'unit is not operationally active'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR p_effective_tick<v_runtime.world_tick
 THEN RAISE EXCEPTION 'unit status changes require running simulation and current tick'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(p_unit_id,p_actor_ref,p_authority_ref,p_effective_tick)
 THEN RAISE EXCEPTION 'actor and authority reference do not match current BP05 unit command'; END IF;
 IF p_location_ref IS NOT NULL THEN PERFORM sw_runtime.resolve_bp02_location(p_location_ref); END IF;
 SELECT e.* INTO v_prior FROM sw_police.unit_status_event e
 JOIN sw_runtime.event_work w ON w.event_id=e.source_event_id
 WHERE w.idempotency_key=p_idempotency_key AND e.unit_id=p_unit_id
  AND e.status=p_status AND e.actor_ref=p_actor_ref AND e.reason=p_reason
  AND e.source_ref=p_source_ref;
 IF FOUND THEN RETURN QUERY SELECT p_unit_id,p_status,v_prior.source_event_id; RETURN; END IF;
 v_event:=sw_runtime.submit_event_work('UNIT_STATUS_CHANGED','police','bp08:unit-status:set',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,NULL,NULL::uuid,'police_operational',5);
 INSERT INTO sw_police.unit_status_event(
  unit_id,status,effective_tick,source_event_id,actor_ref,reason,location_ref,source_ref
 ) VALUES(p_unit_id,p_status,p_effective_tick,v_event,p_actor_ref,p_reason,p_location_ref,p_source_ref);
 RETURN QUERY SELECT p_unit_id,p_status,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.bp08_parent_command_authority_matches_unit(
 p_unit_id text,p_actor_ref text,p_authority_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path=pg_catalog,sw_police
AS $bp08$
DECLARE
 v_parent_component_id text;
 v_actor_person_id integer;
BEGIN
 IF p_unit_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_authority_ref IS NULL OR p_tick IS NULL OR p_tick<0 THEN
  RETURN false;
 END IF;
 v_actor_person_id:=substring(p_actor_ref FROM length('officer-person:')+1)::integer;
 SELECT parent_component_id INTO v_parent_component_id
 FROM sw_police.current_organisation_component
 WHERE component_id=p_unit_id AND component_type='unit';
 IF v_parent_component_id IS NULL THEN RETURN false; END IF;

 RETURN EXISTS(
  SELECT 1
  FROM sw_police.authorised_post ap
  JOIN sw_police.career_post_appointment cpa ON cpa.post_id=ap.post_id
  JOIN sw_police.career_episode ce ON ce.career_id=cpa.career_id
   AND ce.personnel_id=cpa.personnel_id AND ce.player_id IS NULL
   AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement service
   ON service.personnel_id=cpa.personnel_id AND service.is_primary
   AND service.service_state='active'
   AND service.effective_from_tick<=p_tick
   AND (service.effective_to_tick IS NULL OR service.effective_to_tick>=p_tick)
  JOIN sw_police.personnel personnel ON personnel.personnel_id=cpa.personnel_id
  WHERE ap.position_id='SWPS-POS-DIVDIRECTOR'
    AND sw_police.authorised_post_component_owner_at(ap.post_id,p_tick)=v_parent_component_id
    AND ap.post_id=p_authority_ref
    AND personnel.person_id=v_actor_person_id
    AND cpa.appointment_type='substantive'
    AND cpa.effective_from_tick<=p_tick
    AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_tick)
 );
END
$bp08$;

CREATE FUNCTION sw_police.change_unit_lifecycle_state(
 p_unit_id text,p_new_state text,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(unit_id text,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_unit sw_police.unit_profile%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE;
 v_event bigint; v_kind text; v_code text;
BEGIN
 IF p_unit_id IS NULL OR p_new_state NOT IN ('active','suspended','closed')
 OR p_actor_ref IS NULL OR p_authority_ref IS NULL OR p_reason IS NULL
 OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000 OR p_source_ref IS NULL
 OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 unit lifecycle command'; END IF;
 SELECT * INTO v_unit FROM sw_police.unit_profile u WHERE u.unit_id=p_unit_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'unit not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR p_effective_tick<v_runtime.world_tick
 THEN RAISE EXCEPTION 'unit lifecycle changes require running simulation and current tick'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(p_unit_id,p_actor_ref,p_authority_ref,p_effective_tick)
    AND NOT (p_new_state='closed' AND sw_police.bp08_parent_command_authority_matches_unit(
      p_unit_id,p_actor_ref,p_authority_ref,p_effective_tick
    )) THEN
  RAISE EXCEPTION 'unit lifecycle change requires current BP05 unit command or parent division command authority';
 END IF;
 IF v_unit.lifecycle_state=p_new_state THEN
  RETURN QUERY SELECT p_unit_id,p_new_state,
   (SELECT e.source_event_id FROM sw_police.unit_lifecycle_event e
    WHERE e.unit_id=p_unit_id AND e.resulting_state=p_new_state
    ORDER BY e.unit_lifecycle_event_id DESC LIMIT 1); RETURN;
 END IF;
 IF v_unit.lifecycle_state='closed' THEN RAISE EXCEPTION 'closed unit cannot be reactivated'; END IF;
 IF p_new_state='suspended' AND EXISTS(
  SELECT 1 FROM sw_police.unit_deployment d
  WHERE d.unit_id=p_unit_id AND d.status IN
   ('proposed','awaiting_approval','authorised','issued','acknowledged','mobilising','active','paused')
 ) THEN
  RAISE EXCEPTION 'unit cannot suspend while unresolved deployments remain; stand down, cancel or reassign them first';
 END IF;
 IF p_new_state='closed' THEN
  IF EXISTS(SELECT 1 FROM sw_police.unit_deployment d WHERE d.unit_id=p_unit_id
    AND d.status IN ('proposed','awaiting_approval','authorised','issued','acknowledged','mobilising','active','paused'))
  OR EXISTS(SELECT 1 FROM sw_police.unit_temporary_attachment a WHERE
    (a.home_unit_id=p_unit_id OR a.host_unit_id=p_unit_id) AND a.lifecycle_state IN ('active','suspended'))
  OR EXISTS(SELECT 1 FROM sw_police.unit_geographic_responsibility r
    WHERE r.unit_id=p_unit_id AND r.lifecycle_state='active'
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_effective_tick))
  OR EXISTS(SELECT 1 FROM sw_police.authorised_post ap
    WHERE sw_police.authorised_post_component_owner_at(ap.post_id,p_effective_tick)=p_unit_id
      AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,p_effective_tick,NULL)='filled')
  OR EXISTS(SELECT 1 FROM sw_police.duty_roster_plan rp WHERE rp.unit_id=p_unit_id
    AND rp.lifecycle_state IN ('authorised','published'))
  THEN RAISE EXCEPTION 'unit cannot close while deployments, attachments, geographic coverage, filled posts or authorised rosters remain'; END IF;
 END IF;
 v_kind:=CASE p_new_state WHEN 'suspended' THEN 'suspended' WHEN 'active' THEN 'reactivated' ELSE 'closed' END;
 v_code:=CASE p_new_state WHEN 'suspended' THEN 'UNIT_SUSPENDED' WHEN 'active' THEN 'UNIT_REACTIVATED' ELSE 'UNIT_CLOSED' END;
 v_event:=sw_runtime.submit_event_work(v_code,'police','bp08:unit-lifecycle:change',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,NULL,NULL::uuid,'police_operational',5);
 UPDATE sw_police.unit_profile u SET lifecycle_state=p_new_state WHERE u.unit_id=p_unit_id;
 INSERT INTO sw_police.unit_lifecycle_event(
  unit_id,source_event_id,event_kind,prior_state,resulting_state,effective_tick,
  actor_ref,authority_ref,reason,source_ref
 ) VALUES(p_unit_id,v_event,v_kind,v_unit.lifecycle_state,p_new_state,p_effective_tick,
  p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 IF p_new_state IN ('suspended','closed') THEN
  INSERT INTO sw_police.unit_status_event(
   unit_id,status,effective_tick,source_event_id,actor_ref,reason,location_ref,source_ref
  ) VALUES(p_unit_id,'out_of_service',p_effective_tick,v_event,p_actor_ref,p_reason,NULL,p_source_ref);
 END IF;
 RETURN QUERY SELECT p_unit_id,p_new_state,v_event;
END
$bp08$;

COMMENT ON FUNCTION sw_police.change_unit_lifecycle_state(text,text,text,text,text,text,text,bigint) IS
 'Controlled BP08 lifecycle transition. Suspension refuses unresolved deployments. Closure refuses unresolved deployments, active temporary attachments, active geographic responsibility, filled authorised posts and authorised/published rosters. All successful transitions require current BP05 command authority, a running player-present simulation tick and append-only event provenance.';
REVOKE ALL ON sw_police.unit_lifecycle_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_lifecycle_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.set_unit_operational_status(text,text,text,text,text,text,text,text,bigint),
 sw_police.change_unit_lifecycle_state(text,text,text,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.set_unit_operational_status(text,text,text,text,text,text,text,text,bigint),
 sw_police.change_unit_lifecycle_state(text,text,text,text,text,text,text,bigint)
 TO sw_game_command;
COMMIT;
