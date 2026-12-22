-- BP33 minimum NPC HR interface consumed by BP05.
-- Reuses existing BP33 employment episodes; adds approved leave availability and
-- actual employment attendance without changing BP06 service, BP08 rosters,
-- BP10 field-activity roll-call or BP34 payroll.
BEGIN;

DO $bp33_preflight$
BEGIN
  IF to_regclass('sw_hr.employment') IS NULL
     OR to_regclass('sw_hr.employment_event') IS NULL
     OR to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regclass('sw_core.event_type') IS NULL THEN
    RAISE EXCEPTION 'BP33 HR interface requires existing BP03 identity, BP33 employment and runtime/event contracts';
  END IF;
  IF to_regclass('sw_hr.leave_decision') IS NOT NULL
     OR to_regclass('sw_hr.actual_attendance') IS NOT NULL THEN
    RAISE EXCEPTION 'BP33 leave/attendance relations already exist; reconcile before proposal 0111';
  END IF;
END
$bp33_preflight$;

GRANT USAGE ON SCHEMA sw_hr TO sw_game_command,sw_game_readonly;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('HR_LEAVE_DECISION_RECORDED','A BP33 employment leave decision was recorded'),
 ('HR_LEAVE_CANCELLED','An approved BP33 leave interval was cancelled'),
 ('HR_ACTUAL_ATTENDANCE_RECORDED','A BP33 actual employment attendance record was recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_hr.leave_decision (
  leave_ref text PRIMARY KEY CHECK(length(btrim(leave_ref)) BETWEEN 3 AND 100),
  employment_id text NOT NULL REFERENCES sw_hr.employment(employment_id),
  leave_category text NOT NULL CHECK(leave_category IN
    ('annual','personal','training','public_service','other')),
  decision_status text NOT NULL CHECK(decision_status IN ('approved','declined')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint NOT NULL CHECK(effective_to_tick>effective_from_tick),
  decision_tick bigint NOT NULL CHECK(decision_tick>=0),
  decision_maker_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  policy_ref text NOT NULL CHECK(length(btrim(policy_ref)) BETWEEN 3 AND 160),
  rationale text NOT NULL CHECK(length(btrim(rationale)) BETWEEN 10 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 160),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX hr_leave_employment_interval_idx
  ON sw_hr.leave_decision(employment_id,effective_from_tick,effective_to_tick);

CREATE TABLE sw_hr.leave_cancellation_event (
  cancellation_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  leave_ref text NOT NULL UNIQUE REFERENCES sw_hr.leave_decision(leave_ref),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 160),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE TABLE sw_hr.actual_attendance (
  attendance_ref text PRIMARY KEY CHECK(length(btrim(attendance_ref)) BETWEEN 3 AND 100),
  employment_id text NOT NULL REFERENCES sw_hr.employment(employment_id),
  planned_shift_ref text NOT NULL CHECK(length(btrim(planned_shift_ref)) BETWEEN 3 AND 200),
  attendance_status text NOT NULL CHECK(attendance_status IN
    ('present','late','early_departure','absent','excused','unverified')),
  verification_status text NOT NULL CHECK(verification_status IN
    ('reported','verified','disputed','unverified')),
  actual_start_tick bigint,
  actual_end_tick bigint,
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  actor_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 160),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(employment_id,planned_shift_ref),
  CHECK((actual_start_tick IS NULL)=(actual_end_tick IS NULL)),
  CHECK(actual_start_tick IS NULL OR
    (actual_start_tick>=0 AND actual_end_tick>=actual_start_tick)),
  CHECK(attendance_status NOT IN ('present','late','early_departure')
    OR actual_start_tick IS NOT NULL)
);
CREATE INDEX hr_attendance_employment_tick_idx
  ON sw_hr.actual_attendance(employment_id,recorded_tick DESC);

CREATE FUNCTION sw_hr.reject_hr_history_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr
AS $bp33_immutable$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new BP33 HR event',TG_TABLE_NAME;
END
$bp33_immutable$;

CREATE FUNCTION sw_hr.reject_hr_history_truncate()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr
AS $bp33_truncate$
BEGIN
  RAISE EXCEPTION '% cannot be truncated',TG_TABLE_NAME;
END
$bp33_truncate$;

DO $bp33_triggers$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['leave_decision','leave_cancellation_event','actual_attendance'] LOOP
    EXECUTE format('CREATE TRIGGER %I_immutable BEFORE UPDATE OR DELETE ON sw_hr.%I FOR EACH ROW EXECUTE FUNCTION sw_hr.reject_hr_history_mutation()',t,t);
    EXECUTE format('CREATE TRIGGER %I_no_truncate BEFORE TRUNCATE ON sw_hr.%I FOR EACH STATEMENT EXECUTE FUNCTION sw_hr.reject_hr_history_truncate()',t,t);
  END LOOP;
END
$bp33_triggers$;

CREATE FUNCTION sw_hr.record_leave_decision(
  p_leave_ref text,p_employment_id text,p_leave_category text,p_decision_status text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_decision_maker_person_id integer,
  p_authority_ref text,p_policy_ref text,p_rationale text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_people,sw_runtime,sw_core
AS $bp33_leave$
DECLARE
  v_tick bigint;
  v_event bigint;
  v_old sw_hr.leave_decision%ROWTYPE;
BEGIN
  IF p_leave_ref IS NULL OR length(btrim(p_leave_ref)) NOT BETWEEN 3 AND 100
     OR p_employment_id IS NULL
     OR p_leave_category NOT IN ('annual','personal','training','public_service','other')
     OR p_decision_status NOT IN ('approved','declined')
     OR p_effective_from_tick IS NULL OR p_effective_to_tick IS NULL
     OR p_effective_from_tick<0 OR p_effective_to_tick<=p_effective_from_tick
     OR p_decision_maker_person_id IS NULL
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_policy_ref,''))) NOT BETWEEN 3 AND 160
     OR length(btrim(coalesce(p_rationale,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'invalid BP33 leave decision request';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP33:LEAVE:'||p_leave_ref,0));
  SELECT * INTO v_old FROM sw_hr.leave_decision
    WHERE leave_ref=p_leave_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_old.leave_ref,v_old.employment_id,v_old.leave_category,v_old.decision_status,
      v_old.effective_from_tick,v_old.effective_to_tick,v_old.decision_maker_person_id,
      v_old.authority_ref,v_old.policy_ref,v_old.rationale,v_old.source_ref,v_old.idempotency_key)
     IS DISTINCT FROM
     ROW(p_leave_ref,p_employment_id,p_leave_category,p_decision_status,
      p_effective_from_tick,p_effective_to_tick,p_decision_maker_person_id,
      p_authority_ref,p_policy_ref,p_rationale,p_source_ref,p_idempotency_key) THEN
      RAISE EXCEPTION 'BP33 leave decision replay conflicts with original';
    END IF;
    RETURN v_old.leave_ref;
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_from_tick<v_tick THEN
    RAISE EXCEPTION 'BP33 leave cannot be newly approved for a past interval';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_hr.employment e
    WHERE e.employment_id=p_employment_id AND e.employment_status='active'
      AND e.effective_from_tick<=p_effective_from_tick
      AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_effective_to_tick)
  ) THEN
    RAISE EXCEPTION 'BP33 leave must fit within an existing active employment episode';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_people.person WHERE person_id=p_decision_maker_person_id) THEN
    RAISE EXCEPTION 'BP33 leave decision-maker must be a canonical BP03 person';
  END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'employment',p_source_ref,
    jsonb_build_object('leave_ref',p_leave_ref,'employment_id',p_employment_id,
      'decision_status',p_decision_status,'effective_from_tick',p_effective_from_tick,
      'effective_to_tick',p_effective_to_tick,'decision_maker_person_id',p_decision_maker_person_id),
    'BP33:LEAVE:'||p_idempotency_key
    FROM sw_core.event_type WHERE event_code='HR_LEAVE_DECISION_RECORDED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP33 leave decision event type is missing'; END IF;
  INSERT INTO sw_hr.leave_decision(
    leave_ref,employment_id,leave_category,decision_status,effective_from_tick,effective_to_tick,
    decision_tick,decision_maker_person_id,authority_ref,policy_ref,rationale,source_ref,idempotency_key,event_id
  ) VALUES(
    p_leave_ref,p_employment_id,p_leave_category,p_decision_status,p_effective_from_tick,p_effective_to_tick,
    v_tick,p_decision_maker_person_id,p_authority_ref,p_policy_ref,p_rationale,p_source_ref,p_idempotency_key,v_event
  );
  RETURN p_leave_ref;
