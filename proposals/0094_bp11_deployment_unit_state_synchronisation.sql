-- BP11: keep BP08 unit availability and deployment crew reservations
-- synchronised with the authoritative deployment lifecycle.
-- Disposable CI only until separately approved for production.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.transition_unit_deployment(
  p_deployment_id uuid,
  p_expected_status text,
  p_resulting_status text,
  p_event_kind text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid, status text, event_id bigint)
LANGUAGE plpgsql AS $bp11$
DECLARE
  deployment_row sw_police.unit_deployment%ROWTYPE;
  prior_event_id bigint;
  new_event_id bigint;
  event_code text;
  current_tick bigint;
  linked_incident_id integer;
  prior_unit_status text;
  prior_unit_location text;
  resulting_unit_status text;
BEGIN
  IF p_deployment_id IS NULL
     OR p_expected_status IS NULL OR p_resulting_status IS NULL
     OR p_event_kind NOT IN ('issued','acknowledged','mobilising','started',
          'reassigned','stood_down','completed','cancelled','rejected')
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(p_source_ref) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid dispatch transition request';
  END IF;

  SELECT * INTO deployment_row
  FROM sw_police.unit_deployment
  WHERE unit_deployment.deployment_id=p_deployment_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'deployment not found'; END IF;

  SELECT e.source_event_id INTO prior_event_id
  FROM sw_police.unit_deployment_event e
  JOIN sw_runtime.event_work w ON w.event_id=e.source_event_id
  WHERE w.idempotency_key=p_idempotency_key
    AND e.deployment_id=p_deployment_id
    AND e.resulting_status=p_resulting_status
    AND e.event_kind=p_event_kind
    AND e.reason=p_reason
    AND e.source_ref=p_source_ref
    AND e.actor_ref=p_actor_ref;
  IF prior_event_id IS NOT NULL THEN
    RETURN QUERY SELECT p_deployment_id,p_resulting_status,prior_event_id;
    RETURN;
  END IF;

  IF deployment_row.status<>p_expected_status THEN
    RAISE EXCEPTION 'deployment status conflict: expected %, found %',
      p_expected_status,deployment_row.status;
  END IF;
  IF NOT (
    (p_expected_status='authorised' AND p_resulting_status='issued' AND p_event_kind='issued')
    OR (p_expected_status='issued' AND p_resulting_status='acknowledged' AND p_event_kind='acknowledged')
    OR (p_expected_status='issued' AND p_resulting_status='rejected' AND p_event_kind='rejected')
    OR (p_expected_status='acknowledged' AND p_resulting_status='mobilising' AND p_event_kind='mobilising')
    OR (p_expected_status='acknowledged' AND p_resulting_status='rejected' AND p_event_kind='rejected')
    OR (p_expected_status IN ('issued','acknowledged','mobilising','active')
        AND p_resulting_status='cancelled' AND p_event_kind='cancelled')
    OR (p_expected_status IN ('issued','acknowledged','mobilising','active')
        AND p_resulting_status='reassigned' AND p_event_kind='reassigned')
    OR (p_expected_status='mobilising' AND p_resulting_status='active' AND p_event_kind='started')
    OR (p_expected_status='active' AND p_resulting_status='completed' AND p_event_kind='completed')
    OR (p_expected_status='active' AND p_resulting_status='stood_down' AND p_event_kind='stood_down')
  ) THEN RAISE EXCEPTION 'invalid dispatch status transition'; END IF;

  SELECT world_tick INTO current_tick
  FROM sw_runtime.state WHERE singleton=1;
  IF current_tick IS NULL OR p_effective_tick<current_tick
     OR p_effective_tick<deployment_row.start_tick THEN
    RAISE EXCEPTION 'dispatch effective tick is behind the world clock or deployment start';
  END IF;

  event_code := CASE p_event_kind
    WHEN 'issued' THEN 'UNIT_DEPLOYMENT_ISSUED'
    WHEN 'acknowledged' THEN 'UNIT_DEPLOYMENT_ACKNOWLEDGED'
    WHEN 'rejected' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'mobilising' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'started' THEN 'UNIT_DEPLOYMENT_STARTED'
    WHEN 'reassigned' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'stood_down' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'completed' THEN 'UNIT_DEPLOYMENT_COMPLETED'
    WHEN 'cancelled' THEN 'UNIT_DEPLOYMENT_CANCELLED'
  END;

  -- Unit-level lock serialises concurrent deployment transitions for one unit.
  PERFORM 1
  FROM sw_police.unit_profile
  WHERE unit_id=deployment_row.unit_id
  FOR UPDATE;

  new_event_id := sw_runtime.submit_event_work(
    event_code, 'police', 'bp08:deployment:transition', 1, 1,
    p_effective_tick, 0, p_idempotency_key, p_actor_ref, 'bp08',
    p_source_ref, NULL, p_deployment_id, 'police_operational', 5
  );

  UPDATE sw_police.unit_deployment
  SET status=p_resulting_status,
      actual_end_tick=CASE WHEN p_resulting_status IN
        ('completed','cancelled','stood_down','rejected','reassigned')
        THEN p_effective_tick ELSE actual_end_tick END
  WHERE unit_deployment.deployment_id=p_deployment_id;

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,new_event_id,p_event_kind,p_expected_status,p_resulting_status,
    p_effective_tick,p_actor_ref,deployment_row.authority_ref,p_reason,p_source_ref
  );

  SELECT operational_status INTO prior_unit_status
  FROM sw_police.unit_current_status
  WHERE unit_id=deployment_row.unit_id;

  -- Preserve the last recorded physical position. A deployment's location_ref
  -- is the task destination, not proof that the unit arrived there. Never
  -- overwrite a known or unknown unit position during cancel/reassign/stand-down.
  SELECT location_ref INTO prior_unit_location
  FROM sw_police.unit_status_event
  WHERE unit_id=deployment_row.unit_id
  ORDER BY effective_tick DESC,unit_status_event_id DESC
  LIMIT 1;

  -- Recompute commitment from the canonical deployment rows after this
  -- deployment has transitioned. Mobilising/active/paused takes precedence
  -- over authorised/issued/acknowledged. Proposed and awaiting-approval
  -- work does not commit the unit.
  SELECT CASE
    WHEN bool_or(d.status IN ('mobilising','active','paused')) THEN 'deployed'
    WHEN count(*)>0 THEN 'committed'
    ELSE NULL
  END
  INTO resulting_unit_status
  FROM sw_police.unit_deployment d
  WHERE d.unit_id=deployment_row.unit_id
    AND d.status IN
      ('authorised','issued','acknowledged','mobilising','active','paused');

  IF resulting_unit_status IS NULL
     AND prior_unit_status IN ('committed','deployed') THEN
    resulting_unit_status := 'available';
  END IF;

  -- Preserve independently imposed unavailable/out-of-service/training/
  -- administrative states. Only deployment-controlled states are replaced.
  IF resulting_unit_status IS NOT NULL
     AND prior_unit_status IN ('available','committed','deployed')
     AND prior_unit_status IS DISTINCT FROM resulting_unit_status THEN
    INSERT INTO sw_police.unit_status_event(
      unit_id,status,effective_tick,source_event_id,actor_ref,reason,
      location_ref,source_ref
    ) VALUES (
      deployment_row.unit_id,resulting_unit_status,p_effective_tick,new_event_id,
      p_actor_ref,p_reason,prior_unit_location,p_source_ref
    );
  END IF;

  IF p_resulting_status IN ('completed','cancelled','stood_down','rejected','reassigned') THEN
    UPDATE sw_police.unit_deployment_member AS dm
    SET released_tick=p_effective_tick
    WHERE dm.deployment_id=p_deployment_id AND dm.released_tick IS NULL;
  END IF;

  IF p_event_kind='acknowledged' AND deployment_row.deployment_type='incident' THEN
    SELECT i.incident_id INTO linked_incident_id
    FROM sw_incident.incident i
    WHERE i.incident_ref=deployment_row.task_ref
    FOR UPDATE;
    IF linked_incident_id IS NULL THEN
      RAISE EXCEPTION 'incident deployment has no matching BP12 incident';
    END IF;
    PERFORM sw_incident.record_operational_timeline_event(
      linked_incident_id,'DISPATCH_ACKNOWLEDGED',p_actor_ref,
      deployment_row.authority_ref,p_source_ref,
      'deployment:'||p_deployment_id::text,deployment_row.unit_id,
      p_deployment_id::text,NULL,p_reason,
      'bp12:dispatch-ack:'||md5(p_idempotency_key)
    );
  END IF;

  RETURN QUERY SELECT p_deployment_id,p_resulting_status,new_event_id;
END
$bp11$;

COMMIT;
