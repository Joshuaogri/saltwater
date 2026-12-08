-- BP08 general, non-incident deployment orders.
-- BP11 remains the owner of incident dispatch and radio/CAD execution.
-- BP08 owns unit tasking authority, crew, capability gate and unit-order history.
BEGIN;

ALTER TABLE sw_police.unit_deployment ADD COLUMN bp08_request_fingerprint text;

CREATE TABLE sw_police.unit_deployment_geography_event (
 geography_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
 source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
 event_kind text NOT NULL CHECK(event_kind IN ('bound','invalidated','boundary_changed','reapproved')),
 responsibility_id uuid NOT NULL REFERENCES sw_police.unit_geographic_responsibility(responsibility_id),
 boundary_version text NOT NULL,
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 authority_ref text,
 reason text NOT NULL,
 source_ref text NOT NULL
);
CREATE INDEX unit_deployment_geography_history_idx
 ON sw_police.unit_deployment_geography_event(deployment_id,effective_tick,geography_event_id);
CREATE TRIGGER unit_deployment_geography_event_immutable
 BEFORE UPDATE OR DELETE ON sw_police.unit_deployment_geography_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_unit_history_mutation();

CREATE FUNCTION sw_police.handle_bp08_beat_deployment_geography_change()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE
 v_coverage sw_police.unit_geographic_responsibility%ROWTYPE;
 v_deployment record;
 v_event bigint;
 v_source text;
 v_key text;
BEGIN
 SELECT * INTO STRICT v_coverage
 FROM sw_police.unit_geographic_responsibility
 WHERE responsibility_id=NEW.responsibility_id;

 IF NEW.event_kind='ended' THEN
  FOR v_deployment IN
   SELECT d.deployment_id,d.unit_id,d.status
   FROM sw_police.unit_deployment d
   WHERE d.deployment_type='beat' AND d.unit_id=v_coverage.unit_id
     AND d.location_ref=v_coverage.canonical_area_ref AND d.status='active'
   FOR UPDATE
  LOOP
   v_source:='BP08:GEO-INVALIDATED:'||NEW.responsibility_event_id::text||
     ':'||v_deployment.deployment_id::text;
   v_key:=v_source;
   v_event:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_CHANGED','police','bp08:deployment:geography',1,1,
    NEW.effective_tick,0,v_key,'system:bp02-geography-revision','bp08',
    v_source,NULL,v_deployment.deployment_id,'police_operational',5
   );
   UPDATE sw_police.unit_deployment SET status='paused'
   WHERE deployment_id=v_deployment.deployment_id AND status='active';
   INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
   ) VALUES(
    v_deployment.deployment_id,v_event,'paused','active','paused',
    NEW.effective_tick,'system:bp02-geography-revision','BP02:GEOMETRY-VERSION',
    'Pause beat deployment because its effective BP02 boundary responsibility ended.',
    v_source
   );
   INSERT INTO sw_police.unit_deployment_geography_event(
    deployment_id,source_event_id,event_kind,responsibility_id,boundary_version,
    effective_tick,actor_ref,authority_ref,reason,source_ref
   ) VALUES(
    v_deployment.deployment_id,v_event,'invalidated',v_coverage.responsibility_id,
    v_coverage.boundary_version,NEW.effective_tick,'system:bp02-geography-revision',
    'BP02:GEOMETRY-VERSION','Prior geography binding invalidated by boundary handover.',v_source
   );
  END LOOP;
 ELSIF NEW.event_kind='assigned' THEN
  FOR v_deployment IN
   SELECT d.deployment_id,d.unit_id
   FROM sw_police.unit_deployment d
   WHERE d.deployment_type='beat' AND d.unit_id=v_coverage.unit_id
     AND d.location_ref=v_coverage.canonical_area_ref AND d.status='paused'
     AND EXISTS(
      SELECT 1 FROM sw_police.unit_deployment_geography_event h
      WHERE h.deployment_id=d.deployment_id AND h.event_kind='invalidated'
       AND NOT EXISTS(
        SELECT 1 FROM sw_police.unit_deployment_geography_event r
        WHERE r.deployment_id=d.deployment_id AND r.event_kind='reapproved'
         AND r.effective_tick>h.effective_tick
       )
     )
   FOR UPDATE
  LOOP
   INSERT INTO sw_police.unit_deployment_geography_event(
    deployment_id,source_event_id,event_kind,responsibility_id,boundary_version,
    effective_tick,actor_ref,authority_ref,reason,source_ref
   ) VALUES(
    v_deployment.deployment_id,NEW.source_event_id,'boundary_changed',
    v_coverage.responsibility_id,v_coverage.boundary_version,NEW.effective_tick,
    NEW.actor_ref,NEW.authority_ref,
    'New effective BP02 boundary responsibility recorded; deployment remains paused pending command reapproval.',
    NEW.source_ref
   );
  END LOOP;
 END IF;
 RETURN NEW;
