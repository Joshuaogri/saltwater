-- BP09 lifecycle closure controls:
-- 1) cancel open/in-progress work orders without reversing consumed stock;
-- 2) require evidence-backed sanitisation and BP42 access-revocation reference
--    before disposal of data-bearing resource models.
-- Proposal only; disposable validation only until separately approved for production.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_WORK_ORDER_CANCELLED','BP09 work order cancelled without erasing prior work or stock consumption'),
 ('RESOURCE_DATA_SANITISATION_RECORDED','Evidence-backed sanitisation result recorded for a resource asset')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_data_sanitisation (
 sanitisation_id text PRIMARY KEY,
 asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
 sanitisation_method text NOT NULL CHECK(sanitisation_method IN
  ('cryptographic_erase','secure_overwrite','physical_destruction','vendor_certified','other')),
 data_scope text NOT NULL CHECK(length(btrim(data_scope)) BETWEEN 5 AND 500),
 result text NOT NULL CHECK(result IN ('passed','failed')),
 verified_tick bigint NOT NULL CHECK(verified_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
 evidence_ref text NOT NULL,
 access_revocation_ref text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_data_sanitisation_asset_history
 ON sw_police.resource_data_sanitisation(asset_id,verified_tick,sanitisation_id);

CREATE FUNCTION sw_police.reject_resource_data_sanitisation_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp09_sanitise$
BEGIN
 RAISE EXCEPTION 'resource data-sanitisation evidence is append-only';
END
$bp09_sanitise$;
CREATE TRIGGER resource_data_sanitisation_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_data_sanitisation
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_data_sanitisation_mutation();

CREATE FUNCTION sw_police.record_resource_data_sanitisation(
 p_sanitisation_id text,p_asset_id text,p_method text,p_data_scope text,
 p_result text,p_actor_ref text,p_decision_id text,p_reason text,
 p_evidence_ref text,p_access_revocation_ref text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_sanitise$
DECLARE
 v_tick bigint; v_asset sw_police.resource_asset%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attributes jsonb;
BEGIN
 IF length(btrim(coalesce(p_sanitisation_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
 OR p_method IS NULL OR p_method NOT IN
  ('cryptographic_erase','secure_overwrite','physical_destruction','vendor_certified','other')
 OR length(btrim(coalesce(p_data_scope,''))) NOT BETWEEN 5 AND 500
 OR p_result IS NULL OR p_result NOT IN ('passed','failed')
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 240
 OR length(btrim(coalesce(p_access_revocation_ref,''))) NOT BETWEEN 3 AND 240
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'data sanitisation requires asset, method, scope, result, authority and evidence references';
 END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:SANITISE:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;

 v_attributes:=jsonb_build_object('operation','bp09_data_sanitisation',
  'sanitisation_id',p_sanitisation_id,'asset_id',p_asset_id,'method',p_method,
  'data_scope',p_data_scope,'result',p_result,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason,'evidence_ref',p_evidence_ref,
  'access_revocation_ref',p_access_revocation_ref);

 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:SANITISE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_asset' OR v_prior.subject_ref<>p_asset_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'data sanitisation idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;

 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
 IF v_asset.lifecycle_state IN ('lost','disposed') THEN
  RAISE EXCEPTION 'lost or disposed asset cannot undergo recorded sanitisation';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.data.sanitise','resource_asset',p_asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit data sanitisation';
 END IF;

 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_DATA_SANITISATION_RECORDED';
 INSERT INTO sw_core.simulation_event(
  event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,
  source_ref,attributes,idempotency_key
 ) VALUES (
  v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,p_asset_id,
  p_source_ref,v_attributes,'BP09:SANITISE:'||p_idempotency_key
 ) RETURNING event_id INTO v_event_id;

 INSERT INTO sw_police.resource_data_sanitisation(
  sanitisation_id,asset_id,sanitisation_method,data_scope,result,verified_tick,
  actor_ref,decision_id,reason,evidence_ref,access_revocation_ref,source_ref,source_event_id
 ) VALUES (
  p_sanitisation_id,p_asset_id,p_method,p_data_scope,p_result,v_tick,
  p_actor_ref,p_decision_id,p_reason,p_evidence_ref,p_access_revocation_ref,p_source_ref,v_event_id
 );
 RETURN v_event_id;
END
$bp09_sanitise$;

CREATE FUNCTION sw_police.guard_data_bearing_asset_disposal()
RETURNS trigger LANGUAGE plpgsql
AS $bp09_disposal$
DECLARE v_category text;
BEGIN
 IF NEW.case_kind<>'disposal' THEN RETURN NEW; END IF;
 SELECT m.category_code INTO STRICT v_category
 FROM sw_police.resource_asset a
 JOIN sw_police.resource_model m ON m.resource_model_id=a.resource_model_id
 WHERE a.asset_id=NEW.asset_id;
 IF v_category IN ('computing','communications','software','digital_entitlement','data_service') THEN
  IF NOT EXISTS(
   SELECT 1 FROM sw_police.resource_data_sanitisation s
   WHERE s.asset_id=NEW.asset_id AND s.result='passed'
     AND s.verified_tick<=NEW.discovered_tick
     AND s.evidence_ref IS NOT NULL AND s.access_revocation_ref IS NOT NULL
  ) THEN
   RAISE EXCEPTION 'data-bearing asset disposal requires passed sanitisation and access-revocation evidence';
  END IF;
 END IF;
 RETURN NEW;
END
$bp09_disposal$;
CREATE TRIGGER resource_exception_data_disposal_gate
BEFORE INSERT ON sw_police.resource_exception_case
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_data_bearing_asset_disposal();

CREATE FUNCTION sw_police.cancel_resource_work_order(
 p_work_order_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_cancel_wo$
DECLARE
 v_tick bigint; v_wo sw_police.resource_work_order%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attributes jsonb;
BEGIN
 IF length(btrim(coalesce(p_work_order_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'work-order cancellation requires valid authority and provenance';
 END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:WORK:CANCEL:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attributes:=jsonb_build_object('operation','bp09_work_order_cancel',
  'work_order_id',p_work_order_id,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);

 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:WORK:CANCEL:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_work_order' OR v_prior.subject_ref<>p_work_order_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'work-order cancellation idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;

 SELECT * INTO STRICT v_wo FROM sw_police.resource_work_order
 WHERE work_order_id=p_work_order_id FOR UPDATE;
 IF v_wo.work_state NOT IN ('open','in_progress') THEN
  RAISE EXCEPTION 'only open or in-progress work orders may be cancelled';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.work_order.cancel','resource_work_order',p_work_order_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit work-order cancellation';
 END IF;

 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_WORK_ORDER_CANCELLED';
 INSERT INTO sw_core.simulation_event(
  event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,
  source_ref,attributes,idempotency_key
 ) VALUES (
  v_event_type,transaction_timestamp(),v_tick,'resource_work_order',NULL,p_work_order_id,
  p_source_ref,v_attributes,'BP09:WORK:CANCEL:'||p_idempotency_key
 ) RETURNING event_id INTO v_event_id;

 UPDATE sw_police.resource_work_order SET work_state='cancelled'
 WHERE work_order_id=p_work_order_id;
 INSERT INTO sw_police.resource_work_order_event(
  work_order_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,
  reason,source_ref,source_event_id
 ) VALUES (
  p_work_order_id,v_wo.asset_id,'cancelled',v_tick,p_actor_ref,p_decision_id,
  p_reason,p_source_ref,v_event_id
 );
 -- The asset deliberately remains in maintenance/restricted state. Cancellation
 -- never restores serviceability or reverses any already-recorded stock consumption.
 RETURN v_event_id;
END
$bp09_cancel_wo$;

REVOKE ALL ON sw_police.resource_data_sanitisation FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_data_sanitisation TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_resource_data_sanitisation(text,text,text,text,text,text,text,text,text,text,text,text),
 sw_police.cancel_resource_work_order(text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_resource_data_sanitisation(text,text,text,text,text,text,text,text,text,text,text,text),
 sw_police.cancel_resource_work_order(text,text,text,text,text,text)
 TO sw_game_command;

COMMENT ON FUNCTION sw_police.cancel_resource_work_order(text,text,text,text,text,text) IS
 'Cancels an open/in-progress work order, preserves all historical and consumed-stock events, and does not restore asset serviceability.';
COMMENT ON FUNCTION sw_police.record_resource_data_sanitisation(text,text,text,text,text,text,text,text,text,text,text,text) IS
 'Records evidence-backed sanitisation and BP42 access-revocation references; data-bearing asset disposal is blocked without a passed record.';

COMMIT;
