-- BP08 controlled non-incident deployment orders against the installed BP02/BP06/BP07 contracts.
-- Beat, incident, case-support and emergency redeployment remain closed until their
-- respective geography/incident owner interfaces are installed.
BEGIN;

ALTER TABLE sw_police.unit_deployment
  ADD COLUMN bp08_request_fingerprint text;

CREATE FUNCTION sw_police.bp08_command_authority_matches_unit(
  p_unit_id text,p_actor_ref text,p_authority_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth
AS $bp08_authority$
  SELECT EXISTS (
    SELECT 1
    FROM sw_police.personnel actor
    JOIN sw_police.unit_command_roles_at_tick(p_tick) role
      ON role.unit_id=p_unit_id
     AND role.substantive_holder_personnel_id=actor.personnel_id
     AND role.substantive_position_appointment_id::text=p_authority_ref
    WHERE actor.person_id=substring(p_actor_ref FROM length('officer-person:')+1)::integer
      AND p_actor_ref ~ '^officer-person:[1-9][0-9]*
$bp08_authority$;

CREATE FUNCTION sw_police.propose_unit_deployment_order(
  p_deployment_id uuid,p_unit_id text,p_deployment_type text,p_task_ref text,
  p_location_ref text,p_objective text,p_priority smallint,p_membership_ids uuid[],
  p_required_capabilities text[],p_actor_ref text,p_authority_ref text,
  p_start_tick bigint,p_planned_end_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(deployment_id uuid,status text,assigned_members integer,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime,sw_core,sw_auth
AS $bp08_deployment$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_unit sw_police.unit_profile%ROWTYPE;
  v_existing sw_police.unit_deployment%ROWTYPE;
  v_event_type smallint;
  v_event bigint;
  v_count integer;
  v_fingerprint text;
  v_geo jsonb;
BEGIN
  IF p_deployment_id IS NULL OR length(btrim(coalesce(p_unit_id,''))) NOT BETWEEN 3 AND 80
     OR p_deployment_type NOT IN ('shift','planned_operation','public_event',
       'specialist_assistance','reinforcement','training_exercise')
     OR length(btrim(coalesce(p_objective,''))) NOT BETWEEN 3 AND 1000
     OR (p_task_ref IS NOT NULL AND length(btrim(p_task_ref)) NOT BETWEEN 1 AND 200)
     OR p_priority IS NULL OR p_priority NOT BETWEEN 1 AND 5
     OR p_membership_ids IS NULL OR cardinality(p_membership_ids)=0
     OR cardinality(p_membership_ids)<>(SELECT count(DISTINCT x) FROM unnest(p_membership_ids) x)
     OR p_required_capabilities IS NULL
     OR cardinality(p_required_capabilities)<>(SELECT count(DISTINCT x) FROM unnest(p_required_capabilities) x)
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR p_start_tick IS NULL OR p_start_tick<0
     OR (p_planned_end_tick IS NOT NULL AND p_planned_end_tick<=p_start_tick)
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,179}$'
  THEN
    RAISE EXCEPTION 'invalid BP08 non-incident deployment order; beat, incident, case-support and emergency orders require their separate owner integrations';
  END IF;

  v_fingerprint:=md5(concat_ws('|',p_deployment_id::text,p_unit_id,p_deployment_type,
    coalesce(p_task_ref,''),coalesce(p_location_ref,''),p_objective,p_priority,
    p_membership_ids::text,p_required_capabilities::text,p_actor_ref,p_authority_ref,
    p_start_tick,coalesce(p_planned_end_tick::text,''),p_source_ref));

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT:'||p_idempotency_key,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:UNIT:'||p_unit_id,0));

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT ((v_runtime.state=2 AND v_runtime.player_present AND NOT v_runtime.bootstrap_open)
       OR (v_runtime.state=0 AND NOT v_runtime.player_present AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0))
     OR p_start_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit deployment requires the running simulation or offline tick-zero opening baseline';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.unit_deployment
  WHERE idempotency_key=p_idempotency_key
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing.bp08_request_fingerprint IS DISTINCT FROM v_fingerprint
       OR v_existing.deployment_id<>p_deployment_id THEN
      RAISE EXCEPTION 'deployment idempotency key conflicts with a different request';
    END IF;
    RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,
      (SELECT count(*)::integer FROM sw_police.unit_deployment_member m
       WHERE m.deployment_id=v_existing.deployment_id),
      v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_unit FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id FOR SHARE;
  IF NOT FOUND OR v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'deployment requires an active canonical unit';
  END IF;
  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_start_tick
  ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
  END IF;

  IF p_deployment_type='beat' THEN
    RAISE EXCEPTION 'beat deployment is unavailable until BP02 geographic responsibility is installed';
  END IF;
  IF p_location_ref IS NOT NULL THEN
    v_geo:=sw_geo.resolve_bp02_location_record(p_location_ref);
    IF v_geo IS NULL THEN
      RAISE EXCEPTION 'deployment location is not a canonical BP02 location';
    END IF;
  END IF;

  IF cardinality(p_required_capabilities)>0
     AND NOT (p_required_capabilities <@ v_unit.capability_codes) THEN
    RAISE EXCEPTION 'requested capability is outside the unit mandate';
  END IF;

  IF v_unit.dispatchable AND NOT EXISTS (
    SELECT 1 FROM sw_police.unit_readiness readiness
    WHERE readiness.unit_id=p_unit_id
      AND readiness.readiness_tick=p_start_tick
      AND readiness.dispatch_eligible=true
      AND readiness.resources_ready=true
  ) THEN
    RAISE EXCEPTION 'dispatchable unit is not fully ready for personnel, supervision, resources and qualifications';
  END IF;

  SELECT count(DISTINCT m.personnel_id)::integer INTO v_count
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel crew ON crew.personnel_id=m.personnel_id
    AND NOT sw_auth.is_player_person_bound(crew.person_id)
  JOIN sw_police.career_episode ce
    ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL
   AND ce.career_status='active'
  JOIN LATERAL sw_police.personnel_service_at_tick(m.personnel_id,p_start_tick) service
    ON service.service_state='active'
  WHERE m.membership_id=ANY(p_membership_ids)
    AND m.unit_id=p_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_unit_id;

  IF v_count<>cardinality(p_membership_ids) OR v_count<v_unit.minimum_crew_size THEN
    RAISE EXCEPTION 'deployment crew must be active NPC primary members and meet the unit minimum crew size';
  END IF;

  IF cardinality(p_required_capabilities)>0 AND EXISTS (
    SELECT 1
    FROM unnest(p_required_capabilities) cap(code)
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
        AND req.effective_from_tick<=p_start_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
    )
    OR EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
        AND req.effective_from_tick<=p_start_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
        AND (
          SELECT count(DISTINCT m.personnel_id)
          FROM sw_police.unit_membership m
          JOIN sw_police.personnel_qualification_reference q
            ON q.personnel_id=m.personnel_id
           AND q.qualification_ref=req.qualification_ref
           AND q.verification_status='verified'
           AND q.effective_from_tick<=p_start_tick
           AND (q.valid_to_tick IS NULL OR q.valid_to_tick>=p_start_tick)
          WHERE m.membership_id=ANY(p_membership_ids)
            AND m.unit_id=p_unit_id
            AND m.effective_from_tick<=p_start_tick
            AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
            AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_start_tick)
        )<req.minimum_qualified_members
    )
  ) THEN
    RAISE EXCEPTION 'required capability qualification policy or verified crew evidence is missing';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_deployment d
    WHERE d.unit_id=p_unit_id
      AND d.status IN ('proposed','awaiting_approval','authorised','issued',
        'acknowledged','mobilising','active','paused')
  ) THEN
    RAISE EXCEPTION 'unit already has an active deployment order';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='UNIT_DEPLOYMENT_PROPOSED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'police_unit',p_source_ref,
    jsonb_build_object(
      'operation','bp08_unit_deployment_proposed','deployment_id',p_deployment_id,
      'unit_id',p_unit_id,'deployment_type',p_deployment_type,'task_ref',p_task_ref,
      'location_ref',p_location_ref,'objective',p_objective,'priority',p_priority,
      'membership_ids',to_jsonb(p_membership_ids),'required_capabilities',to_jsonb(p_required_capabilities),
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'start_tick',p_start_tick,'planned_end_tick',p_planned_end_tick
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event;

  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,planned_end_tick,
    status,priority,source_event_id,idempotency_key,source_ref,bp08_request_fingerprint
  ) VALUES (
    p_deployment_id,p_unit_id,p_deployment_type,p_task_ref,p_location_ref,
    'SALTWATER_CITY_STATE',p_objective,
    (SELECT personnel_id FROM sw_police.personnel
     WHERE person_id=substring(p_actor_ref FROM length('officer-person:')+1)::integer),
    p_authority_ref,p_start_tick,p_planned_end_tick,'proposed',p_priority,
    v_event,p_idempotency_key,p_source_ref,v_fingerprint
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,v_event,'proposed',NULL,'proposed',p_start_tick,
    p_actor_ref,p_authority_ref,p_objective,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT p_deployment_id,m.membership_id,p_start_tick,'task_crew',p_source_ref
  FROM sw_police.unit_membership m WHERE m.membership_id=ANY(p_membership_ids);

  RETURN QUERY SELECT p_deployment_id,'proposed'::text,v_count,v_event;
END
$bp08_deployment$;

CREATE FUNCTION sw_police.transition_bp08_unit_deployment_order(
  p_deployment_id uuid,p_expected_status text,p_resulting_status text,
  p_actor_ref text,p_authority_ref text,p_reason text,p_source_ref text,
  p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08_transition$
DECLARE
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_type smallint;
  v_event bigint;
  v_event_code text;
BEGIN
  IF p_deployment_id IS NULL OR p_expected_status IS NULL OR p_resulting_status IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 3 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid BP08 deployment transition';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT-TRANSITION:'||p_idempotency_key,0));
  SELECT * INTO v_deployment FROM sw_police.unit_deployment AS deployment
  WHERE deployment.deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'deployment order not found'; END IF;

  SELECT event_id INTO v_event FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF NOT EXISTS (
      SELECT 1 FROM sw_police.unit_deployment_event e
      WHERE e.deployment_id=p_deployment_id AND e.source_event_id=v_event
        AND e.prior_status=p_expected_status
        AND e.resulting_status=p_resulting_status
        AND e.effective_tick=p_effective_tick
        AND e.actor_ref=p_actor_ref AND e.authority_ref=p_authority_ref
        AND e.reason=p_reason AND e.source_ref=p_source_ref
    ) THEN
      RAISE EXCEPTION 'deployment transition idempotency key conflicts with a different request';
    END IF;
    RETURN QUERY SELECT p_deployment_id,p_resulting_status,v_event;
    RETURN;
  END IF;

  IF v_deployment.deployment_type IN ('incident','call_response','case_support','emergency_redeployment','beat') THEN
    RAISE EXCEPTION 'deployment lifecycle belongs to the respective incident, case, emergency or geography owner';
  END IF;
  IF v_deployment.status<>p_expected_status THEN
    RAISE EXCEPTION 'deployment status conflict: expected %, found %',p_expected_status,v_deployment.status;
  END IF;
  IF NOT sw_police.bp08_command_authority_matches_unit(
    v_deployment.unit_id,p_actor_ref,p_authority_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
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
  ) THEN
    RAISE EXCEPTION 'invalid BP08 deployment order state transition';
  END IF;

  SELECT * INTO STRICT v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR UPDATE;
  IF NOT ((v_runtime.state=2 AND v_runtime.player_present AND NOT v_runtime.bootstrap_open)
       OR (v_runtime.state=0 AND NOT v_runtime.player_present AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0))
     OR p_effective_tick<>v_runtime.world_tick
     OR p_effective_tick<v_deployment.start_tick THEN
    RAISE EXCEPTION 'deployment transition requires running simulation or offline tick-zero opening baseline';
  END IF;

  v_event_code:=CASE
    WHEN p_resulting_status='authorised' THEN 'UNIT_DEPLOYMENT_AUTHORISED'
    WHEN p_resulting_status='issued' THEN 'UNIT_DEPLOYMENT_ISSUED'
    WHEN p_resulting_status='acknowledged' THEN 'UNIT_DEPLOYMENT_ACKNOWLEDGED'
    WHEN p_resulting_status='active' THEN 'UNIT_DEPLOYMENT_STARTED'
    WHEN p_resulting_status='completed' THEN 'UNIT_DEPLOYMENT_COMPLETED'
    WHEN p_resulting_status='cancelled' THEN 'UNIT_DEPLOYMENT_CANCELLED'
    ELSE 'UNIT_DEPLOYMENT_CHANGED'
  END;
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code=v_event_code;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'police_unit',p_source_ref,
    jsonb_build_object(
      'operation','bp08_unit_deployment_transition','deployment_id',p_deployment_id,
      'unit_id',v_deployment.unit_id,'prior_status',p_expected_status,
      'resulting_status',p_resulting_status,'effective_tick',p_effective_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event;

  UPDATE sw_police.unit_deployment AS deployment
  SET status=p_resulting_status,
      actual_end_tick=CASE WHEN p_resulting_status IN
        ('completed','cancelled','stood_down','expired','rejected')
        THEN p_effective_tick ELSE actual_end_tick END
  WHERE deployment.deployment_id=p_deployment_id;

  IF p_resulting_status IN ('completed','cancelled','stood_down','expired','rejected') THEN
    UPDATE sw_police.unit_deployment_member AS member
    SET released_tick=p_effective_tick
    WHERE member.deployment_id=p_deployment_id AND member.released_tick IS NULL;
  END IF;

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,v_event,
    CASE WHEN p_resulting_status IN ('proposed','awaiting_approval') THEN 'proposed'
         WHEN p_resulting_status='active' THEN 'started'
         ELSE p_resulting_status END,
    p_expected_status,p_resulting_status,p_effective_tick,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref
  );

  RETURN QUERY SELECT p_deployment_id,p_resulting_status,v_event;
