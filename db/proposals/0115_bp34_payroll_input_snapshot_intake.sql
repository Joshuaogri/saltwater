-- BP34 minimum payroll-input intake from authoritative BP33 employment, leave and attendance.
-- This captures source inputs only. No pay scale, gross/net calculation, pay run, payment or journal is created.
-- Disposable proposal; production Neon remains unauthorised.
BEGIN;

DO $bp34_payroll_preflight$
BEGIN
  IF to_regclass('sw_finance.budget_version') IS NULL
     OR to_regclass('sw_hr.employment') IS NULL
     OR to_regclass('sw_hr.employment_event') IS NULL
     OR to_regclass('sw_hr.leave_decision') IS NULL
     OR to_regclass('sw_hr.leave_cancellation_event') IS NULL
     OR to_regclass('sw_hr.actual_attendance') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL THEN
    RAISE EXCEPTION 'BP34 payroll-input intake requires BP33 employment/leave/attendance and BP34 finance foundations';
  END IF;
  IF to_regclass('sw_finance.payroll_input_snapshot') IS NOT NULL
     OR to_regclass('sw_finance.payroll_input_item') IS NOT NULL THEN
    RAISE EXCEPTION 'BP34 payroll-input intake already exists; reconcile before proposal 0115';
  END IF;
END
$bp34_payroll_preflight$;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PAYROLL_INPUT_SNAPSHOT_CAPTURED','BP34 captured immutable payroll input references from authoritative BP33 source records')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_finance.payroll_input_snapshot (
  snapshot_ref text PRIMARY KEY CHECK(length(btrim(snapshot_ref)) BETWEEN 3 AND 120),
  period_start_tick bigint NOT NULL CHECK(period_start_tick>=0),
  period_end_tick bigint NOT NULL CHECK(period_end_tick>period_start_tick),
  captured_tick bigint NOT NULL CHECK(captured_tick>=period_end_tick),
  input_count integer NOT NULL CHECK(input_count>=0),
  snapshot_status text NOT NULL CHECK(snapshot_status IN ('captured_pending_pay_basis','captured_empty')),
  source_watermark text NOT NULL CHECK(length(btrim(source_watermark)) BETWEEN 3 AND 240),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 3 AND 200),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 160),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE TABLE sw_finance.payroll_input_item (
  item_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  snapshot_ref text NOT NULL REFERENCES sw_finance.payroll_input_snapshot(snapshot_ref),
  employment_id text NOT NULL REFERENCES sw_hr.employment(employment_id),
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  input_kind text NOT NULL CHECK(input_kind IN ('verified_attendance','approved_leave')),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint NOT NULL CHECK(effective_to_tick>effective_from_tick),
  units_ticks bigint NOT NULL CHECK(units_ticks>0),
  source_verification_status text NOT NULL CHECK(source_verification_status IN ('verified','approved')),
  calculation_status text NOT NULL DEFAULT 'held_pay_basis_not_configured'
    CHECK(calculation_status='held_pay_basis_not_configured'),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  UNIQUE(snapshot_ref,input_kind,source_ref)
);
CREATE INDEX payroll_input_snapshot_item_idx
  ON sw_finance.payroll_input_item(snapshot_ref,input_kind,item_id);
CREATE INDEX payroll_input_employment_period_idx
  ON sw_finance.payroll_input_item(employment_id,effective_from_tick,effective_to_tick);

CREATE FUNCTION sw_finance.reject_payroll_input_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance
AS $bp34_payroll_immutable$
BEGIN
  RAISE EXCEPTION '% is append-only; capture a new BP34 payroll input snapshot',TG_TABLE_NAME;
END
$bp34_payroll_immutable$;

CREATE FUNCTION sw_finance.reject_payroll_input_truncate()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance
AS $bp34_payroll_truncate$
BEGIN
  RAISE EXCEPTION '% cannot be truncated',TG_TABLE_NAME;
END
$bp34_payroll_truncate$;

