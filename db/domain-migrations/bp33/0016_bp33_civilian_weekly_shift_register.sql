-- BP33 owner migration 0016 (promoted from 0289_bp33_civilian_weekly_shift_register.sql).
-- Proposal only. Verify in disposable PostgreSQL; never apply to production Neon without approval.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_hr.employment') IS NULL THEN
    RAISE EXCEPTION 'BP33 recurring shifts require the canonical employment register';
  END IF;
  IF to_regclass('sw_hr.employment_weekly_shift') IS NOT NULL THEN
    RAISE EXCEPTION 'BP33 weekly shift register already exists; reconcile before retrying';
  END IF;
END
$preflight$;

CREATE TABLE sw_hr.employment_weekly_shift (
  shift_id text PRIMARY KEY CHECK(length(btrim(shift_id)) BETWEEN 1 AND 160),
  employment_id text NOT NULL REFERENCES sw_hr.employment(employment_id),
  day_of_week smallint NOT NULL CHECK(day_of_week BETWEEN 1 AND 7),
  start_minute smallint NOT NULL CHECK(start_minute BETWEEN 0 AND 1439),
  end_minute smallint NOT NULL CHECK(end_minute BETWEEN 1 AND 1440),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  evidence_class text NOT NULL CHECK(evidence_class IN (
    'source_documented','generated_fictional_canon','gameplay_action'
  )),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 1 AND 160),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(end_minute>start_minute),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick)
);

CREATE INDEX employment_weekly_shift_assignment_idx
  ON sw_hr.employment_weekly_shift(employment_id,effective_from_tick,effective_to_tick);
CREATE INDEX employment_weekly_shift_effective_idx
  ON sw_hr.employment_weekly_shift(day_of_week,effective_from_tick,effective_to_tick);

CREATE TABLE sw_hr.employment_weekly_shift_event (
  shift_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  shift_id text NOT NULL REFERENCES sw_hr.employment_weekly_shift(shift_id),
  event_kind text NOT NULL CHECK(event_kind='shift_recorded'),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE,
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(shift_id,idempotency_key)
);

CREATE FUNCTION sw_hr.reject_civilian_weekly_shift_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr AS $immutable$
BEGIN
  RAISE EXCEPTION 'BP33 weekly shift history is append-only; record a new effective-dated shift';
END
$immutable$;

CREATE TRIGGER employment_weekly_shift_immutable
  BEFORE UPDATE OR DELETE ON sw_hr.employment_weekly_shift
  FOR EACH ROW EXECUTE FUNCTION sw_hr.reject_civilian_weekly_shift_mutation();
CREATE TRIGGER employment_weekly_shift_event_immutable
  BEFORE UPDATE OR DELETE ON sw_hr.employment_weekly_shift_event
  FOR EACH ROW EXECUTE FUNCTION sw_hr.reject_civilian_weekly_shift_mutation();