END
$bp08_transition$;

REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)
  TO sw_police_owner;
REVOKE ALL ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
),sw_police.transition_bp08_unit_deployment_order(
  uuid,text,text,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
),sw_police.transition_bp08_unit_deployment_order(
  uuid,text,text,text,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
) IS 'Controlled BP08 non-incident deployment proposal. Requires substantive BP05 command authority, active NPC primary unit memberships, minimum crew, verified BP06 qualification evidence, canonical BP02 locations and current unit readiness. Incident, case-support, emergency and beat orders remain with their owner integrations.';

COMMIT;

      AND p_authority_ref IS NOT NULL
  )
  OR EXISTS (
    SELECT 1
    FROM sw_police.personnel chief
    JOIN sw_police.career_post_appointment appointment
      ON appointment.personnel_id=chief.personnel_id
    JOIN sw_police.authorised_post post ON post.post_id=appointment.post_id
    JOIN sw_police.position_definition position USING(position_id)
    JOIN sw_police.career_episode career
      ON career.career_id=appointment.career_id
     AND career.personnel_id=appointment.personnel_id
     AND career.player_id IS NULL
     AND career.career_status='active'
    WHERE chief.person_id=substring(p_actor_ref FROM length('officer-person:')+1)::integer
      AND p_actor_ref ~ '^officer-person:[1-9][0-9]*
$bp08_authority$;

CREATE FUNCTION sw_police.propose_unit_deployment_order(
  p_deployment_id uuid,p_unit_id text,p_deployment_type text,p_task_ref text,
  p_location_ref text,p_objective text,p_priority smallint,p_membership_ids uuid[],
  p_required_capabilities text[],p_actor_ref text,p_authority_ref text,
  p_start_tick bigint,p_planned_end_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(deployment_id uuid,status text,assigned_members integer,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime,sw_core,sw_auth
AS $bp08_deployment$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_unit sw_police.unit_profile%ROWTYPE;
  v_existing sw_police.unit_deployment%ROWTYPE;
  v_event_type smallint;
  v_event bigint;
  v_count integer;
  v_fingerprint text;
  v_geo jsonb;
BEGIN
  IF p_deployment_id IS NULL OR length(btrim(coalesce(p_unit_id,''))) NOT BETWEEN 3 AND 80
     OR p_deployment_type NOT IN ('shift','planned_operation','public_event',
       'specialist_assistance','reinforcement','training_exercise')
     OR length(btrim(coalesce(p_objective,''))) NOT BETWEEN 3 AND 1000
     OR (p_task_ref IS NOT NULL AND length(btrim(p_task_ref)) NOT BETWEEN 1 AND 200)
     OR p_priority IS NULL OR p_priority NOT BETWEEN 1 AND 5
     OR p_membership_ids IS NULL OR cardinality(p_membership_ids)=0
     OR cardinality(p_membership_ids)<>(SELECT count(DISTINCT x) FROM unnest(p_membership_ids) x)
     OR p_required_capabilities IS NULL
     OR cardinality(p_required_capabilities)<>(SELECT count(DISTINCT x) FROM unnest(p_required_capabilities) x)
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR p_start_tick IS NULL OR p_start_tick<0
     OR (p_planned_end_tick IS NOT NULL AND p_planned_end_tick<=p_start_tick)
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,179}$'
  THEN
    RAISE EXCEPTION 'invalid BP08 non-incident deployment order; beat, incident, case-support and emergency orders require their separate owner integrations';
  END IF;

  v_fingerprint:=md5(concat_ws('|',p_deployment_id::text,p_unit_id,p_deployment_type,
    coalesce(p_task_ref,''),coalesce(p_location_ref,''),p_objective,p_priority,
    p_membership_ids::text,p_required_capabilities::text,p_actor_ref,p_authority_ref,
    p_start_tick,coalesce(p_planned_end_tick::text,''),p_source_ref));

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT:'||p_idempotency_key,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:UNIT:'||p_unit_id,0));

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT ((v_runtime.state=2 AND v_runtime.player_present AND NOT v_runtime.bootstrap_open)
       OR (v_runtime.state=0 AND NOT v_runtime.player_present AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0))
     OR p_start_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit deployment requires the running simulation or offline tick-zero opening baseline';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.unit_deployment
  WHERE idempotency_key=p_idempotency_key
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing.bp08_request_fingerprint IS DISTINCT FROM v_fingerprint
       OR v_existing.deployment_id<>p_deployment_id THEN
      RAISE EXCEPTION 'deployment idempotency key conflicts with a different request';
    END IF;
    RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,
      (SELECT count(*)::integer FROM sw_police.unit_deployment_member m
       WHERE m.deployment_id=v_existing.deployment_id),
      v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_unit FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id FOR SHARE;
  IF NOT FOUND OR v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'deployment requires an active canonical unit';
  END IF;
  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_start_tick
  ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
  END IF;

  IF p_deployment_type='beat' THEN
    RAISE EXCEPTION 'beat deployment is unavailable until BP02 geographic responsibility is installed';
  END IF;
  IF p_location_ref IS NOT NULL THEN
    v_geo:=sw_geo.resolve_bp02_location_record(p_location_ref);
    IF v_geo IS NULL THEN
      RAISE EXCEPTION 'deployment location is not a canonical BP02 location';
    END IF;
  END IF;

  IF cardinality(p_required_capabilities)>0
     AND NOT (p_required_capabilities <@ v_unit.capability_codes) THEN
    RAISE EXCEPTION 'requested capability is outside the unit mandate';
  END IF;

  IF v_unit.dispatchable AND NOT EXISTS (
    SELECT 1 FROM sw_police.unit_readiness readiness
    WHERE readiness.unit_id=p_unit_id
      AND readiness.readiness_tick=p_start_tick
      AND readiness.dispatch_eligible=true
      AND readiness.resources_ready=true
  ) THEN
    RAISE EXCEPTION 'dispatchable unit is not fully ready for personnel, supervision, resources and qualifications';
  END IF;

  SELECT count(DISTINCT m.personnel_id)::integer INTO v_count
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel crew ON crew.personnel_id=m.personnel_id
    AND NOT sw_auth.is_player_person_bound(crew.person_id)
  JOIN sw_police.career_episode ce
    ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL
   AND ce.career_status='active'
  JOIN LATERAL sw_police.personnel_service_at_tick(m.personnel_id,p_start_tick) service
    ON service.service_state='active'
  WHERE m.membership_id=ANY(p_membership_ids)
    AND m.unit_id=p_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_unit_id;

  IF v_count<>cardinality(p_membership_ids) OR v_count<v_unit.minimum_crew_size THEN
    RAISE EXCEPTION 'deployment crew must be active NPC primary members and meet the unit minimum crew size';
  END IF;

  IF cardinality(p_required_capabilities)>0 AND EXISTS (
    SELECT 1
    FROM unnest(p_required_capabilities) cap(code)
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
        AND req.effective_from_tick<=p_start_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
    )
    OR EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
        AND req.effective_from_tick<=p_start_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
        AND (
          SELECT count(DISTINCT m.personnel_id)
          FROM sw_police.unit_membership m
          JOIN sw_police.personnel_qualification_reference q
            ON q.personnel_id=m.personnel_id
           AND q.qualification_ref=req.qualification_ref
           AND q.verification_status='verified'
           AND q.effective_from_tick<=p_start_tick
           AND (q.valid_to_tick IS NULL OR q.valid_to_tick>=p_start_tick)
          WHERE m.membership_id=ANY(p_membership_ids)
            AND m.unit_id=p_unit_id
            AND m.effective_from_tick<=p_start_tick
            AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
            AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_start_tick)
        )<req.minimum_qualified_members
    )
  ) THEN
    RAISE EXCEPTION 'required capability qualification policy or verified crew evidence is missing';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_deployment d
    WHERE d.unit_id=p_unit_id
      AND d.status IN ('proposed','awaiting_approval','authorised','issued',
        'acknowledged','mobilising','active','paused')
  ) THEN
    RAISE EXCEPTION 'unit already has an active deployment order';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='UNIT_DEPLOYMENT_PROPOSED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'police_unit',p_source_ref,
    jsonb_build_object(
      'operation','bp08_unit_deployment_proposed','deployment_id',p_deployment_id,
      'unit_id',p_unit_id,'deployment_type',p_deployment_type,'task_ref',p_task_ref,
      'location_ref',p_location_ref,'objective',p_objective,'priority',p_priority,
      'membership_ids',to_jsonb(p_membership_ids),'required_capabilities',to_jsonb(p_required_capabilities),
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'start_tick',p_start_tick,'planned_end_tick',p_planned_end_tick
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event;

  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,planned_end_tick,
    status,priority,source_event_id,idempotency_key,source_ref,bp08_request_fingerprint
  ) VALUES (
    p_deployment_id,p_unit_id,p_deployment_type,p_task_ref,p_location_ref,
    'SALTWATER_CITY_STATE',p_objective,
    (SELECT personnel_id FROM sw_police.personnel
     WHERE person_id=substring(p_actor_ref FROM length('officer-person:')+1)::integer),
    p_authority_ref,p_start_tick,p_planned_end_tick,'proposed',p_priority,
    v_event,p_idempotency_key,p_source_ref,v_fingerprint
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,v_event,'proposed',NULL,'proposed',p_start_tick,
    p_actor_ref,p_authority_ref,p_objective,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT p_deployment_id,m.membership_id,p_start_tick,'task_crew',p_source_ref
  FROM sw_police.unit_membership m WHERE m.membership_id=ANY(p_membership_ids);

  RETURN QUERY SELECT p_deployment_id,'proposed'::text,v_count,v_event;
END
$bp08_deployment$;

CREATE FUNCTION sw_police.transition_bp08_unit_deployment_order(
  p_deployment_id uuid,p_expected_status text,p_resulting_status text,
  p_actor_ref text,p_authority_ref text,p_reason text,p_source_ref text,
  p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08_transition$
DECLARE
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_type smallint;
  v_event bigint;
  v_event_code text;
BEGIN
  IF p_deployment_id IS NULL OR p_expected_status IS NULL OR p_resulting_status IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 3 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid BP08 deployment transition';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT-TRANSITION:'||p_idempotency_key,0));
  SELECT * INTO v_deployment FROM sw_police.unit_deployment AS deployment
  WHERE deployment.deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'deployment order not found'; END IF;

  SELECT event_id INTO v_event FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF NOT EXISTS (
      SELECT 1 FROM sw_police.unit_deployment_event e
      WHERE e.deployment_id=p_deployment_id AND e.source_event_id=v_event
        AND e.prior_status=p_expected_status
        AND e.resulting_status=p_resulting_status
        AND e.effective_tick=p_effective_tick
        AND e.actor_ref=p_actor_ref AND e.authority_ref=p_authority_ref
        AND e.reason=p_reason AND e.source_ref=p_source_ref
    ) THEN
      RAISE EXCEPTION 'deployment transition idempotency key conflicts with a different request';
    END IF;
    RETURN QUERY SELECT p_deployment_id,p_resulting_status,v_event;
    RETURN;
  END IF;

  IF v_deployment.deployment_type IN ('incident','call_response','case_support','emergency_redeployment','beat') THEN
    RAISE EXCEPTION 'deployment lifecycle belongs to the respective incident, case, emergency or geography owner';
  END IF;
  IF v_deployment.status<>p_expected_status THEN
    RAISE EXCEPTION 'deployment status conflict: expected %, found %',p_expected_status,v_deployment.status;
  END IF;
  IF NOT sw_police.bp08_command_authority_matches_unit(
    v_deployment.unit_id,p_actor_ref,p_authority_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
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
  ) THEN
    RAISE EXCEPTION 'invalid BP08 deployment order state transition';
  END IF;

  SELECT * INTO STRICT v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR UPDATE;
  IF NOT ((v_runtime.state=2 AND v_runtime.player_present AND NOT v_runtime.bootstrap_open)
       OR (v_runtime.state=0 AND NOT v_runtime.player_present AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0))
     OR p_effective_tick<>v_runtime.world_tick
     OR p_effective_tick<v_deployment.start_tick THEN
    RAISE EXCEPTION 'deployment transition requires running simulation or offline tick-zero opening baseline';
  END IF;

  v_event_code:=CASE
    WHEN p_resulting_status='authorised' THEN 'UNIT_DEPLOYMENT_AUTHORISED'
    WHEN p_resulting_status='issued' THEN 'UNIT_DEPLOYMENT_ISSUED'
    WHEN p_resulting_status='acknowledged' THEN 'UNIT_DEPLOYMENT_ACKNOWLEDGED'
    WHEN p_resulting_status='active' THEN 'UNIT_DEPLOYMENT_STARTED'
    WHEN p_resulting_status='completed' THEN 'UNIT_DEPLOYMENT_COMPLETED'
    WHEN p_resulting_status='cancelled' THEN 'UNIT_DEPLOYMENT_CANCELLED'
    ELSE 'UNIT_DEPLOYMENT_CHANGED'
  END;
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code=v_event_code;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'police_unit',p_source_ref,
    jsonb_build_object(
      'operation','bp08_unit_deployment_transition','deployment_id',p_deployment_id,
      'unit_id',v_deployment.unit_id,'prior_status',p_expected_status,
      'resulting_status',p_resulting_status,'effective_tick',p_effective_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event;

  UPDATE sw_police.unit_deployment AS deployment
  SET status=p_resulting_status,
      actual_end_tick=CASE WHEN p_resulting_status IN
        ('completed','cancelled','stood_down','expired','rejected')
        THEN p_effective_tick ELSE actual_end_tick END
  WHERE deployment.deployment_id=p_deployment_id;

  IF p_resulting_status IN ('completed','cancelled','stood_down','expired','rejected') THEN
    UPDATE sw_police.unit_deployment_member AS member
    SET released_tick=p_effective_tick
    WHERE member.deployment_id=p_deployment_id AND member.released_tick IS NULL;
  END IF;

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,v_event,
    CASE WHEN p_resulting_status IN ('proposed','awaiting_approval') THEN 'proposed'
         WHEN p_resulting_status='active' THEN 'started'
         ELSE p_resulting_status END,
    p_expected_status,p_resulting_status,p_effective_tick,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref
  );

  RETURN QUERY SELECT p_deployment_id,p_resulting_status,v_event;