END
$bp08$;

CREATE TRIGGER bp08_beat_deployment_geography_change
AFTER INSERT ON sw_police.unit_geographic_responsibility_event
FOR EACH ROW EXECUTE FUNCTION sw_police.handle_bp08_beat_deployment_geography_change();


CREATE FUNCTION sw_police.propose_unit_deployment_order(
 p_deployment_id uuid,p_unit_id text,p_deployment_type text,p_task_ref text,
 p_location_ref text,p_objective text,p_priority smallint,p_membership_ids uuid[],
 p_required_capabilities text[],p_actor_ref text,p_authority_ref text,
 p_start_tick bigint,p_planned_end_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(deployment_id uuid,status text,assigned_members integer,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE
 v_runtime sw_runtime.state%ROWTYPE; v_unit sw_police.unit_profile%ROWTYPE;
 v_existing sw_police.unit_deployment%ROWTYPE; v_event bigint; v_count integer;
 v_fingerprint text; v_coverage sw_police.unit_geographic_responsibility%ROWTYPE;
BEGIN
 IF p_deployment_id IS NULL OR p_unit_id IS NULL
 OR p_deployment_type NOT IN ('beat','shift','case_support','planned_operation','public_event',
   'specialist_assistance','reinforcement','training_exercise','emergency_redeployment')
 OR p_objective IS NULL OR length(btrim(p_objective)) NOT BETWEEN 3 AND 1000
 OR p_priority IS NULL OR p_priority NOT BETWEEN 1 AND 5
 OR p_membership_ids IS NULL OR cardinality(p_membership_ids)=0
 OR cardinality(p_membership_ids)<>(SELECT count(DISTINCT x) FROM unnest(p_membership_ids) x)
 OR p_required_capabilities IS NULL OR cardinality(p_required_capabilities)=0
 OR cardinality(p_required_capabilities)<>(SELECT count(DISTINCT x) FROM unnest(p_required_capabilities) x)
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
 OR p_start_tick IS NULL OR p_start_tick<0
 OR (p_planned_end_tick IS NOT NULL AND p_planned_end_tick<=p_start_tick)
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 unit deployment order'; END IF;

 v_fingerprint:=md5(concat_ws('|',p_deployment_id::text,p_unit_id,p_deployment_type,coalesce(p_task_ref,''),
  coalesce(p_location_ref,''),p_objective,p_priority,p_membership_ids::text,
  p_required_capabilities::text,p_actor_ref,p_authority_ref,p_start_tick,
  coalesce(p_planned_end_tick::text,''),p_source_ref));
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT:'||p_idempotency_key,0));
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:UNIT:'||p_unit_id,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'unit deployment requires running simulation and current effective tick';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_deployment WHERE idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.bp08_request_fingerprint IS DISTINCT FROM v_fingerprint THEN
   RAISE EXCEPTION 'deployment idempotency key conflicts with earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,
    (SELECT count(*)::integer FROM sw_police.unit_deployment_member m WHERE m.deployment_id=v_existing.deployment_id),
    v_existing.source_event_id;
  RETURN;
 END IF;

 SELECT * INTO v_unit FROM sw_police.unit_profile WHERE unit_id=p_unit_id FOR SHARE;
 IF NOT FOUND OR v_unit.lifecycle_state<>'active' THEN RAISE EXCEPTION 'unit is not active'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(p_unit_id,p_actor_ref,p_authority_ref,p_start_tick) THEN
  RAISE EXCEPTION 'actor does not hold BP05 command authority for this unit';
 END IF;
 IF p_deployment_type='case_support' THEN
  IF p_task_ref IS NULL OR NOT sw_police.bp08_case_support_case_is_valid(p_task_ref) THEN
   RAISE EXCEPTION 'case-support deployment requires an active, allocated BP15 case with a current owner';
  END IF;
 END IF;
 IF p_deployment_type='emergency_redeployment' THEN
  IF p_task_ref IS NULL OR NOT EXISTS(
   SELECT 1
   FROM sw_police.unit_emergency_redeployment_assessment a
   JOIN sw_police.unit_emergency_redeployment_displacement x
     ON x.replacement_deployment_id=a.replacement_deployment_id
   JOIN sw_police.unit_deployment displaced
     ON displaced.deployment_id=a.displaced_deployment_id
   JOIN sw_incident.incident incident
     ON incident.incident_ref=a.incident_ref
   WHERE a.replacement_deployment_id=p_deployment_id
     AND a.target_unit_id=p_unit_id
     AND a.incident_ref=p_task_ref
     AND a.assessed_tick<=p_start_tick
     AND a.review_due_tick>p_start_tick
     AND x.effective_tick<=p_start_tick
     AND displaced.status='reassigned'
     AND incident.status IN ('ALLOCATED','DISPATCHED','RESPONDING','ATTENDED',
       'ACTIVE_MANAGEMENT','MONITORING','REOPENED')
  ) THEN
   RAISE EXCEPTION 'emergency redeployment requires a current incident, documented risk/mitigation, displaced-task reassignment and future review tick';
  END IF;
 END IF;
 IF NOT p_required_capabilities <@ v_unit.capability_codes THEN
  RAISE EXCEPTION 'requested capability is outside the unit mandate';
 END IF;
 IF p_location_ref IS NOT NULL THEN PERFORM sw_runtime.resolve_bp02_location(p_location_ref); END IF;
 IF p_deployment_type='beat' AND (
   p_location_ref IS NULL OR NOT EXISTS(
    SELECT 1 FROM sw_police.unit_geographic_responsibility_at_tick(p_start_tick) r
    WHERE r.unit_id=p_unit_id AND r.canonical_area_ref=p_location_ref
      AND r.responsibility_type='primary'
   )
 ) THEN RAISE EXCEPTION 'beat order requires this unit primary geographic responsibility at the effective tick'; END IF;
 IF v_unit.dispatchable AND NOT EXISTS(
  SELECT 1 FROM sw_police.unit_readiness readiness
  WHERE readiness.unit_id=p_unit_id AND readiness.dispatch_eligible=true
    AND readiness.resources_ready=true
 ) THEN RAISE EXCEPTION 'dispatchable unit is not fully verified ready for personnel, supervision, resources and qualifications'; END IF;

 SELECT count(*)::integer INTO v_count
 FROM sw_police.unit_membership m
 JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
 JOIN sw_police.personnel_service_engagement service ON service.personnel_id=m.personnel_id
   AND service.is_primary AND service.service_state='active'
   AND service.effective_from_tick<=p_start_tick
   AND (service.effective_to_tick IS NULL OR service.effective_to_tick>=p_start_tick)
 WHERE m.membership_id=ANY(p_membership_ids)
   AND m.unit_id=p_unit_id AND m.membership_type='primary'
   AND m.effective_from_tick<=p_start_tick
   AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
   AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_unit_id;
 IF v_count<>cardinality(p_membership_ids) OR v_count<v_unit.minimum_crew_size THEN
  RAISE EXCEPTION 'deployment crew must be active NPC primary members and meet the unit minimum crew size';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_deployment_member dm
  JOIN sw_police.unit_deployment d ON d.deployment_id=dm.deployment_id
  WHERE dm.membership_id=ANY(p_membership_ids) AND dm.released_tick IS NULL
   AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
 ) THEN RAISE EXCEPTION 'one or more crew members are committed to another active unit deployment'; END IF;

 -- A required capability is deployable only when its BP05/BP32-approved
 -- qualification policy is present and the selected crew meets every minimum.
 IF EXISTS(
  SELECT 1 FROM unnest(p_required_capabilities) cap(code)
  WHERE NOT EXISTS(
   SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
   WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
    AND req.effective_from_tick<=p_start_tick
    AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
  )
  OR EXISTS(
   SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
   WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
    AND req.effective_from_tick<=p_start_tick
    AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
    AND (
     SELECT count(DISTINCT m.personnel_id)
     FROM sw_police.unit_membership m
     JOIN sw_police.personnel_qualification_current q
       ON q.personnel_id=m.personnel_id AND q.qualification_ref=req.qualification_ref
      AND q.verification_status='verified' AND q.currently_valid
     WHERE m.membership_id=ANY(p_membership_ids)
       AND m.unit_id=p_unit_id AND m.effective_from_tick<=p_start_tick
       AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
       AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    )<req.minimum_qualified_members
  )
 ) THEN RAISE EXCEPTION 'required capability qualification policy or qualified crew evidence is missing'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_deployment d
  WHERE d.unit_id=p_unit_id AND d.status IN
   ('authorised','issued','acknowledged','mobilising','active','paused')
 ) THEN RAISE EXCEPTION 'unit already has an active deployment order'; END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_DEPLOYMENT_PROPOSED','police','bp08:deployment:propose',1,1,
  p_start_tick,p_priority,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_deployment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_deployment(
  deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
  objective,issuing_personnel_id,authority_ref,start_tick,planned_end_tick,
  status,priority,source_event_id,idempotency_key,source_ref,bp08_request_fingerprint
 ) VALUES(
  p_deployment_id,p_unit_id,p_deployment_type,p_task_ref,p_location_ref,
  'SALTWATER_CITY_STATE',p_objective,
  (SELECT personnel_id FROM sw_police.personnel_service_current
   WHERE person_id=substring(p_actor_ref from length('officer-person:')+1)::integer LIMIT 1),
  p_authority_ref,p_start_tick,p_planned_end_tick,'proposed',p_priority,v_event,
  p_idempotency_key,p_source_ref,v_fingerprint
 );
 INSERT INTO sw_police.unit_deployment_event(
  deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
  actor_ref,authority_ref,reason,source_ref
 ) VALUES(p_deployment_id,v_event,'proposed',NULL,'proposed',p_start_tick,
  p_actor_ref,p_authority_ref,p_objective,p_source_ref);
 IF p_deployment_type='beat' THEN
  SELECT * INTO STRICT v_coverage
  FROM sw_police.unit_geographic_responsibility r
  WHERE r.unit_id=p_unit_id AND r.canonical_area_ref=p_location_ref
    AND r.responsibility_type='primary' AND r.lifecycle_state='active'
    AND r.effective_from_tick<=p_start_tick
    AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_start_tick);
  INSERT INTO sw_police.unit_deployment_geography_event(
   deployment_id,source_event_id,event_kind,responsibility_id,boundary_version,
   effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES(
   p_deployment_id,v_event,'bound',v_coverage.responsibility_id,v_coverage.boundary_version,
   p_start_tick,p_actor_ref,p_authority_ref,
   'Capture the BP02 primary boundary version governing this beat deployment.',p_source_ref
  );
 END IF;
 INSERT INTO sw_police.unit_deployment_member(
  deployment_id,membership_id,assigned_tick,role_code,source_ref
 )
 SELECT p_deployment_id,m.membership_id,p_start_tick,'task_crew',p_source_ref
 FROM sw_police.unit_membership m WHERE m.membership_id=ANY(p_membership_ids);

 RETURN QUERY SELECT p_deployment_id,'proposed'::text,v_count,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.transition_bp08_unit_deployment_order(
 p_deployment_id uuid,p_expected_status text,p_resulting_status text,
 p_actor_ref text,p_authority_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_deployment sw_police.unit_deployment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE;
 v_event bigint; v_kind text; v_coverage sw_police.unit_geographic_responsibility%ROWTYPE;
 v_reapproval_required boolean:=false;
BEGIN
 IF p_deployment_id IS NULL OR p_expected_status IS NULL OR p_resulting_status IS NULL
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 deployment transition'; END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment d
 WHERE d.deployment_id=p_deployment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'deployment order not found'; END IF;
 -- Serialize by request key and return an exact prior transition before checking
 -- current status/authority. A replay after a successful transition must not
 -- fail merely because the deployment has already moved to its new state.
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT-TRANSITION:'||p_idempotency_key,0));
 SELECT e.source_event_id INTO v_event
 FROM sw_police.unit_deployment_event e
 JOIN sw_runtime.event_work w ON w.event_id=e.source_event_id
 WHERE w.idempotency_key=p_idempotency_key
   AND e.deployment_id=p_deployment_id
   AND e.prior_status=p_expected_status
   AND e.resulting_status=p_resulting_status
   AND e.effective_tick=p_effective_tick
   AND e.actor_ref=p_actor_ref
   AND e.authority_ref=p_authority_ref
   AND e.reason=p_reason
   AND e.source_ref=p_source_ref
 ORDER BY e.deployment_event_id DESC LIMIT 1;
 IF FOUND THEN
  RETURN QUERY SELECT p_deployment_id,p_resulting_status,v_event;
  RETURN;
 END IF;
 IF v_deployment.deployment_type='incident' THEN
  RAISE EXCEPTION 'incident deployment lifecycle belongs to BP11/BP12';
 END IF;
 IF v_deployment.status<>p_expected_status THEN
  RAISE EXCEPTION 'deployment status conflict: expected %, found %',p_expected_status,v_deployment.status;
 END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(v_deployment.unit_id,p_actor_ref,p_authority_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'actor does not hold BP05 command authority for the deployed unit';
 END IF;

 IF v_deployment.deployment_type='beat'
    AND p_expected_status='paused' AND p_resulting_status='active'
    AND EXISTS(SELECT 1 FROM sw_police.unit_deployment_geography_event h
      WHERE h.deployment_id=p_deployment_id AND h.event_kind='invalidated') THEN
  SELECT * INTO v_coverage
  FROM sw_police.unit_geographic_responsibility r
  WHERE r.unit_id=v_deployment.unit_id AND r.canonical_area_ref=v_deployment.location_ref
    AND r.responsibility_type='primary' AND r.lifecycle_state='active'
    AND r.effective_from_tick<=p_effective_tick
    AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_effective_tick)
  ORDER BY r.effective_from_tick DESC LIMIT 1;
  IF NOT FOUND OR NOT EXISTS(
    SELECT 1 FROM sw_police.unit_deployment_geography_event h
    WHERE h.deployment_id=p_deployment_id AND h.event_kind='boundary_changed'
      AND h.responsibility_id=v_coverage.responsibility_id
      AND h.boundary_version=v_coverage.boundary_version
      AND h.effective_tick<=p_effective_tick
  ) THEN
   RAISE EXCEPTION 'beat deployment requires current BP02 boundary handover and command reapproval';
  END IF;
  v_reapproval_required:=true;
 END IF;
 IF NOT (
  (p_expected_status='proposed' AND p_resulting_status IN ('awaiting_approval','cancelled','rejected'))
  OR (p_expected_status='awaiting_approval' AND p_resulting_status IN ('authorised','cancelled','rejected'))
  OR (p_expected_status='authorised' AND p_resulting_status IN ('issued','cancelled','expired'))
  OR (p_expected_status='issued' AND p_resulting_status IN ('acknowledged','cancelled','expired','rejected'))
  OR (p_expected_status='acknowledged' AND p_resulting_status IN ('mobilising','cancelled','reassigned'))
  OR (p_expected_status='mobilising' AND p_resulting_status IN ('active','paused','cancelled','reassigned'))
  OR (p_expected_status='active' AND p_resulting_status IN ('paused','reassigned','stood_down','completed','cancelled','expired'))
  OR (p_expected_status='paused' AND p_resulting_status IN ('active','reassigned','stood_down','completed','cancelled','expired'))
 ) THEN RAISE EXCEPTION 'invalid BP08 deployment order state transition'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_deployment.start_tick
 THEN RAISE EXCEPTION 'deployment transition requires running simulation and valid chronology'; END IF;
 v_kind:=CASE p_resulting_status
  WHEN 'awaiting_approval' THEN 'proposed'
  WHEN 'authorised' THEN 'authorised'
  WHEN 'issued' THEN 'issued'
  WHEN 'acknowledged' THEN 'acknowledged'
  WHEN 'mobilising' THEN 'mobilising'
  WHEN 'active' THEN 'started'
  WHEN 'paused' THEN 'paused'
  WHEN 'reassigned' THEN 'reassigned'
  WHEN 'stood_down' THEN 'stood_down'
  WHEN 'completed' THEN 'completed'
  WHEN 'cancelled' THEN 'cancelled'
  WHEN 'expired' THEN 'expired'
  WHEN 'rejected' THEN 'rejected'
 END;
 v_event:=sw_runtime.submit_event_work(
  CASE WHEN p_resulting_status IN ('completed') THEN 'UNIT_DEPLOYMENT_COMPLETED'
       WHEN p_resulting_status IN ('cancelled') THEN 'UNIT_DEPLOYMENT_CANCELLED'
       ELSE 'UNIT_DEPLOYMENT_CHANGED' END,
  'police','bp08:deployment:transition',1,1,p_effective_tick,0,
  p_idempotency_key,p_actor_ref,'bp08',p_source_ref,NULL,p_deployment_id,
  'police_operational',5
 );
 UPDATE sw_police.unit_deployment
 SET status=p_resulting_status,
  actual_end_tick=CASE WHEN p_resulting_status IN ('completed','cancelled','stood_down','expired','rejected')
   THEN p_effective_tick ELSE actual_end_tick END
 WHERE unit_deployment.deployment_id=p_deployment_id;
 IF p_resulting_status IN ('completed','cancelled','stood_down','expired','rejected') THEN
  UPDATE sw_police.unit_deployment_member
  SET released_tick=p_effective_tick
  WHERE unit_deployment_member.deployment_id=p_deployment_id AND released_tick IS NULL;
 END IF;
 INSERT INTO sw_police.unit_deployment_event(
  deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
  actor_ref,authority_ref,reason,source_ref
 ) VALUES(p_deployment_id,v_event,v_kind,p_expected_status,p_resulting_status,
  p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 IF v_reapproval_required THEN
  INSERT INTO sw_police.unit_deployment_geography_event(
   deployment_id,source_event_id,event_kind,responsibility_id,boundary_version,
   effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES(
   p_deployment_id,v_event,'reapproved',v_coverage.responsibility_id,v_coverage.boundary_version,
   p_effective_tick,p_actor_ref,p_authority_ref,
   'BP05 unit command reapproved beat deployment against the current BP02 boundary version.',
   p_source_ref
  );
 END IF;
 RETURN QUERY SELECT p_deployment_id,p_resulting_status,v_event;
END
$bp08$;


-- BP06 terminal service changes must not leave a separated NPC attached to
-- an active BP08 order. Preserve a viable crew; otherwise stand the order down.
CREATE FUNCTION sw_police.reconcile_bp08_deployments_on_terminal_service()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE
 v_deployment record;
 v_remaining integer;
 v_resulting_status text;
 v_event_kind text;
 v_event bigint;
 v_reason text;
 v_source text;
 v_key text;
BEGIN
 IF NEW.event_kind<>'service_state_changed'
    OR NEW.new_state NOT IN ('separated','retired','deceased','rescinded') THEN
  RETURN NEW;
 END IF;

 FOR v_deployment IN
  SELECT d.deployment_id,d.unit_id,d.status,u.minimum_crew_size
  FROM sw_police.unit_deployment d
  JOIN sw_police.unit_deployment_member dm ON dm.deployment_id=d.deployment_id
   AND dm.released_tick IS NULL
  JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
  JOIN sw_police.unit_profile u ON u.unit_id=d.unit_id
  WHERE m.personnel_id=NEW.personnel_id
    AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
  ORDER BY d.deployment_id
  FOR UPDATE OF d
 LOOP
  UPDATE sw_police.unit_deployment_member dm
  SET released_tick=NEW.effective_tick
  FROM sw_police.unit_membership m
  WHERE dm.deployment_id=v_deployment.deployment_id
    AND dm.membership_id=m.membership_id
    AND m.personnel_id=NEW.personnel_id
    AND dm.released_tick IS NULL;

  SELECT count(*)::integer INTO v_remaining
  FROM sw_police.unit_deployment_member dm
  JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
  JOIN sw_police.personnel_service_engagement s
    ON s.personnel_id=m.personnel_id AND s.is_primary
   AND s.service_state='active'
   AND s.effective_from_tick<=NEW.effective_tick
   AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=NEW.effective_tick)
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
  WHERE dm.deployment_id=v_deployment.deployment_id
    AND dm.released_tick IS NULL
    AND m.actual_end_tick IS NULL
    AND m.effective_from_tick<=NEW.effective_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=NEW.effective_tick);

  IF v_deployment.status IN ('active','paused')
     AND v_remaining>=v_deployment.minimum_crew_size THEN
   v_resulting_status:=v_deployment.status;
   v_event_kind:='reassigned';
  ELSE
   v_resulting_status:=CASE
     WHEN v_deployment.status IN ('active','paused') THEN 'stood_down'
     ELSE 'cancelled' END;
   v_event_kind:=v_resulting_status;
   UPDATE sw_police.unit_deployment
   SET status=v_resulting_status,actual_end_tick=NEW.effective_tick
   WHERE deployment_id=v_deployment.deployment_id;
   UPDATE sw_police.unit_deployment_member
   SET released_tick=NEW.effective_tick
   WHERE deployment_id=v_deployment.deployment_id AND released_tick IS NULL;
  END IF;

  v_reason:='BP06 terminal service state '||NEW.new_state||
    ' reconciled deployment crew for personnel '||NEW.personnel_id::text;
  v_source:='BP08:TERMINAL-SERVICE:'||NEW.service_event_id::text||
    ':'||v_deployment.deployment_id::text;
  v_key:='BP08:TERMINAL-SERVICE:'||NEW.service_event_id::text||
    ':'||v_deployment.deployment_id::text;
  v_event:=sw_runtime.submit_event_work(
   'UNIT_DEPLOYMENT_CHANGED','police','bp08:deployment:terminal-service',1,1,
   NEW.effective_tick,0,v_key,'system:bp07-service-closure',
   'bp08',v_source,NULL,v_deployment.deployment_id,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment_event(
   deployment_id,source_event_id,event_kind,prior_status,resulting_status,
   effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES(
   v_deployment.deployment_id,v_event,v_event_kind,v_deployment.status,
   v_resulting_status,NEW.effective_tick,'system:bp07-service-closure',
   'BP07:TERMINAL-SERVICE',v_reason,v_source
  );
 END LOOP;
 RETURN NEW;
END
$bp08$;

CREATE TRIGGER bp08_terminal_service_deployment_reconciliation
AFTER INSERT ON sw_police.personnel_service_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reconcile_bp08_deployments_on_terminal_service();

REVOKE ALL ON FUNCTION sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text),
 sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text),
 sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)
 TO sw_game_command;

COMMENT ON FUNCTION sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text) IS
 'BP08 non-incident unit deployment order writer. Requires current BP05 unit command, active NPC primary post holders, minimum crew, verified capability qualifications and BP02-resolved location; incident deployments remain BP11-owned.';
COMMIT;
