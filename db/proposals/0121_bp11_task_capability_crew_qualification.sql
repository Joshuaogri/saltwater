-- BP11 explicit task capability and selected-crew qualification enforcement.
-- Additive; qualification policies and NPC outcomes remain BP05/BP32 governed.
BEGIN;
ALTER TABLE sw_police.unit_deployment ADD COLUMN task_capability_code text;
ALTER TABLE sw_police.unit_deployment ADD CONSTRAINT unit_deployment_task_capability_code_check
  CHECK(task_capability_code IS NULL OR task_capability_code ~ '^[a-z][a-z0-9_]{1,63}$');
DROP FUNCTION sw_police.create_authorised_unit_deployment(text,integer,uuid[],text,smallint,text,text,text,text,bigint);
CREATE FUNCTION sw_police.create_authorised_unit_deployment(
  p_unit_id text,
  p_capability_code text,
  p_incident_id integer,
  p_membership_ids uuid[],
  p_objective text,
  p_priority smallint,
  p_actor_ref text,
  p_authority_ref text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid,status text,unit_id text,assigned_members integer,event_id bigint)
LANGUAGE plpgsql AS $bp11$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_incident sw_incident.incident%ROWTYPE;
  v_readiness sw_police.unit_readiness%ROWTYPE;
  v_profile sw_police.unit_profile%ROWTYPE;
  v_deployment_id uuid;
  v_event_id bigint;
  v_existing sw_police.unit_deployment%ROWTYPE;
  v_member_count integer;