END
$bp08_transition$;

REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)
  TO sw_police_owner;
REVOKE ALL ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
),sw_police.transition_bp08_unit_deployment_order(
  uuid,text,text,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
),sw_police.transition_bp08_unit_deployment_order(
  uuid,text,text,text,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
) IS 'Controlled BP08 non-incident deployment proposal. Requires substantive BP05 command authority, active NPC primary unit memberships, minimum crew, verified BP06 qualification evidence, canonical BP02 locations and current unit readiness. Incident, case-support, emergency and beat orders remain with their owner integrations.';

COMMIT;

      AND position.position_code='CHIEF_OF_POLICE'
      AND appointment.position_appointment_id::text=p_authority_ref
      AND appointment.appointment_type='substantive'
      AND appointment.effective_from_tick<=p_tick
      AND (appointment.effective_to_tick IS NULL OR appointment.effective_to_tick>=p_tick)
      AND p_authority_ref IS NOT NULL
  )
$bp08_authority$;

CREATE FUNCTION sw_police.propose_unit_deployment_order(
  p_deployment_id uuid,p_unit_id text,p_deployment_type text,p_task_ref text,
  p_location_ref text,p_objective text,p_priority smallint,p_membership_ids uuid[],
  p_required_capabilities text[],p_actor_ref text,p_authority_ref text,
  p_start_tick bigint,p_planned_end_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(deployment_id uuid,status text,assigned_members integer,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime,sw_core,sw_auth
AS $bp08_deployment$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_unit sw_police.unit_profile%ROWTYPE;
  v_existing sw_police.unit_deployment%ROWTYPE;
  v_event_type smallint;
  v_event bigint;
  v_count integer;
  v_fingerprint text;
  v_geo jsonb;
BEGIN
  IF p_deployment_id IS NULL OR length(btrim(coalesce(p_unit_id,''))) NOT BETWEEN 3 AND 80
     OR p_deployment_type NOT IN ('shift','planned_operation','public_event',
       'specialist_assistance','reinforcement','training_exercise')
     OR length(btrim(coalesce(p_objective,''))) NOT BETWEEN 3 AND 1000
     OR (p_task_ref IS NOT NULL AND length(btrim(p_task_ref)) NOT BETWEEN 1 AND 200)
     OR p_priority IS NULL OR p_priority NOT BETWEEN 1 AND 5
     OR p_membership_ids IS NULL OR cardinality(p_membership_ids)=0
     OR cardinality(p_membership_ids)<>(SELECT count(DISTINCT x) FROM unnest(p_membership_ids) x)
     OR p_required_capabilities IS NULL
     OR cardinality(p_required_capabilities)<>(SELECT count(DISTINCT x) FROM unnest(p_required_capabilities) x)
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR p_start_tick IS NULL OR p_start_tick<0
     OR (p_planned_end_tick IS NOT NULL AND p_planned_end_tick<=p_start_tick)
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,179}$'
  THEN
    RAISE EXCEPTION 'invalid BP08 non-incident deployment order; beat, incident, case-support and emergency orders require their separate owner integrations';
  END IF;

  v_fingerprint:=md5(concat_ws('|',p_deployment_id::text,p_unit_id,p_deployment_type,
    coalesce(p_task_ref,''),coalesce(p_location_ref,''),p_objective,p_priority,
    p_membership_ids::text,p_required_capabilities::text,p_actor_ref,p_authority_ref,
    p_start_tick,coalesce(p_planned_end_tick::text,''),p_source_ref));

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT:'||p_idempotency_key,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:UNIT:'||p_unit_id,0));

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT ((v_runtime.state=2 AND v_runtime.player_present AND NOT v_runtime.bootstrap_open)
       OR (v_runtime.state=0 AND NOT v_runtime.player_present AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0))
     OR p_start_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit deployment requires the running simulation or offline tick-zero opening baseline';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.unit_deployment
  WHERE idempotency_key=p_idempotency_key
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing.bp08_request_fingerprint IS DISTINCT FROM v_fingerprint
       OR v_existing.deployment_id<>p_deployment_id THEN
      RAISE EXCEPTION 'deployment idempotency key conflicts with a different request';
    END IF;
    RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,
      (SELECT count(*)::integer FROM sw_police.unit_deployment_member m
       WHERE m.deployment_id=v_existing.deployment_id),
      v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_unit FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id FOR SHARE;
  IF NOT FOUND OR v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'deployment requires an active canonical unit';
  END IF;
  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_start_tick
  ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
  END IF;

  IF p_deployment_type='beat' THEN
    RAISE EXCEPTION 'beat deployment is unavailable until BP02 geographic responsibility is installed';
  END IF;
  IF p_location_ref IS NOT NULL THEN
    v_geo:=sw_geo.resolve_bp02_location_record(p_location_ref);
    IF v_geo IS NULL THEN
      RAISE EXCEPTION 'deployment location is not a canonical BP02 location';
    END IF;
  END IF;

  IF cardinality(p_required_capabilities)>0
     AND NOT (p_required_capabilities <@ v_unit.capability_codes) THEN
    RAISE EXCEPTION 'requested capability is outside the unit mandate';
  END IF;

  IF v_unit.dispatchable AND NOT EXISTS (
    SELECT 1 FROM sw_police.unit_readiness readiness
    WHERE readiness.unit_id=p_unit_id
      AND readiness.readiness_tick=p_start_tick
      AND readiness.dispatch_eligible=true
      AND readiness.resources_ready=true
  ) THEN
    RAISE EXCEPTION 'dispatchable unit is not fully ready for personnel, supervision, resources and qualifications';
  END IF;

  SELECT count(DISTINCT m.personnel_id)::integer INTO v_count
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel crew ON crew.personnel_id=m.personnel_id
    AND NOT sw_auth.is_player_person_bound(crew.person_id)
  JOIN sw_police.career_episode ce
    ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL
   AND ce.career_status='active'
  JOIN LATERAL sw_police.personnel_service_at_tick(m.personnel_id,p_start_tick) service
    ON service.service_state='active'
  WHERE m.membership_id=ANY(p_membership_ids)
    AND m.unit_id=p_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_unit_id;

  IF v_count<>cardinality(p_membership_ids) OR v_count<v_unit.minimum_crew_size THEN
    RAISE EXCEPTION 'deployment crew must be active NPC primary members and meet the unit minimum crew size';
  END IF;

  IF cardinality(p_required_capabilities)>0 AND EXISTS (
    SELECT 1
    FROM unnest(p_required_capabilities) cap(code)
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
        AND req.effective_from_tick<=p_start_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
    )
    OR EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
        AND req.effective_from_tick<=p_start_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
        AND (
          SELECT count(DISTINCT m.personnel_id)
          FROM sw_police.unit_membership m
          JOIN sw_police.personnel_qualification_reference q
            ON q.personnel_id=m.personnel_id
           AND q.qualification_ref=req.qualification_ref
           AND q.verification_status='verified'
           AND q.effective_from_tick<=p_start_tick
           AND (q.valid_to_tick IS NULL OR q.valid_to_tick>=p_start_tick)
          WHERE m.membership_id=ANY(p_membership_ids)
            AND m.unit_id=p_unit_id
            AND m.effective_from_tick<=p_start_tick
            AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
            AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_start_tick)
        )<req.minimum_qualified_members
    )
  ) THEN
    RAISE EXCEPTION 'required capability qualification policy or verified crew evidence is missing';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_deployment d
    WHERE d.unit_id=p_unit_id
      AND d.status IN ('proposed','awaiting_approval','authorised','issued',
        'acknowledged','mobilising','active','paused')
  ) THEN
    RAISE EXCEPTION 'unit already has an active deployment order';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='UNIT_DEPLOYMENT_PROPOSED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'police_unit',p_source_ref,
    jsonb_build_object(
      'operation','bp08_unit_deployment_proposed','deployment_id',p_deployment_id,
      'unit_id',p_unit_id,'deployment_type',p_deployment_type,'task_ref',p_task_ref,
      'location_ref',p_location_ref,'objective',p_objective,'priority',p_priority,
      'membership_ids',to_jsonb(p_membership_ids),'required_capabilities',to_jsonb(p_required_capabilities),
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'start_tick',p_start_tick,'planned_end_tick',p_planned_end_tick
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event;

  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,planned_end_tick,
    status,priority,source_event_id,idempotency_key,source_ref,bp08_request_fingerprint
  ) VALUES (
    p_deployment_id,p_unit_id,p_deployment_type,p_task_ref,p_location_ref,
    'SALTWATER_CITY_STATE',p_objective,
    (SELECT personnel_id FROM sw_police.personnel
     WHERE person_id=substring(p_actor_ref FROM length('officer-person:')+1)::integer),
    p_authority_ref,p_start_tick,p_planned_end_tick,'proposed',p_priority,
    v_event,p_idempotency_key,p_source_ref,v_fingerprint
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,v_event,'proposed',NULL,'proposed',p_start_tick,
    p_actor_ref,p_authority_ref,p_objective,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT p_deployment_id,m.membership_id,p_start_tick,'task_crew',p_source_ref
  FROM sw_police.unit_membership m WHERE m.membership_id=ANY(p_membership_ids);

  RETURN QUERY SELECT p_deployment_id,'proposed'::text,v_count,v_event;
END
$bp08_deployment$;

CREATE FUNCTION sw_police.transition_bp08_unit_deployment_order(
  p_deployment_id uuid,p_expected_status text,p_resulting_status text,
  p_actor_ref text,p_authority_ref text,p_reason text,p_source_ref text,
  p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08_transition$
DECLARE
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_type smallint;
  v_event bigint;
  v_event_code text;
BEGIN
  IF p_deployment_id IS NULL OR p_expected_status IS NULL OR p_resulting_status IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 3 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid BP08 deployment transition';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT-TRANSITION:'||p_idempotency_key,0));
  SELECT * INTO v_deployment FROM sw_police.unit_deployment AS deployment
  WHERE deployment.deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'deployment order not found'; END IF;

  SELECT event_id INTO v_event FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF NOT EXISTS (
      SELECT 1 FROM sw_police.unit_deployment_event e
      WHERE e.deployment_id=p_deployment_id AND e.source_event_id=v_event
        AND e.prior_status=p_expected_status
        AND e.resulting_status=p_resulting_status
        AND e.effective_tick=p_effective_tick
        AND e.actor_ref=p_actor_ref AND e.authority_ref=p_authority_ref
        AND e.reason=p_reason AND e.source_ref=p_source_ref
    ) THEN
      RAISE EXCEPTION 'deployment transition idempotency key conflicts with a different request';
    END IF;
    RETURN QUERY SELECT p_deployment_id,p_resulting_status,v_event;
    RETURN;
  END IF;

  IF v_deployment.deployment_type IN ('incident','call_response','case_support','emergency_redeployment','beat') THEN
    RAISE EXCEPTION 'deployment lifecycle belongs to the respective incident, case, emergency or geography owner';
  END IF;
  IF v_deployment.status<>p_expected_status THEN
    RAISE EXCEPTION 'deployment status conflict: expected %, found %',p_expected_status,v_deployment.status;
  END IF;
  IF NOT sw_police.bp08_command_authority_matches_unit(
    v_deployment.unit_id,p_actor_ref,p_authority_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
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
  ) THEN
    RAISE EXCEPTION 'invalid BP08 deployment order state transition';
  END IF;

  SELECT * INTO STRICT v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR UPDATE;
  IF NOT ((v_runtime.state=2 AND v_runtime.player_present AND NOT v_runtime.bootstrap_open)
       OR (v_runtime.state=0 AND NOT v_runtime.player_present AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0))
     OR p_effective_tick<>v_runtime.world_tick
     OR p_effective_tick<v_deployment.start_tick THEN
    RAISE EXCEPTION 'deployment transition requires running simulation or offline tick-zero opening baseline';
  END IF;

  v_event_code:=CASE
    WHEN p_resulting_status='authorised' THEN 'UNIT_DEPLOYMENT_AUTHORISED'
    WHEN p_resulting_status='issued' THEN 'UNIT_DEPLOYMENT_ISSUED'
    WHEN p_resulting_status='acknowledged' THEN 'UNIT_DEPLOYMENT_ACKNOWLEDGED'
    WHEN p_resulting_status='active' THEN 'UNIT_DEPLOYMENT_STARTED'
    WHEN p_resulting_status='completed' THEN 'UNIT_DEPLOYMENT_COMPLETED'
    WHEN p_resulting_status='cancelled' THEN 'UNIT_DEPLOYMENT_CANCELLED'
    ELSE 'UNIT_DEPLOYMENT_CHANGED'
  END;
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code=v_event_code;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'police_unit',p_source_ref,
    jsonb_build_object(
      'operation','bp08_unit_deployment_transition','deployment_id',p_deployment_id,
      'unit_id',v_deployment.unit_id,'prior_status',p_expected_status,
      'resulting_status',p_resulting_status,'effective_tick',p_effective_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event;

  UPDATE sw_police.unit_deployment AS deployment
  SET status=p_resulting_status,
      actual_end_tick=CASE WHEN p_resulting_status IN
        ('completed','cancelled','stood_down','expired','rejected')
        THEN p_effective_tick ELSE actual_end_tick END
  WHERE deployment.deployment_id=p_deployment_id;

  IF p_resulting_status IN ('completed','cancelled','stood_down','expired','rejected') THEN
    UPDATE sw_police.unit_deployment_member AS member
    SET released_tick=p_effective_tick
    WHERE member.deployment_id=p_deployment_id AND member.released_tick IS NULL;
  END IF;

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,v_event,
    CASE WHEN p_resulting_status IN ('proposed','awaiting_approval') THEN 'proposed'
         WHEN p_resulting_status='active' THEN 'started'
         ELSE p_resulting_status END,
    p_expected_status,p_resulting_status,p_effective_tick,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref
  );

  RETURN QUERY SELECT p_deployment_id,p_resulting_status,v_event;
END
$bp08_transition$;

REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)
  TO sw_police_owner;
REVOKE ALL ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
),sw_police.transition_bp08_unit_deployment_order(
  uuid,text,text,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
),sw_police.transition_bp08_unit_deployment_order(
  uuid,text,text,text,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
) IS 'Controlled BP08 non-incident deployment proposal. Requires substantive BP05 command authority, active NPC primary unit memberships, minimum crew, verified BP06 qualification evidence, canonical BP02 locations and current unit readiness. Incident, case-support, emergency and beat orders remain with their owner integrations.';

COMMIT;