CREATE TRIGGER payroll_input_snapshot_immutable
BEFORE UPDATE OR DELETE ON sw_finance.payroll_input_snapshot
FOR EACH ROW EXECUTE FUNCTION sw_finance.reject_payroll_input_mutation();
CREATE TRIGGER payroll_input_snapshot_no_truncate
BEFORE TRUNCATE ON sw_finance.payroll_input_snapshot
FOR EACH STATEMENT EXECUTE FUNCTION sw_finance.reject_payroll_input_truncate();
CREATE TRIGGER payroll_input_item_immutable
BEFORE UPDATE OR DELETE ON sw_finance.payroll_input_item
FOR EACH ROW EXECUTE FUNCTION sw_finance.reject_payroll_input_mutation();
CREATE TRIGGER payroll_input_item_no_truncate
BEFORE TRUNCATE ON sw_finance.payroll_input_item
FOR EACH STATEMENT EXECUTE FUNCTION sw_finance.reject_payroll_input_truncate();

CREATE FUNCTION sw_finance.capture_payroll_input_snapshot(
  p_snapshot_ref text,p_period_start_tick bigint,p_period_end_tick bigint,
  p_actor_ref text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_hr,sw_people,sw_runtime,sw_core
AS $bp34_payroll_capture$
DECLARE
  v_tick bigint;
  v_old sw_finance.payroll_input_snapshot%ROWTYPE;
  v_count integer;
  v_max_event bigint;
  v_watermark text;
  v_event bigint;
  v_status text;
BEGIN
  IF p_snapshot_ref IS NULL OR length(btrim(p_snapshot_ref)) NOT BETWEEN 3 AND 120
     OR p_period_start_tick IS NULL OR p_period_start_tick<0
     OR p_period_end_tick IS NULL OR p_period_end_tick<=p_period_start_tick
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'invalid BP34 payroll input snapshot request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP34:PAYROLL-SNAPSHOT:REF:'||p_snapshot_ref,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('BP34:PAYROLL-SNAPSHOT:IDEMPOTENCY:'||p_idempotency_key,0));

  SELECT * INTO v_old FROM sw_finance.payroll_input_snapshot
    WHERE snapshot_ref=p_snapshot_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_old.snapshot_ref,v_old.period_start_tick,v_old.period_end_tick,
      v_old.actor_ref,v_old.source_ref,v_old.idempotency_key)
     IS DISTINCT FROM
     ROW(p_snapshot_ref,p_period_start_tick,p_period_end_tick,
      p_actor_ref,p_source_ref,p_idempotency_key) THEN
      RAISE EXCEPTION 'BP34 payroll input snapshot replay conflicts with original';
    END IF;
    RETURN v_old.snapshot_ref;
  END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_period_end_tick>v_tick THEN
    RAISE EXCEPTION 'BP34 payroll input period must be complete at the committed capture tick';
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.bp34_payroll_source_items (
    input_kind text NOT NULL,
    source_ref text NOT NULL,
    source_event_id bigint NOT NULL,
    employment_id text NOT NULL,
    person_id integer NOT NULL,
    effective_from_tick bigint NOT NULL,
    effective_to_tick bigint NOT NULL,
    units_ticks bigint NOT NULL,
    source_verification_status text NOT NULL,
    PRIMARY KEY(input_kind,source_ref)
  ) ON COMMIT DROP;
  TRUNCATE TABLE pg_temp.bp34_payroll_source_items;

  INSERT INTO pg_temp.bp34_payroll_source_items(
    input_kind,source_ref,source_event_id,employment_id,person_id,
    effective_from_tick,effective_to_tick,units_ticks,source_verification_status
  )
  SELECT
    'verified_attendance',a.attendance_ref,a.event_id,e.employment_id,e.person_id,
    greatest(a.actual_start_tick,p_period_start_tick),
    least(a.actual_end_tick,p_period_end_tick),
    least(a.actual_end_tick,p_period_end_tick)-greatest(a.actual_start_tick,p_period_start_tick),
    'verified'
  FROM sw_hr.actual_attendance a
  JOIN sw_hr.employment e USING(employment_id)
  WHERE a.verification_status='verified'
    AND a.attendance_status IN ('present','late','early_departure')
    AND a.actual_start_tick IS NOT NULL
    AND a.actual_start_tick<p_period_end_tick
    AND a.actual_end_tick>p_period_start_tick
    AND a.recorded_tick<=v_tick
    AND e.effective_from_tick<p_period_end_tick
    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>p_period_start_tick)

  UNION ALL

  SELECT
    'approved_leave',l.leave_ref,l.event_id,e.employment_id,e.person_id,
    greatest(l.effective_from_tick,p_period_start_tick),
    least(l.effective_to_tick,coalesce(c.cancel_tick,l.effective_to_tick),p_period_end_tick),
    least(l.effective_to_tick,coalesce(c.cancel_tick,l.effective_to_tick),p_period_end_tick)
      - greatest(l.effective_from_tick,p_period_start_tick),
    'approved'
  FROM sw_hr.leave_decision l
  JOIN sw_hr.employment e USING(employment_id)
  LEFT JOIN LATERAL (
    SELECT min(x.effective_tick) AS cancel_tick
    FROM sw_hr.leave_cancellation_event x
    WHERE x.leave_ref=l.leave_ref AND x.effective_tick<=v_tick
  ) c ON true
  WHERE l.decision_status='approved'
    AND l.decision_tick<=v_tick
    AND l.effective_from_tick<p_period_end_tick
    AND least(l.effective_to_tick,coalesce(c.cancel_tick,l.effective_to_tick),p_period_end_tick)
      > greatest(l.effective_from_tick,p_period_start_tick)
    AND e.effective_from_tick<p_period_end_tick
    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>p_period_start_tick);

  SELECT count(*)::integer,coalesce(max(source_event_id),0)
    INTO v_count,v_max_event
  FROM pg_temp.bp34_payroll_source_items;
  v_watermark:='BP33:CAPTURE_TICK:'||v_tick||':MAX_SOURCE_EVENT:'||v_max_event;
  v_status:=CASE WHEN v_count=0 THEN 'captured_empty' ELSE 'captured_pending_pay_basis' END;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,transaction_timestamp(),v_tick,'payroll_input',p_source_ref,
    jsonb_build_object('snapshot_ref',p_snapshot_ref,
      'period_start_tick',p_period_start_tick,'period_end_tick',p_period_end_tick,
      'input_count',v_count,'source_watermark',v_watermark,
      'snapshot_status',v_status,'calculation_status','held_pay_basis_not_configured'),
    'BP34:PAYROLL-INPUT:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='PAYROLL_INPUT_SNAPSHOT_CAPTURED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP34 payroll input snapshot event type is missing'; END IF;

  INSERT INTO sw_finance.payroll_input_snapshot(
    snapshot_ref,period_start_tick,period_end_tick,captured_tick,input_count,
    snapshot_status,source_watermark,actor_ref,source_ref,idempotency_key,event_id
  ) VALUES(
    p_snapshot_ref,p_period_start_tick,p_period_end_tick,v_tick,v_count,
    v_status,v_watermark,p_actor_ref,p_source_ref,p_idempotency_key,v_event
  );

  INSERT INTO sw_finance.payroll_input_item(
    snapshot_ref,employment_id,person_id,input_kind,source_ref,source_event_id,
    effective_from_tick,effective_to_tick,units_ticks,source_verification_status,
    calculation_status,recorded_tick
  )
  SELECT p_snapshot_ref,employment_id,person_id,input_kind,source_ref,source_event_id,
    effective_from_tick,effective_to_tick,units_ticks,source_verification_status,
    'held_pay_basis_not_configured',v_tick
  FROM pg_temp.bp34_payroll_source_items
  ORDER BY input_kind,source_ref;

  RETURN p_snapshot_ref;
