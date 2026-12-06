-- BP09 calibration control, expiry and out-of-tolerance safeguards.
-- Proposal only; not applied to Neon or executed against disposable PostgreSQL.
BEGIN;

CREATE TABLE sw_police.resource_calibration_requirement (
  resource_model_id text PRIMARY KEY REFERENCES sw_police.resource_model(resource_model_id),
  calibration_standard_ref text NOT NULL,
  procedure_version text NOT NULL,
  interval_ticks bigint NOT NULL CHECK(interval_ticks>0),
  maximum_drift numeric(18,6),
  unit_of_measure text NOT NULL,
  source_ref text NOT NULL,
  CHECK(maximum_drift IS NULL OR maximum_drift>=0)
);

CREATE TABLE sw_police.resource_asset_calibration (
  calibration_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  work_order_id text REFERENCES sw_police.resource_work_order(work_order_id),
  calibration_standard_ref text NOT NULL,
  procedure_version text NOT NULL,
  provider_ref text NOT NULL,
  technician_ref text NOT NULL,
  outcome text NOT NULL CHECK(outcome IN ('passed','out_of_tolerance','failed')),
  as_found_value numeric(18,6),
  as_left_value numeric(18,6),
  tolerance_limit numeric(18,6),
  certificate_ref text NOT NULL,
  calibrated_tick bigint NOT NULL CHECK(calibrated_tick>=0),
  next_due_tick bigint NOT NULL CHECK(next_due_tick>calibrated_tick),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_calibration_latest_idx
 ON sw_police.resource_asset_calibration(asset_id,calibrated_tick DESC);

CREATE FUNCTION sw_police.guard_resource_calibration_immutable()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
 RAISE EXCEPTION 'calibration records and requirements are immutable; record a new version or calibration';
END
$bp09$;
CREATE TRIGGER resource_asset_calibration_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_calibration
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_calibration_immutable();
CREATE TRIGGER resource_calibration_requirement_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_calibration_requirement
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_calibration_immutable();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_CALIBRATED','Police resource calibration result recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_resource_asset_calibration(
 p_calibration_id text,p_asset_id text,p_work_order_id text,
 p_calibration_standard_ref text,p_procedure_version text,
 p_provider_ref text,p_technician_ref text,p_outcome text,
 p_as_found_value numeric,p_as_left_value numeric,p_tolerance_limit numeric,
 p_certificate_ref text,p_next_due_tick bigint,p_actor_ref text,
 p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_calibration$
DECLARE
 v_tick bigint; v_asset sw_police.resource_asset%ROWTYPE;
 v_req sw_police.resource_calibration_requirement%ROWTYPE;
 v_wo sw_police.resource_work_order%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attributes jsonb; v_serviceability text; v_lifecycle text;
BEGIN
 IF length(btrim(coalesce(p_calibration_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
 OR p_outcome IS NULL OR p_outcome NOT IN ('passed','out_of_tolerance','failed')
 OR length(btrim(coalesce(p_calibration_standard_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_procedure_version,''))) NOT BETWEEN 1 AND 120
 OR length(btrim(coalesce(p_provider_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_technician_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_certificate_ref,''))) NOT BETWEEN 1 AND 240
 OR p_next_due_tick IS NULL OR p_next_due_tick<0
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'BP09 calibration requires a valid result, standard, provider, technician, certificate, authority and provenance';
 END IF;
 IF p_as_found_value IS NULL OR p_as_left_value IS NULL OR p_tolerance_limit IS NULL
 OR p_tolerance_limit<0 THEN
  RAISE EXCEPTION 'calibration requires recorded as-found, as-left and non-negative tolerance values';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:CALIBRATION:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 IF p_next_due_tick<=v_tick THEN RAISE EXCEPTION 'next calibration due tick must be in the future'; END IF;
 v_attributes:=jsonb_build_object('operation','bp09_asset_calibration',
  'calibration_id',p_calibration_id,'asset_id',p_asset_id,'work_order_id',p_work_order_id,
  'standard_ref',p_calibration_standard_ref,'procedure_version',p_procedure_version,
  'provider_ref',p_provider_ref,'technician_ref',p_technician_ref,'outcome',p_outcome,
  'as_found',p_as_found_value,'as_left',p_as_left_value,'tolerance',p_tolerance_limit,
  'certificate_ref',p_certificate_ref,'next_due_tick',p_next_due_tick,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:CALIBRATION:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_asset' OR v_prior.subject_ref <> p_asset_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'BP09 calibration idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=p_asset_id FOR UPDATE;
 SELECT * INTO STRICT v_req FROM sw_police.resource_calibration_requirement
 WHERE resource_model_id=v_asset.resource_model_id;
 IF v_req.calibration_standard_ref<>p_calibration_standard_ref
 OR v_req.procedure_version<>p_procedure_version THEN
  RAISE EXCEPTION 'calibration standard or procedure does not match the model requirement';
 END IF;
 IF p_next_due_tick>v_tick+v_req.interval_ticks THEN
  RAISE EXCEPTION 'calibration due date exceeds the configured model interval';
 END IF;
 IF v_req.maximum_drift IS NOT NULL AND p_tolerance_limit>v_req.maximum_drift THEN
  RAISE EXCEPTION 'recorded tolerance exceeds the model maximum drift allowance';
 END IF;
 IF p_outcome='passed' AND abs(p_as_left_value-p_as_found_value)>p_tolerance_limit THEN
  RAISE EXCEPTION 'passed calibration result exceeds the recorded tolerance';
 END IF;
 IF p_outcome='out_of_tolerance' AND abs(p_as_left_value-p_as_found_value)<=p_tolerance_limit THEN
  RAISE EXCEPTION 'out-of-tolerance result is within the recorded tolerance';
 END IF;
 IF p_work_order_id IS NOT NULL THEN
  SELECT * INTO STRICT v_wo FROM sw_police.resource_work_order
  WHERE work_order_id=p_work_order_id FOR UPDATE;
  IF v_wo.asset_id<>p_asset_id OR v_wo.work_type<>'calibration'
  OR v_wo.work_state NOT IN ('in_progress','completed_pending_acceptance') THEN
   RAISE EXCEPTION 'linked work order must be an active calibration order for this asset';
  END IF;
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.calibrate','resource_asset',p_asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit this calibration';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_ASSET_CALIBRATED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,p_asset_id,
  p_source_ref,v_attributes,'BP09:CALIBRATION:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 INSERT INTO sw_police.resource_asset_calibration(
  calibration_id,asset_id,work_order_id,calibration_standard_ref,procedure_version,
  provider_ref,technician_ref,outcome,as_found_value,as_left_value,tolerance_limit,
  certificate_ref,calibrated_tick,next_due_tick,actor_ref,decision_id,reason,
  source_ref,source_event_id
 ) VALUES(
  p_calibration_id,p_asset_id,p_work_order_id,p_calibration_standard_ref,p_procedure_version,
  p_provider_ref,p_technician_ref,p_outcome,p_as_found_value,p_as_left_value,p_tolerance_limit,
  p_certificate_ref,v_tick,p_next_due_tick,p_actor_ref,p_decision_id,p_reason,
  p_source_ref,v_event_id
 );
 IF p_outcome<>'passed' THEN
  v_serviceability:='unserviceable';
  v_lifecycle:='maintenance';
  UPDATE sw_police.resource_asset SET serviceability_state=v_serviceability,
   lifecycle_state=v_lifecycle WHERE asset_id=p_asset_id;
 ELSE
  v_serviceability:=v_asset.serviceability_state;
  v_lifecycle:=v_asset.lifecycle_state;
 END IF;
 INSERT INTO sw_police.resource_asset_event(asset_id,event_kind,
  prior_lifecycle_state,resulting_lifecycle_state,prior_serviceability_state,
  resulting_serviceability_state,effective_tick,source_event_id,actor_ref,reason,source_ref)
 VALUES(p_asset_id,'serviceability_changed',v_asset.lifecycle_state,v_lifecycle,
  v_asset.serviceability_state,v_serviceability,v_tick,v_event_id,p_actor_ref,
  CASE WHEN p_outcome='passed'
   THEN 'Calibration passed; serviceability unchanged pending any separate release decision.'
   ELSE 'Calibration failed or out of tolerance; asset blocked pending corrective work and acceptance.'
  END,p_source_ref);
 RETURN v_event_id;
END
$bp09_calibration$;

CREATE VIEW sw_police.resource_asset_calibration_status AS
SELECT a.asset_id,a.resource_model_id,
 r.calibration_standard_ref,r.procedure_version,r.interval_ticks,
 c.calibration_id,c.outcome,c.calibrated_tick,c.next_due_tick,c.certificate_ref,
 CASE
  WHEN r.resource_model_id IS NULL THEN 'not_required'
  WHEN c.calibration_id IS NULL THEN 'never_calibrated'
  WHEN c.outcome<>'passed' THEN 'failed_or_out_of_tolerance'
  WHEN c.next_due_tick<=coalesce(s.world_tick,0) THEN 'expired'
  ELSE 'valid'
 END AS calibration_status
FROM sw_police.resource_asset a
LEFT JOIN sw_police.resource_calibration_requirement r USING(resource_model_id)
LEFT JOIN LATERAL (
 SELECT x.* FROM sw_police.resource_asset_calibration x
 WHERE x.asset_id=a.asset_id
 ORDER BY x.calibrated_tick DESC,x.calibration_id DESC LIMIT 1
) c ON true
LEFT JOIN sw_runtime.state s ON s.singleton=1;

CREATE FUNCTION sw_police.guard_calibration_before_work_order_acceptance()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
DECLARE v_asset sw_police.resource_asset%ROWTYPE; v_status text; v_tick bigint;
BEGIN
 IF OLD.work_state<>'completed_pending_acceptance' OR NEW.work_state<>'accepted' THEN
  RETURN NEW;
 END IF;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=NEW.asset_id;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF EXISTS(SELECT 1 FROM sw_police.resource_calibration_requirement r
   WHERE r.resource_model_id=v_asset.resource_model_id) THEN
  SELECT calibration_status INTO v_status
  FROM sw_police.resource_asset_calibration_status
  WHERE asset_id=v_asset.asset_id;
  IF v_status<>'valid' THEN
   RAISE EXCEPTION 'return-to-service blocked: required calibration is missing, failed or expired';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.resource_asset_calibration c
    WHERE c.asset_id=v_asset.asset_id AND c.outcome='passed'
      AND c.calibrated_tick>=NEW.completed_tick AND c.next_due_tick>v_tick) THEN
   RAISE EXCEPTION 'return-to-service requires a passing in-date calibration after work completion';
  END IF;
 END IF;
 RETURN NEW;
END
$bp09$;
CREATE TRIGGER resource_work_order_calibration_gate
BEFORE UPDATE OF work_state ON sw_police.resource_work_order
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_calibration_before_work_order_acceptance();

REVOKE ALL ON sw_police.resource_calibration_requirement,
 sw_police.resource_asset_calibration,sw_police.resource_asset_calibration_status
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_calibration_requirement,
 sw_police.resource_asset_calibration,sw_police.resource_asset_calibration_status
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_resource_asset_calibration(
 text,text,text,text,text,text,text,text,numeric,numeric,numeric,text,bigint,
 text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_resource_asset_calibration(
 text,text,text,text,text,text,text,text,numeric,numeric,numeric,text,bigint,
 text,text,text,text,text
) TO sw_game_command;

COMMENT ON VIEW sw_police.resource_asset_calibration_status IS
 'Derived current calibration status; expiry follows BP37 world tick and therefore freezes while simulation time is paused.';
COMMENT ON FUNCTION sw_police.record_resource_asset_calibration(
 text,text,text,text,text,text,text,text,numeric,numeric,numeric,text,bigint,
 text,text,text,text,text
) IS
 'Append-only calibration result with standard, provider, technician, as-found/as-left values and certificate. Failed or out-of-tolerance results block the asset; passing results do not themselves restore serviceability.';

COMMIT;
