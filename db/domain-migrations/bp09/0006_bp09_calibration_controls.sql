-- BP09 model-level calibration requirements, immutable certificates and return-to-service gate.
-- No calibration standards, intervals or tolerance values are seeded.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
     OR to_regclass('sw_police.resource_work_order') IS NULL THEN
    RAISE EXCEPTION 'BP09 calibration requires authorized resource and work-order writers';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_calibration_requirement (
  resource_model_id text PRIMARY KEY REFERENCES sw_police.resource_model(resource_model_id) ON DELETE RESTRICT,
  calibration_standard_ref text NOT NULL CHECK(length(btrim(calibration_standard_ref)) BETWEEN 1 AND 200),
  procedure_version text NOT NULL CHECK(length(btrim(procedure_version)) BETWEEN 1 AND 120),
  interval_ticks bigint NOT NULL CHECK(interval_ticks>0),
  maximum_drift numeric(18,6) CHECK(maximum_drift IS NULL OR maximum_drift>=0),
  unit_of_measure text NOT NULL CHECK(length(btrim(unit_of_measure)) BETWEEN 1 AND 40),
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_police.resource_asset_calibration (
  calibration_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  work_order_id text REFERENCES sw_police.resource_work_order(work_order_id) ON DELETE RESTRICT,
  calibration_standard_ref text NOT NULL,
  procedure_version text NOT NULL,
  provider_ref text NOT NULL,
  technician_ref text NOT NULL,
  outcome text NOT NULL CHECK(outcome IN ('passed','out_of_tolerance','failed')),
  as_found_value numeric(18,6) NOT NULL,
  as_left_value numeric(18,6) NOT NULL,
  tolerance_limit numeric(18,6) NOT NULL CHECK(tolerance_limit>=0),
  certificate_ref text NOT NULL,
  calibrated_tick bigint NOT NULL CHECK(calibrated_tick>=0),
  next_due_tick bigint NOT NULL CHECK(next_due_tick>calibrated_tick),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_calibration_latest_idx
  ON sw_police.resource_asset_calibration(asset_id,calibrated_tick DESC,calibration_id);

CREATE TRIGGER resource_calibration_requirement_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_calibration_requirement
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_calibration_requirement_no_truncate
BEFORE TRUNCATE ON sw_police.resource_calibration_requirement
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_calibration_requirement_no_truncate
BEFORE TRUNCATE ON sw_police.resource_calibration_requirement
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_calibration_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_calibration
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_calibration_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_calibration
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_calibration_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_calibration
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_CALIBRATION_REQUIREMENT_SET','Model-level calibration requirement registered'),
 ('RESOURCE_ASSET_CALIBRATED','Police resource calibration result recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_set_calibration_requirement(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_resource_model_id text,p_standard_ref text,p_procedure_version text,
  p_interval_ticks bigint,p_maximum_drift numeric,p_unit_of_measure text,
  p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_calibration_requirement$
DECLARE actor text; prior sw_police.resource_calibration_requirement%ROWTYPE;
  event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_calibration_requirement',p_resource_model_id,p_expected_tick);
  IF p_interval_ticks IS NULL OR p_interval_ticks<=0 OR p_maximum_drift<0
     OR p_standard_ref IS NULL OR length(btrim(p_standard_ref)) NOT BETWEEN 1 AND 200
     OR p_procedure_version IS NULL OR length(btrim(p_procedure_version)) NOT BETWEEN 1 AND 120
     OR p_unit_of_measure IS NULL OR length(btrim(p_unit_of_measure)) NOT BETWEEN 1 AND 40 THEN
    RAISE EXCEPTION 'BP09 calibration requirement needs an approved standard, procedure, interval and tolerance';
  END IF;
  attrs:=jsonb_build_object('operation','calibration_requirement_set',
    'resource_model_id',p_resource_model_id,'standard_ref',p_standard_ref,
    'procedure_version',p_procedure_version,'interval_ticks',p_interval_ticks,
    'maximum_drift',p_maximum_drift,'unit_of_measure',p_unit_of_measure,'decision_id',p_decision_id);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'resource_model_id'=p_resource_model_id
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'standard_ref'=p_standard_ref
        AND e.attributes->>'procedure_version'=p_procedure_version
        AND e.attributes->>'interval_ticks'=p_interval_ticks::text
        AND e.attributes->>'maximum_drift' IS NOT DISTINCT FROM p_maximum_drift::text
        AND e.attributes->>'unit_of_measure'=p_unit_of_measure;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 calibration requirement idempotency conflict'; END IF;
    RETURN p_resource_model_id;
  END IF;
  SELECT * INTO prior FROM sw_police.resource_calibration_requirement
    WHERE resource_model_id=p_resource_model_id;
  IF FOUND THEN
    IF (prior.calibration_standard_ref,prior.procedure_version,prior.interval_ticks,
        prior.maximum_drift,prior.unit_of_measure,prior.source_ref)
       IS DISTINCT FROM (p_standard_ref,p_procedure_version,p_interval_ticks,
        p_maximum_drift,p_unit_of_measure,p_source_ref) THEN
      RAISE EXCEPTION 'calibration requirement is immutable; create a separately approved model version';
    END IF;
    RAISE EXCEPTION 'calibration requirement already exists; replay the original idempotency key';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_CALIBRATION_REQUIREMENT_SET',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_calibration_requirement(
    resource_model_id,calibration_standard_ref,procedure_version,interval_ticks,
    maximum_drift,unit_of_measure,source_ref
  ) VALUES(p_resource_model_id,p_standard_ref,p_procedure_version,p_interval_ticks,
    p_maximum_drift,p_unit_of_measure,p_source_ref);
  RETURN p_resource_model_id;
END
$bp09_calibration_requirement$;

CREATE FUNCTION sw_police.bp09_record_asset_calibration(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_calibration_id text,p_asset_id text,p_work_order_id text,
  p_standard_ref text,p_procedure_version text,p_provider_ref text,p_technician_ref text,
  p_outcome text,p_as_found numeric,p_as_left numeric,p_tolerance_limit numeric,
  p_certificate_ref text,p_next_due_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_calibration$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; req sw_police.resource_calibration_requirement%ROWTYPE;
  wo sw_police.resource_work_order%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  IF p_calibration_id IS NULL OR length(btrim(p_calibration_id)) NOT BETWEEN 1 AND 180
     OR p_standard_ref IS NULL OR length(btrim(p_standard_ref)) NOT BETWEEN 1 AND 200
     OR p_procedure_version IS NULL OR length(btrim(p_procedure_version)) NOT BETWEEN 1 AND 120
     OR p_outcome IS NULL OR p_outcome NOT IN ('passed','out_of_tolerance','failed')
     OR p_as_found IS NULL OR p_as_left IS NULL OR p_tolerance_limit IS NULL OR p_tolerance_limit<0
     OR p_next_due_tick IS NULL OR p_next_due_tick<=p_expected_tick
     OR p_provider_ref IS NULL OR length(btrim(p_provider_ref)) NOT BETWEEN 1 AND 200
     OR p_technician_ref IS NULL OR length(btrim(p_technician_ref)) NOT BETWEEN 1 AND 200
     OR p_certificate_ref IS NULL OR length(btrim(p_certificate_ref)) NOT BETWEEN 1 AND 240
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 calibration requires readings, tolerance, provider, technician, certificate and due tick';
  END IF;
  attrs:=jsonb_build_object('operation','asset_calibration','calibration_id',p_calibration_id,
    'asset_id',p_asset_id,'work_order_id',p_work_order_id,'standard_ref',p_standard_ref,
    'procedure_version',p_procedure_version,'provider_ref',p_provider_ref,'technician_ref',p_technician_ref,
    'outcome',p_outcome,'as_found',p_as_found,'as_left',p_as_left,'tolerance',p_tolerance_limit,
    'certificate_ref',p_certificate_ref,'next_due_tick',p_next_due_tick,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'calibration_id'=p_calibration_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'outcome'=p_outcome
        AND e.attributes->>'standard_ref'=p_standard_ref
        AND e.attributes->>'procedure_version'=p_procedure_version
        AND e.attributes->>'provider_ref'=p_provider_ref AND e.attributes->>'technician_ref'=p_technician_ref
        AND e.attributes->>'as_found'=p_as_found::text AND e.attributes->>'as_left'=p_as_left::text
        AND e.attributes->>'tolerance'=p_tolerance_limit::text
        AND e.attributes->>'certificate_ref'=p_certificate_ref
        AND e.attributes->>'next_due_tick'=p_next_due_tick::text
        AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 calibration idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  SELECT * INTO STRICT req FROM sw_police.resource_calibration_requirement
    WHERE resource_model_id=asset.resource_model_id;
  IF req.calibration_standard_ref<>p_standard_ref OR req.procedure_version<>p_procedure_version
     OR p_next_due_tick>p_expected_tick+req.interval_ticks
     OR (req.maximum_drift IS NOT NULL AND p_tolerance_limit>req.maximum_drift) THEN
    RAISE EXCEPTION 'calibration standard, procedure, interval or tolerance does not satisfy the model requirement';
  END IF;
  IF p_outcome='passed' AND abs(p_as_left-p_as_found)>p_tolerance_limit THEN
    RAISE EXCEPTION 'passed calibration result exceeds the recorded tolerance';
  END IF;
  IF p_outcome='out_of_tolerance' AND abs(p_as_left-p_as_found)<=p_tolerance_limit THEN
    RAISE EXCEPTION 'out-of-tolerance result is within the recorded tolerance';
  END IF;
  IF p_work_order_id IS NOT NULL THEN
    SELECT * INTO STRICT wo FROM sw_police.resource_work_order WHERE work_order_id=p_work_order_id FOR UPDATE;
    IF wo.asset_id<>p_asset_id OR wo.work_type<>'calibration'
       OR wo.work_state NOT IN ('in_progress','completed_pending_acceptance') THEN
      RAISE EXCEPTION 'linked work order must be an active calibration order for this asset';
    END IF;
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_CALIBRATED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_asset_calibration(
    calibration_id,asset_id,work_order_id,calibration_standard_ref,procedure_version,
    provider_ref,technician_ref,outcome,as_found_value,as_left_value,tolerance_limit,
    certificate_ref,calibrated_tick,next_due_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_calibration_id,p_asset_id,p_work_order_id,p_standard_ref,p_procedure_version,
    p_provider_ref,p_technician_ref,p_outcome,p_as_found,p_as_left,p_tolerance_limit,
    p_certificate_ref,p_expected_tick,p_next_due_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  IF p_outcome<>'passed' THEN
    PERFORM set_config('sw_police.bp09_writer','on',true);
    UPDATE sw_police.resource_asset SET lifecycle_state='maintenance',
      serviceability_state='unserviceable' WHERE asset_id=p_asset_id;
  END IF;
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'serviceability_changed',asset.lifecycle_state,
    CASE WHEN p_outcome='passed' THEN asset.lifecycle_state ELSE 'maintenance' END,
    asset.serviceability_state,CASE WHEN p_outcome='passed' THEN asset.serviceability_state ELSE 'unserviceable' END,
    p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN event_id;
END
$bp09_calibration$;

CREATE VIEW sw_police.resource_asset_calibration_status AS
SELECT a.asset_id,a.resource_model_id,
  (r.resource_model_id IS NOT NULL) AS calibration_required,
  c.calibration_id,c.outcome,c.calibrated_tick,c.next_due_tick,c.calibration_standard_ref,
  c.procedure_version,
  CASE WHEN r.resource_model_id IS NULL THEN true
       ELSE COALESCE(c.outcome='passed' AND c.next_due_tick>s.world_tick
         AND c.calibration_standard_ref=r.calibration_standard_ref
         AND c.procedure_version=r.procedure_version,false) END AS calibration_current
FROM sw_police.resource_asset a
LEFT JOIN sw_police.resource_calibration_requirement r ON r.resource_model_id=a.resource_model_id
LEFT JOIN LATERAL (
  SELECT c0.* FROM sw_police.resource_asset_calibration c0
  WHERE c0.asset_id=a.asset_id ORDER BY c0.calibrated_tick DESC,c0.calibration_id DESC LIMIT 1
) c ON true
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1;

CREATE FUNCTION sw_police.enforce_resource_calibration_before_acceptance()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
DECLARE v_model text;
BEGIN
  IF NEW.work_state='accepted' AND OLD.work_state='completed_pending_acceptance' THEN
    SELECT resource_model_id INTO STRICT v_model FROM sw_police.resource_asset WHERE asset_id=NEW.asset_id;
    IF EXISTS(SELECT 1 FROM sw_police.resource_calibration_requirement WHERE resource_model_id=v_model)
       AND NOT EXISTS(
         SELECT 1 FROM sw_police.resource_asset_calibration_status
         WHERE asset_id=NEW.asset_id AND calibration_current
       ) THEN
      RAISE EXCEPTION 'BP09 return-to-service blocked: required calibration is missing, failed, out of tolerance or expired';
    END IF;
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_work_order_calibration_acceptance_gate
BEFORE UPDATE OF work_state ON sw_police.resource_work_order
FOR EACH ROW EXECUTE FUNCTION sw_police.enforce_resource_calibration_before_acceptance();

REVOKE ALL ON sw_police.resource_calibration_requirement,sw_police.resource_asset_calibration,
  sw_police.resource_asset_calibration_status FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_calibration_requirement,sw_police.resource_asset_calibration,
  sw_police.resource_asset_calibration_status TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_set_calibration_requirement(uuid,uuid,text,bigint,text,text,text,bigint,numeric,text,text,text),
  sw_police.bp09_record_asset_calibration(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,numeric,numeric,numeric,text,bigint,text,text,text),
  sw_police.enforce_resource_calibration_before_acceptance()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_set_calibration_requirement(uuid,uuid,text,bigint,text,text,text,bigint,numeric,text,text,text),
  sw_police.bp09_record_asset_calibration(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,numeric,numeric,numeric,text,bigint,text,text,text)
  TO sw_game_command;