END
$bp33_leave$;

CREATE FUNCTION sw_hr.cancel_approved_leave(
  p_leave_ref text,p_effective_tick bigint,p_actor_person_id integer,
  p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_people,sw_runtime,sw_core
AS $bp33_leave_cancel$
DECLARE
  v_tick bigint;
  v_event bigint;
  v_leave sw_hr.leave_decision%ROWTYPE;
  v_old sw_hr.leave_cancellation_event%ROWTYPE;
BEGIN
  IF p_leave_ref IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_actor_person_id IS NULL
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'invalid BP33 leave cancellation request';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP33:LEAVE-CANCEL:'||p_leave_ref,0));
  SELECT * INTO v_old FROM sw_hr.leave_cancellation_event
    WHERE leave_ref=p_leave_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_old.leave_ref,v_old.effective_tick,v_old.actor_person_id,v_old.authority_ref,
      v_old.reason,v_old.source_ref,v_old.idempotency_key)
     IS DISTINCT FROM
     ROW(p_leave_ref,p_effective_tick,p_actor_person_id,p_authority_ref,
      p_reason,p_source_ref,p_idempotency_key) THEN
      RAISE EXCEPTION 'BP33 leave cancellation replay conflicts with original';
    END IF;
    RETURN p_leave_ref;
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  SELECT * INTO STRICT v_leave FROM sw_hr.leave_decision WHERE leave_ref=p_leave_ref FOR SHARE;
  IF v_leave.decision_status<>'approved'
     OR p_effective_tick<v_tick
     OR p_effective_tick<v_leave.decision_tick
     OR p_effective_tick>=v_leave.effective_to_tick
     OR NOT EXISTS(SELECT 1 FROM sw_people.person WHERE person_id=p_actor_person_id) THEN
    RAISE EXCEPTION 'BP33 cancellation requires an approved leave and valid effective actor/time';
  END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'employment',p_source_ref,
    jsonb_build_object('leave_ref',p_leave_ref,'effective_tick',p_effective_tick,
      'actor_person_id',p_actor_person_id,'authority_ref',p_authority_ref),
    'BP33:LEAVE-CANCEL:'||p_idempotency_key
    FROM sw_core.event_type WHERE event_code='HR_LEAVE_CANCELLED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP33 leave cancellation event type is missing'; END IF;
  INSERT INTO sw_hr.leave_cancellation_event(
    leave_ref,effective_tick,actor_person_id,authority_ref,reason,source_ref,idempotency_key,event_id
  ) VALUES(p_leave_ref,p_effective_tick,p_actor_person_id,p_authority_ref,
    p_reason,p_source_ref,p_idempotency_key,v_event);
  RETURN p_leave_ref;
