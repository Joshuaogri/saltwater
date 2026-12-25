-- Permit only the initial Chief's exact approved 8-hour opening policy
-- while the world is stopped/player-absent at tick zero. Ordinary policy
-- changes still require a running player-present world.
BEGIN;
CREATE OR REPLACE FUNCTION sw_hr.record_work_rest_policy_version(p_policy_ref text, p_policy_version integer, p_lifecycle_state text, p_effective_from_tick bigint, p_effective_to_tick bigint, p_maximum_consecutive_work_ticks bigint, p_minimum_rest_between_shifts_ticks bigint, p_rolling_window_ticks bigint, p_maximum_work_in_rolling_window_ticks bigint, p_actor_person_id integer, p_authority_ref text, p_approval_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_hr', 'sw_people', 'sw_runtime', 'sw_core'
AS $function$
DECLARE
  v_tick bigint;
  v_policy_id uuid;
  v_event_id bigint;
  v_event_type smallint;
  v_existing sw_hr.work_rest_policy_version%ROWTYPE;
BEGIN
  IF length(btrim(coalesce(p_policy_ref,''))) NOT BETWEEN 3 AND 160
     OR p_policy_version IS NULL OR p_policy_version<=0
     OR p_lifecycle_state NOT IN ('draft','approved')
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
     OR p_maximum_consecutive_work_ticks IS NULL OR p_maximum_consecutive_work_ticks<=0
     OR p_minimum_rest_between_shifts_ticks IS NULL OR p_minimum_rest_between_shifts_ticks<=0
     OR p_rolling_window_ticks IS NULL OR p_rolling_window_ticks<=0
     OR p_maximum_work_in_rolling_window_ticks IS NULL
     OR p_maximum_work_in_rolling_window_ticks<=0
     OR p_maximum_work_in_rolling_window_ticks>p_rolling_window_ticks
     OR p_actor_person_id IS NULL
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR (p_lifecycle_state='approved' AND length(btrim(coalesce(p_approval_ref,''))) NOT BETWEEN 3 AND 200)
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'invalid BP33 work/rest policy version request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP33:WORK-REST:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_hr.work_rest_policy_version
  WHERE source_ref=p_source_ref OR (policy_ref=p_policy_ref AND policy_version=p_policy_version);
  IF FOUND THEN
    IF v_existing.policy_ref<>p_policy_ref
       OR v_existing.policy_version<>p_policy_version
       OR v_existing.lifecycle_state<>p_lifecycle_state
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.effective_to_tick IS DISTINCT FROM p_effective_to_tick
       OR v_existing.maximum_consecutive_work_ticks<>p_maximum_consecutive_work_ticks
       OR v_existing.minimum_rest_between_shifts_ticks<>p_minimum_rest_between_shifts_ticks
       OR v_existing.rolling_window_ticks<>p_rolling_window_ticks
       OR v_existing.maximum_work_in_rolling_window_ticks<>p_maximum_work_in_rolling_window_ticks
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP33 work/rest policy idempotency or version reference conflicts with existing policy';
    END IF;
    RETURN v_existing.work_rest_policy_id;
  END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND (
    (state=2 AND player_present AND NOT bootstrap_open)
    OR (
      state=0 AND NOT player_present AND NOT bootstrap_open AND world_tick=0
      AND p_policy_ref='SWPS-POLICE-OPENING-8H'
      AND p_policy_version=1
      AND p_lifecycle_state='approved'
      AND p_effective_from_tick=0
      AND p_effective_to_tick IS NULL
      AND p_maximum_consecutive_work_ticks=480
      AND p_minimum_rest_between_shifts_ticks=660
      AND p_rolling_window_ticks=20160
      AND p_maximum_work_in_rolling_window_ticks=5760
      AND p_approval_ref='BP05:CHIEF:OPENING:WORK-REST:'||
        (SELECT t.term_id::text FROM sw_police.chief_term t
         WHERE t.term_number=1 AND t.starts_at_tick=0
           AND t.renewal_of_term_id IS NULL)
      AND p_authority_ref=p_approval_ref
      AND p_source_ref='BP08:OPENING:WORK-REST:'||
        (SELECT t.term_id::text FROM sw_police.chief_term t
         WHERE t.term_number=1 AND t.starts_at_tick=0
           AND t.renewal_of_term_id IS NULL)
      AND p_idempotency_key='BP08:OPENING:WORK-REST:V1'
      AND p_actor_person_id=(
        SELECT p.person_id
        FROM sw_police.chief_term t
        JOIN sw_police.personnel p ON p.personnel_id=t.personnel_id
        WHERE t.term_number=1 AND t.starts_at_tick=0
          AND t.renewal_of_term_id IS NULL
      )
      AND EXISTS(
        SELECT 1
        FROM sw_police.chief_term t
        JOIN sw_police.personnel p ON p.personnel_id=t.personnel_id
        JOIN sw_hr.employment e ON e.person_id=p.person_id
        WHERE t.term_number=1 AND t.starts_at_tick=0
          AND t.renewal_of_term_id IS NULL
          AND t.ends_at_tick_exclusive=2629440
          AND t.personnel_id IS NOT NULL
          AND p.personnel_id IS NOT NULL
          AND p.person_id=p_actor_person_id
          AND e.employer_organisation_id='SWPS-DEP-001'
          AND e.employment_status='active'
          AND e.effective_from_tick=0
      )
    )
  ) FOR UPDATE;
  IF p_effective_from_tick<v_tick THEN
    RAISE EXCEPTION 'work/rest policy cannot be backdated before current simulation tick';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_people.person WHERE person_id=p_actor_person_id) THEN
    RAISE EXCEPTION 'work/rest policy actor must be a canonical BP03 person';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='HR_WORK_REST_POLICY_VERSION_RECORDED';
  IF v_event_type IS NULL THEN
    INSERT INTO sw_core.event_type(event_code,description)
    VALUES ('HR_WORK_REST_POLICY_VERSION_RECORDED','BP33 work/rest policy version created or approved')
    RETURNING event_type_id INTO v_event_type;
  END IF;

  INSERT INTO sw_hr.work_rest_policy_version(
    policy_ref,policy_version,lifecycle_state,effective_from_tick,effective_to_tick,
    maximum_consecutive_work_ticks,minimum_rest_between_shifts_ticks,
    rolling_window_ticks,maximum_work_in_rolling_window_ticks,
    approval_ref,approved_by_person_id,approved_tick,source_ref
  ) VALUES (
    p_policy_ref,p_policy_version,p_lifecycle_state,p_effective_from_tick,p_effective_to_tick,
    p_maximum_consecutive_work_ticks,p_minimum_rest_between_shifts_ticks,
    p_rolling_window_ticks,p_maximum_work_in_rolling_window_ticks,
    CASE WHEN p_lifecycle_state='approved' THEN p_approval_ref END,
    CASE WHEN p_lifecycle_state='approved' THEN p_actor_person_id END,
    CASE WHEN p_lifecycle_state='approved' THEN v_tick END,p_source_ref
  ) RETURNING work_rest_policy_id INTO v_policy_id;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    -- simulation_event.subject_id is the canonical integer BP03 person ID;
    -- the policy reference remains in source_ref and structured attributes.
    v_event_type,clock_timestamp(),v_tick,'employment',p_actor_person_id,p_source_ref,
    jsonb_build_object('policy_ref',p_policy_ref,'policy_version',p_policy_version,
      'lifecycle_state',p_lifecycle_state,'effective_from_tick',p_effective_from_tick,
      'effective_to_tick',p_effective_to_tick,'actor_person_id',p_actor_person_id,
      'authority_ref',p_authority_ref,'approval_ref',p_approval_ref,'reason',p_reason),
    'BP33:WORK-REST:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_hr.work_rest_policy_event(
    work_rest_policy_id,event_kind,actor_person_id,authority_ref,reason,
    source_ref,idempotency_key,event_id,recorded_tick
  ) VALUES (
    v_policy_id,CASE WHEN p_lifecycle_state='approved' THEN 'approved' ELSE 'created_draft' END,
    p_actor_person_id,p_authority_ref,p_reason,p_source_ref,p_idempotency_key,v_event_id,v_tick
  );
  RETURN v_policy_id;
END
$function$
;
COMMIT;