END
$bp34_payroll_capture$;

CREATE VIEW sw_finance.payroll_input_snapshot_read
WITH (security_barrier=true)
AS
SELECT snapshot_ref,period_start_tick,period_end_tick,captured_tick,input_count,
  snapshot_status,source_watermark,actor_ref,source_ref,event_id
FROM sw_finance.payroll_input_snapshot;

CREATE VIEW sw_finance.payroll_input_item_read
WITH (security_barrier=true)
AS
SELECT item_id,snapshot_ref,employment_id,person_id,input_kind,source_ref,source_event_id,
  effective_from_tick,effective_to_tick,units_ticks,source_verification_status,
  calculation_status,recorded_tick
FROM sw_finance.payroll_input_item;

REVOKE ALL ON TABLE sw_finance.payroll_input_snapshot,sw_finance.payroll_input_item
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_finance FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_finance.reject_payroll_input_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_finance.reject_payroll_input_truncate()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_finance.capture_payroll_input_snapshot(text,bigint,bigint,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_finance.capture_payroll_input_snapshot(text,bigint,bigint,text,text,text)
  TO sw_game_command;
GRANT SELECT ON sw_finance.payroll_input_snapshot_read,sw_finance.payroll_input_item_read
  TO sw_game_readonly;

COMMIT;