END
$bp33_leave_cancel$;

CREATE FUNCTION sw_hr.approved_leave_at_tick(p_tick bigint)
RETURNS TABLE(
  leave_ref text,employment_id text,person_id integer,leave_category text,
  effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_hr
AS $bp33_leave_read$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP33 leave reader requires a non-negative effective tick';
  END IF;
  RETURN QUERY
  SELECT l.leave_ref,l.employment_id,e.person_id,l.leave_category,
    l.effective_from_tick,l.effective_to_tick
  FROM sw_hr.leave_decision l
  JOIN sw_hr.employment e USING(employment_id)
  WHERE l.decision_status='approved'
    AND l.effective_from_tick<=p_tick AND p_tick<l.effective_to_tick
    AND e.employment_status='active'
    AND e.effective_from_tick<=p_tick
    AND (e.effective_to_tick IS NULL OR p_tick<e.effective_to_tick)
    AND NOT EXISTS(
      SELECT 1 FROM sw_hr.leave_cancellation_event c
      WHERE c.leave_ref=l.leave_ref AND c.effective_tick<=p_tick
    );
END
$bp33_leave_read$;

CREATE FUNCTION sw_hr.employment_availability_at_tick(p_tick bigint)
RETURNS TABLE(employment_id text,person_id integer,availability_status text,leave_ref text)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_hr
AS $bp33_availability$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP33 availability reader requires a non-negative effective tick';
  END IF;
  RETURN QUERY
  SELECT e.employment_id,e.person_id,
    CASE WHEN l.leave_ref IS NULL THEN 'not_on_approved_leave' ELSE 'on_approved_leave' END,
    l.leave_ref
  FROM sw_hr.employment e
  LEFT JOIN LATERAL sw_hr.approved_leave_at_tick(p_tick) l
    ON l.employment_id=e.employment_id
  WHERE e.employment_status='active'
    AND e.effective_from_tick<=p_tick
    AND (e.effective_to_tick IS NULL OR p_tick<e.effective_to_tick);
END
$bp33_availability$;

CREATE FUNCTION sw_hr.record_actual_attendance(
  p_attendance_ref text,p_employment_id text,p_planned_shift_ref text,
  p_attendance_status text,p_verification_status text,
  p_actual_start_tick bigint,p_actual_end_tick bigint,p_actor_person_id integer,
  p_source_ref text,p_reason text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_people,sw_runtime,sw_core
AS $bp33_attendance$
DECLARE
  v_tick bigint;
  v_event bigint;
  v_old sw_hr.actual_attendance%ROWTYPE;
BEGIN
  IF p_attendance_ref IS NULL OR length(btrim(p_attendance_ref)) NOT BETWEEN 3 AND 100
     OR p_employment_id IS NULL
     OR length(btrim(coalesce(p_planned_shift_ref,''))) NOT BETWEEN 3 AND 200
     OR p_attendance_status NOT IN ('present','late','early_departure','absent','excused','unverified')
     OR p_verification_status NOT IN ('reported','verified','disputed','unverified')
     OR (p_actual_start_tick IS NULL) IS DISTINCT FROM (p_actual_end_tick IS NULL)
     OR (p_actual_start_tick IS NOT NULL AND
       (p_actual_start_tick<0 OR p_actual_end_tick<p_actual_start_tick))
     OR (p_attendance_status IN ('present','late','early_departure') AND p_actual_start_tick IS NULL)
     OR p_actor_person_id IS NULL
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'invalid BP33 actual attendance request';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP33:ATTENDANCE:'||p_attendance_ref,0));
  SELECT * INTO v_old FROM sw_hr.actual_attendance
    WHERE attendance_ref=p_attendance_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_old.attendance_ref,v_old.employment_id,v_old.planned_shift_ref,
      v_old.attendance_status,v_old.verification_status,v_old.actual_start_tick,
      v_old.actual_end_tick,v_old.actor_person_id,v_old.source_ref,v_old.reason,v_old.idempotency_key)
     IS DISTINCT FROM
     ROW(p_attendance_ref,p_employment_id,p_planned_shift_ref,
      p_attendance_status,p_verification_status,p_actual_start_tick,
      p_actual_end_tick,p_actor_person_id,p_source_ref,p_reason,p_idempotency_key) THEN
      RAISE EXCEPTION 'BP33 attendance replay conflicts with original';
    END IF;
    RETURN v_old.attendance_ref;
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF NOT EXISTS(
    SELECT 1 FROM sw_hr.employment e
    WHERE e.employment_id=p_employment_id AND e.employment_status='active'
      AND e.effective_from_tick<=COALESCE(p_actual_start_tick,v_tick)
      AND (e.effective_to_tick IS NULL OR COALESCE(p_actual_end_tick,v_tick)<e.effective_to_tick)
  ) THEN
    RAISE EXCEPTION 'BP33 attendance must reference an active employment episode at the actual tick';
  END IF;
  IF p_actual_end_tick IS NOT NULL AND p_actual_end_tick>v_tick THEN
    RAISE EXCEPTION 'BP33 actual attendance cannot be recorded for a future time';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_people.person WHERE person_id=p_actor_person_id) THEN
    RAISE EXCEPTION 'BP33 attendance actor must be a canonical BP03 person';
  END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'employment',p_source_ref,
    jsonb_build_object('attendance_ref',p_attendance_ref,'employment_id',p_employment_id,
      'planned_shift_ref',p_planned_shift_ref,'attendance_status',p_attendance_status,
      'verification_status',p_verification_status,'actor_person_id',p_actor_person_id),
    'BP33:ATTENDANCE:'||p_idempotency_key
    FROM sw_core.event_type WHERE event_code='HR_ACTUAL_ATTENDANCE_RECORDED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP33 attendance event type is missing'; END IF;
  INSERT INTO sw_hr.actual_attendance(
    attendance_ref,employment_id,planned_shift_ref,attendance_status,verification_status,
    actual_start_tick,actual_end_tick,recorded_tick,actor_person_id,source_ref,reason,idempotency_key,event_id
  ) VALUES(
    p_attendance_ref,p_employment_id,p_planned_shift_ref,p_attendance_status,p_verification_status,
    p_actual_start_tick,p_actual_end_tick,v_tick,p_actor_person_id,p_source_ref,p_reason,p_idempotency_key,v_event
  );
  RETURN p_attendance_ref;
