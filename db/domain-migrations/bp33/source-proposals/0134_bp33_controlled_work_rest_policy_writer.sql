-- BP33 controlled, audited authoring for versioned work/rest policy.
-- No default thresholds or policy versions are created.
BEGIN;

CREATE TABLE sw_hr.work_rest_policy_event (
  policy_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  work_rest_policy_id uuid NOT NULL REFERENCES sw_hr.work_rest_policy_version(work_rest_policy_id),
  event_kind text NOT NULL CHECK(event_kind IN ('created_draft','approved')),
  actor_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 180),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_hr.record_work_rest_policy_version(
  p_policy_ref text,
  p_policy_version integer,
  p_lifecycle_state text,
  p_effective_from_tick bigint,
  p_effective_to_tick bigint,
  p_maximum_consecutive_work_ticks bigint,
  p_minimum_rest_between_shifts_ticks bigint,
  p_rolling_window_ticks bigint,
  p_maximum_work_in_rolling_window_ticks bigint,
  p_actor_person_id integer,
  p_authority_ref text,
  p_approval_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_people,sw_runtime,sw_core
AS $bp33_policy_writer$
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
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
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
$bp33_policy_writer$;

REVOKE ALL ON TABLE sw_hr.work_rest_policy_event FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON TABLE sw_hr.work_rest_policy_event TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_hr.record_work_rest_policy_version(
  text,integer,text,bigint,bigint,bigint,bigint,bigint,bigint,integer,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.record_work_rest_policy_version(
  text,integer,text,bigint,bigint,bigint,bigint,bigint,bigint,integer,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_hr.record_work_rest_policy_version(
  text,integer,text,bigint,bigint,bigint,bigint,bigint,bigint,integer,text,text,text,text,text
) IS 'Controlled BP33 work/rest policy writer. Requires a running player-present simulation, canonical actor, explicit authority/reason/source and approval reference for approved versions. Append-only and idempotent; creates no default policy.';

COMMIT;