CREATE FUNCTION sw_hr.record_civilian_weekly_shift(
  p_shift_id text,p_employment_id text,p_day_of_week integer,
  p_start_minute integer,p_end_minute integer,
  p_effective_from_tick bigint,p_effective_to_tick bigint,
  p_recorded_tick bigint,p_actor_ref text,p_source_ref text,
  p_evidence_class text,p_idempotency_key text
) RETURNS TABLE(shift_id text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr
AS $record_shift$
DECLARE
  v_employment sw_hr.employment%ROWTYPE;
  v_prior sw_hr.employment_weekly_shift%ROWTYPE;
  v_weekly_minutes bigint;
BEGIN
  IF p_shift_id IS NULL OR length(btrim(p_shift_id)) NOT BETWEEN 1 AND 160
     OR p_employment_id IS NULL OR length(btrim(p_employment_id)) NOT BETWEEN 1 AND 160
     OR p_day_of_week IS NULL OR p_day_of_week NOT BETWEEN 1 AND 7
     OR p_start_minute IS NULL OR p_end_minute IS NULL
     OR p_start_minute<0 OR p_end_minute>1440 OR p_end_minute<=p_start_minute
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
     OR p_recorded_tick IS NULL OR p_recorded_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR p_evidence_class IS NULL OR p_evidence_class NOT IN (
       'source_documented','generated_fictional_canon','gameplay_action')
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 160
  THEN RAISE EXCEPTION 'invalid BP33 civilian weekly shift request'; END IF;

  SELECT * INTO v_employment FROM sw_hr.employment
  WHERE employment_id=p_employment_id FOR UPDATE;
  IF NOT FOUND OR v_employment.employment_status<>'active' THEN
    RAISE EXCEPTION 'weekly shifts require an existing active BP33 employment';
  END IF;
  IF p_effective_from_tick<v_employment.effective_from_tick
     OR (v_employment.effective_to_tick IS NOT NULL
         AND (p_effective_to_tick IS NULL OR p_effective_to_tick>v_employment.effective_to_tick))
  THEN RAISE EXCEPTION 'weekly shift effective period must fit its employment period'; END IF;

  -- Serialize all roster writes for this employee, including across employers.
  PERFORM pg_advisory_xact_lock(hashtextextended('BP33:CIVILIAN:ROSTER:'||v_employment.person_id::text,0));

  SELECT * INTO v_prior FROM sw_hr.employment_weekly_shift
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_prior.shift_id,v_prior.employment_id,v_prior.day_of_week,
      v_prior.start_minute,v_prior.end_minute,v_prior.effective_from_tick,
      v_prior.effective_to_tick,v_prior.recorded_tick,v_prior.actor_ref,
      v_prior.source_ref,v_prior.evidence_class)
      IS DISTINCT FROM
      ROW(p_shift_id,p_employment_id,p_day_of_week,p_start_minute,p_end_minute,
      p_effective_from_tick,p_effective_to_tick,p_recorded_tick,p_actor_ref,
      p_source_ref,p_evidence_class)
    THEN RAISE EXCEPTION 'BP33 weekly shift idempotency replay conflicts with original'; END IF;
    RETURN QUERY SELECT v_prior.shift_id,true;
    RETURN;
  END IF;

  IF EXISTS(SELECT 1 FROM sw_hr.employment_weekly_shift AS existing_shift WHERE existing_shift.shift_id=p_shift_id) THEN
    RAISE EXCEPTION 'BP33 weekly shift ID already exists under another request';
  END IF;

  SELECT COALESCE(sum(s.end_minute-s.start_minute),0)
    INTO v_weekly_minutes
  FROM sw_hr.employment_weekly_shift s
  WHERE s.employment_id=p_employment_id
    AND (s.effective_to_tick IS NULL OR s.effective_to_tick>p_effective_from_tick)
    AND (p_effective_to_tick IS NULL OR s.effective_from_tick<p_effective_to_tick);
  IF v_weekly_minutes+(p_end_minute-p_start_minute)>
       round(COALESCE(v_employment.weekly_hours,0)*60)::bigint
  THEN RAISE EXCEPTION 'BP33 weekly shifts exceed contracted employment hours'; END IF;

  IF EXISTS(
    SELECT 1
    FROM sw_hr.employment_weekly_shift s
    JOIN sw_hr.employment e ON e.employment_id=s.employment_id
    WHERE e.person_id=v_employment.person_id
      AND s.day_of_week=p_day_of_week
      AND s.start_minute<p_end_minute AND p_start_minute<s.end_minute
      AND (s.effective_to_tick IS NULL OR s.effective_to_tick>p_effective_from_tick)
      AND (p_effective_to_tick IS NULL OR s.effective_from_tick<p_effective_to_tick)
  ) THEN RAISE EXCEPTION 'BP33 employee already has an overlapping weekly shift'; END IF;

  INSERT INTO sw_hr.employment_weekly_shift(
    shift_id,employment_id,day_of_week,start_minute,end_minute,
    effective_from_tick,effective_to_tick,recorded_tick,actor_ref,
    source_ref,evidence_class,idempotency_key
  ) VALUES (
    p_shift_id,p_employment_id,p_day_of_week,p_start_minute,p_end_minute,
    p_effective_from_tick,p_effective_to_tick,p_recorded_tick,p_actor_ref,
    p_source_ref,p_evidence_class,p_idempotency_key
  );

  INSERT INTO sw_hr.employment_weekly_shift_event(
    shift_id,event_kind,actor_ref,source_ref,idempotency_key,recorded_tick
  ) VALUES (
    p_shift_id,'shift_recorded',p_actor_ref,p_source_ref,p_idempotency_key,p_recorded_tick
  );
  RETURN QUERY SELECT p_shift_id,false;
END
$record_shift$;

REVOKE ALL ON sw_hr.employment_weekly_shift,sw_hr.employment_weekly_shift_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_hr.employment_weekly_shift,sw_hr.employment_weekly_shift_event
  TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_hr.reject_civilian_weekly_shift_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_hr.record_civilian_weekly_shift(
  text,text,integer,integer,integer,bigint,bigint,bigint,text,text,text,text
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_hr.record_civilian_weekly_shift(
  text,text,integer,integer,integer,bigint,bigint,bigint,text,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_hr.employment_weekly_shift IS
  'BP33 explicit recurring weekly shift slots for an existing civilian employment. Times are local simulation-week minutes; effective periods are simulation ticks. Append-only; no shift times are inferred from a reusable work-pattern template.';
COMMENT ON FUNCTION sw_hr.record_civilian_weekly_shift(
  text,text,integer,integer,integer,bigint,bigint,bigint,text,text,text,text
) IS 'Controlled, idempotent BP33 shift writer. Checks active canonical employment, contracted weekly hours and employee-wide overlapping slots; command role only.';

COMMIT;