END
$bp33_attendance$;

CREATE VIEW sw_hr.actual_attendance_reference
WITH (security_barrier=true)
AS
SELECT a.attendance_ref,a.employment_id,e.person_id,a.planned_shift_ref,
  a.attendance_status,a.verification_status,a.actual_start_tick,a.actual_end_tick,
  a.recorded_tick,a.actor_person_id,a.source_ref
FROM sw_hr.actual_attendance a
JOIN sw_hr.employment e USING(employment_id);

REVOKE ALL ON TABLE sw_hr.leave_decision,sw_hr.leave_cancellation_event,sw_hr.actual_attendance
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_hr FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_hr.reject_hr_history_mutation() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_hr.reject_hr_history_truncate() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_hr.record_leave_decision(text,text,text,text,bigint,bigint,integer,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_hr.cancel_approved_leave(text,bigint,integer,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_hr.approved_leave_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_hr.employment_availability_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_hr.record_actual_attendance(text,text,text,text,text,bigint,bigint,integer,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.record_leave_decision(text,text,text,text,bigint,bigint,integer,text,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.cancel_approved_leave(text,bigint,integer,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.approved_leave_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.employment_availability_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.record_actual_attendance(text,text,text,text,text,bigint,bigint,integer,text,text,text)
  TO sw_game_command;
GRANT SELECT ON sw_hr.actual_attendance_reference TO sw_game_readonly;

COMMIT;