BEGIN
  IF p_unit_id IS NULL OR length(trim(p_unit_id))=0
     OR p_capability_code IS NULL OR p_capability_code !~ '^[a-z][a-z0-9_]{1,63}$'
     OR p_incident_id IS NULL OR p_incident_id<1
     OR p_membership_ids IS NULL
     OR cardinality(p_membership_ids)=0
     OR cardinality(p_membership_ids)<>(SELECT count(DISTINCT x) FROM unnest(p_membership_ids) x)
     OR p_objective IS NULL OR length(trim(p_objective))=0 OR length(p_objective)>1000
     OR p_priority IS NULL OR p_priority NOT BETWEEN 1 AND 5
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})
     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0 OR length(p_authority_ref)>200
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid authorised deployment definition';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'deployment creation requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'deployment effective tick is behind world clock';
  END IF;

  SELECT * INTO v_existing FROM sw_police.unit_deployment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.task_capability_code IS DISTINCT FROM p_capability_code
       OR v_existing.task_ref<>(
        SELECT incident_ref FROM sw_incident.incident WHERE incident_id=p_incident_id)
       OR v_existing.objective<>p_objective OR v_existing.priority<>p_priority
       OR v_existing.issuing_personnel_id IS DISTINCT FROM
          (CASE WHEN p_actor_ref LIKE 'officer-person:%' THEN
            (SELECT personnel_id FROM sw_police.personnel_service_current
             WHERE person_id=substring(p_actor_ref from 16)::integer LIMIT 1)
           ELSE NULL END)
       OR NOT EXISTS (
          SELECT 1 FROM sw_police.unit_deployment_event e
          WHERE e.deployment_id=v_existing.deployment_id
            AND e.event_kind='authorised' AND e.actor_ref=p_actor_ref
       ) THEN
      RAISE EXCEPTION 'deployment idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,v_existing.unit_id,
      (SELECT count(*)::integer FROM sw_police.unit_deployment_member m
       WHERE m.deployment_id=v_existing.deployment_id),v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_incident FROM sw_incident.incident
  WHERE incident_id=p_incident_id FOR UPDATE;
  IF NOT FOUND OR v_incident.status NOT IN ('ASSESSED','ALLOCATED') THEN
    RAISE EXCEPTION 'incident must be assessed or allocated before deployment';
  END IF;

  SELECT up.* INTO v_profile FROM sw_police.unit_profile AS up
  WHERE up.unit_id=p_unit_id FOR SHARE;
  IF NOT FOUND OR v_profile.lifecycle_state<>'active' OR NOT v_profile.dispatchable THEN
    RAISE EXCEPTION 'unit is not an active dispatch unit';
  END IF;
  IF NOT (p_capability_code=ANY(v_profile.capability_codes)) THEN
    RAISE EXCEPTION 'requested task capability is not declared by the selected unit';
  END IF;

  SELECT ur.* INTO v_readiness FROM sw_police.unit_readiness AS ur
  WHERE ur.unit_id=p_unit_id;
  IF NOT FOUND OR v_readiness.dispatch_eligible IS DISTINCT FROM true
     OR v_readiness.operational_status<>'available'
     OR v_readiness.resources_ready IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'unit is not dispatch eligible: %',coalesce(v_readiness.readiness_reason,'readiness_unknown');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement r
    WHERE r.unit_id=p_unit_id AND r.capability_code=p_capability_code
      AND r.effective_from_tick<=p_effective_tick
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_effective_tick)
  ) THEN
    RAISE EXCEPTION 'task capability qualification policy is unknown at deployment tick';
  END IF;

  -- Crew must hold a live membership in this unit at the deployment's
  -- effective tick. A future, expired, planned-ended, or re-owned post
  -- membership must never pass merely because actual_end_tick is still NULL.
  SELECT count(*)::integer INTO v_member_count
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  WHERE m.membership_id=ANY(p_membership_ids)
    AND m.unit_id=p_unit_id
    AND m.effective_from_tick<=p_effective_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_effective_tick)=p_unit_id
    AND p.service_state IN ('active','probationary')
    AND NOT EXISTS (
      SELECT 1
      FROM sw_police.unit_deployment_member dm
      JOIN sw_police.unit_deployment prior
        ON prior.deployment_id=dm.deployment_id
      WHERE dm.membership_id=m.membership_id
        AND dm.released_tick IS NULL
        AND prior.status IN
          ('authorised','issued','acknowledged','mobilising','active','paused')
    );
  IF v_member_count<>cardinality(p_membership_ids)
     OR v_member_count<v_profile.minimum_crew_size THEN
    RAISE EXCEPTION 'crew membership is invalid or below minimum staffing';
  END IF;

  -- Every selected officer must hold every active qualification requirement
  -- for the explicitly requested task capability at the deployment tick.
  IF EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
    WHERE req.unit_id=p_unit_id AND req.capability_code=p_capability_code
      AND req.effective_from_tick<=p_effective_tick
      AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_effective_tick)
      AND EXISTS (
        SELECT 1 FROM sw_police.unit_membership selected
        WHERE selected.membership_id=ANY(p_membership_ids)
          AND NOT EXISTS (
            SELECT 1 FROM (
              SELECT q.verification_status,q.valid_to_tick
              FROM sw_police.personnel_qualification_reference q
              WHERE q.personnel_id=selected.personnel_id
                AND q.qualification_ref=req.qualification_ref
                AND q.effective_from_tick<=p_effective_tick
              ORDER BY q.effective_from_tick DESC,q.qualification_record_id DESC
              LIMIT 1
            ) latest
            WHERE latest.verification_status='verified'
              AND (latest.valid_to_tick IS NULL OR latest.valid_to_tick>=p_effective_tick)
          )
      )
  ) THEN
    RAISE EXCEPTION 'selected crew lacks current verified task capability qualification';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_deployment d
    WHERE d.unit_id=p_unit_id AND d.status IN
      ('authorised','issued','acknowledged','mobilising','active','paused')
  ) THEN RAISE EXCEPTION 'unit already has an active deployment'; END IF;

  v_deployment_id:=gen_random_uuid();
  v_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    p_effective_tick,p_priority,p_idempotency_key,p_actor_ref,'bp08',
    p_source_ref,NULL,v_deployment_id,'police_operational',5
  );

  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,status,priority,
    source_event_id,idempotency_key,source_ref,task_capability_code
  ) VALUES (
    v_deployment_id,p_unit_id,'incident',v_incident.incident_ref,
    (SELECT location_ref FROM sw_incident.incident_location
     WHERE incident_id=p_incident_id AND location_role='primary'
     ORDER BY effective_tick DESC,incident_location_id DESC LIMIT 1),
    'SALTWATER_CITY_STATE',p_objective,
    (CASE WHEN p_actor_ref LIKE 'officer-person:%' THEN
       (SELECT personnel_id FROM sw_police.personnel_service_current
        WHERE person_id=substring(p_actor_ref from 16)::integer LIMIT 1)
     ELSE NULL END),
    p_authority_ref,p_effective_tick,'authorised',p_priority,v_event_id,
    p_idempotency_key,p_source_ref,p_capability_code
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_deployment_id,v_event_id,'authorised',NULL,'authorised',
    p_effective_tick,p_actor_ref,p_authority_ref,p_objective,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT v_deployment_id,m.membership_id,p_effective_tick,'incident_response',p_source_ref
  FROM sw_police.unit_membership m
  WHERE m.membership_id=ANY(p_membership_ids);

  RETURN QUERY SELECT v_deployment_id,'authorised'::text,p_unit_id,v_member_count,v_event_id;
END
$bp11$;
COMMIT;

     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0 OR length(p_authority_ref)>200
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid authorised deployment definition';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'deployment creation requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'deployment effective tick is behind world clock';
  END IF;

  SELECT * INTO v_existing FROM sw_police.unit_deployment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.task_capability_code IS DISTINCT FROM p_capability_code
       OR v_existing.task_ref<>(
        SELECT incident_ref FROM sw_incident.incident WHERE incident_id=p_incident_id)
       OR v_existing.objective<>p_objective OR v_existing.priority<>p_priority
       OR v_existing.issuing_personnel_id IS DISTINCT FROM
          (SELECT personnel_id FROM sw_police.personnel_service_current
           WHERE person_id=substring(p_actor_ref from 16)::integer LIMIT 1) THEN
      RAISE EXCEPTION 'deployment idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,v_existing.unit_id,
      (SELECT count(*)::integer FROM sw_police.unit_deployment_member m
       WHERE m.deployment_id=v_existing.deployment_id),v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_incident FROM sw_incident.incident
  WHERE incident_id=p_incident_id FOR UPDATE;
  IF NOT FOUND OR v_incident.status NOT IN ('ASSESSED','ALLOCATED') THEN
    RAISE EXCEPTION 'incident must be assessed or allocated before deployment';
  END IF;

  SELECT up.* INTO v_profile FROM sw_police.unit_profile AS up
  WHERE up.unit_id=p_unit_id FOR SHARE;
  IF NOT FOUND OR v_profile.lifecycle_state<>'active' OR NOT v_profile.dispatchable THEN
    RAISE EXCEPTION 'unit is not an active dispatch unit';
  END IF;
  IF NOT (p_capability_code=ANY(v_profile.capability_codes)) THEN
    RAISE EXCEPTION 'requested task capability is not declared by the selected unit';
  END IF;

  SELECT ur.* INTO v_readiness FROM sw_police.unit_readiness AS ur
  WHERE ur.unit_id=p_unit_id;
  IF NOT FOUND OR v_readiness.dispatch_eligible IS DISTINCT FROM true
     OR v_readiness.operational_status<>'available'
     OR v_readiness.resources_ready IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'unit is not dispatch eligible: %',coalesce(v_readiness.readiness_reason,'readiness_unknown');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement r
    WHERE r.unit_id=p_unit_id AND r.capability_code=p_capability_code
      AND r.effective_from_tick<=p_effective_tick
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_effective_tick)
  ) THEN
    RAISE EXCEPTION 'task capability qualification policy is unknown at deployment tick';
  END IF;

  -- Crew must hold a live membership in this unit at the deployment's
  -- effective tick. A future, expired, planned-ended, or re-owned post
  -- membership must never pass merely because actual_end_tick is still NULL.
  SELECT count(*)::integer INTO v_member_count
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  WHERE m.membership_id=ANY(p_membership_ids)
    AND m.unit_id=p_unit_id
    AND m.effective_from_tick<=p_effective_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_effective_tick)=p_unit_id
    AND p.service_state IN ('active','probationary')
    AND NOT EXISTS (
      SELECT 1
      FROM sw_police.unit_deployment_member dm
      JOIN sw_police.unit_deployment prior
        ON prior.deployment_id=dm.deployment_id
      WHERE dm.membership_id=m.membership_id
        AND dm.released_tick IS NULL
        AND prior.status IN
          ('authorised','issued','acknowledged','mobilising','active','paused')
    );
  IF v_member_count<>cardinality(p_membership_ids)
     OR v_member_count<v_profile.minimum_crew_size THEN
    RAISE EXCEPTION 'crew membership is invalid or below minimum staffing';
  END IF;

  -- Every selected officer must hold every active qualification requirement
  -- for the explicitly requested task capability at the deployment tick.
  IF EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
    WHERE req.unit_id=p_unit_id AND req.capability_code=p_capability_code
      AND req.effective_from_tick<=p_effective_tick
      AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_effective_tick)
      AND EXISTS (
        SELECT 1 FROM sw_police.unit_membership selected
        WHERE selected.membership_id=ANY(p_membership_ids)
          AND NOT EXISTS (
            SELECT 1 FROM (
              SELECT q.verification_status,q.valid_to_tick
              FROM sw_police.personnel_qualification_reference q
              WHERE q.personnel_id=selected.personnel_id
                AND q.qualification_ref=req.qualification_ref
                AND q.effective_from_tick<=p_effective_tick
              ORDER BY q.effective_from_tick DESC,q.qualification_record_id DESC
              LIMIT 1
            ) latest
            WHERE latest.verification_status='verified'
              AND (latest.valid_to_tick IS NULL OR latest.valid_to_tick>=p_effective_tick)
          )
      )
  ) THEN
    RAISE EXCEPTION 'selected crew lacks current verified task capability qualification';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_deployment d
    WHERE d.unit_id=p_unit_id AND d.status IN
      ('authorised','issued','acknowledged','mobilising','active','paused')
  ) THEN RAISE EXCEPTION 'unit already has an active deployment'; END IF;

  v_deployment_id:=gen_random_uuid();
  v_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    p_effective_tick,p_priority,p_idempotency_key,p_actor_ref,'bp08',
    p_source_ref,NULL,v_deployment_id,'police_operational',5
  );

  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,status,priority,
    source_event_id,idempotency_key,source_ref,task_capability_code
  ) VALUES (
    v_deployment_id,p_unit_id,'incident',v_incident.incident_ref,
    (SELECT location_ref FROM sw_incident.incident_location
     WHERE incident_id=p_incident_id AND location_role='primary'
     ORDER BY effective_tick DESC,incident_location_id DESC LIMIT 1),
    'SALTWATER_CITY_STATE',p_objective,
    (SELECT personnel_id FROM sw_police.personnel_service_current
     WHERE person_id=substring(p_actor_ref from 16)::integer LIMIT 1),
    p_authority_ref,p_effective_tick,'authorised',p_priority,v_event_id,
    p_idempotency_key,p_source_ref,p_capability_code
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_deployment_id,v_event_id,'authorised',NULL,'authorised',
    p_effective_tick,p_actor_ref,p_authority_ref,p_objective,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT v_deployment_id,m.membership_id,p_effective_tick,'incident_response',p_source_ref
  FROM sw_police.unit_membership m
  WHERE m.membership_id=ANY(p_membership_ids);

  RETURN QUERY SELECT v_deployment_id,'authorised'::text,p_unit_id,v_member_count,v_event_id;
END
$bp11$;
COMMIT;
