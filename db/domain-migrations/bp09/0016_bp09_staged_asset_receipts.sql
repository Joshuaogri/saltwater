-- BP09 staged serialized-asset receipts with evidence-backed inspection and acceptance.
-- Procurement orders and payment remain BP34-owned; a staged receipt is not an asset until accepted.
DO $preflight$
BEGIN
 IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
  OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
  OR to_regprocedure('sw_police.bp09_register_asset(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text)') IS NULL THEN
  RAISE EXCEPTION 'BP09 staged asset receipt requires the authorized asset-register foundation';
 END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_asset_receipt (
 receipt_id text PRIMARY KEY,
 asset_id text NOT NULL UNIQUE,
 resource_model_id text NOT NULL REFERENCES sw_police.resource_model(resource_model_id) ON DELETE RESTRICT,
 asset_tag text NOT NULL UNIQUE,
 owner_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id) ON DELETE RESTRICT,
 initial_location_ref text NOT NULL,
 condition_code text NOT NULL CHECK(condition_code IN ('new','good','fair','poor','unknown')),
 supplier_ref text NOT NULL,
 procurement_ref text NOT NULL,
 received_tick bigint NOT NULL CHECK(received_tick>=0),
 receipt_state text NOT NULL CHECK(receipt_state IN ('pending_inspection','accepted','rejected')),
 received_by_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 completed_tick bigint,
 completed_by_ref text,
 completion_decision_id text,
 completion_reason text,
 completion_source_ref text,
 completion_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 CHECK((receipt_state='pending_inspection' AND completed_tick IS NULL AND completion_event_id IS NULL)
   OR (receipt_state IN ('accepted','rejected') AND completed_tick IS NOT NULL
     AND completed_by_ref IS NOT NULL AND completion_decision_id IS NOT NULL
     AND completion_reason IS NOT NULL AND completion_source_ref IS NOT NULL
     AND completion_event_id IS NOT NULL AND completed_tick>=received_tick))
);
CREATE INDEX resource_asset_receipt_queue_idx ON sw_police.resource_asset_receipt(received_tick,receipt_id)
 WHERE receipt_state='pending_inspection';

CREATE TABLE sw_police.resource_asset_receipt_inspection (
 receipt_inspection_id text PRIMARY KEY,
 receipt_id text NOT NULL REFERENCES sw_police.resource_asset_receipt(receipt_id) ON DELETE RESTRICT,
 outcome text NOT NULL CHECK(outcome IN ('passed','failed','discrepant')),
 evidence_ref text NOT NULL,
 inspector_ref text NOT NULL,
 inspection_tick bigint NOT NULL CHECK(inspection_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_receipt_inspection_latest_idx
 ON sw_police.resource_asset_receipt_inspection(receipt_id,inspection_tick DESC,receipt_inspection_id);

CREATE TABLE sw_police.resource_asset_receipt_event (
 receipt_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 receipt_id text NOT NULL REFERENCES sw_police.resource_asset_receipt(receipt_id) ON DELETE RESTRICT,
 event_kind text NOT NULL CHECK(event_kind IN ('staged','inspected','accepted','rejected')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_police.guard_resource_asset_receipt_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'BP09 receipt state changes require an owner-controlled writer';
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 receipt records cannot be deleted'; END IF;
 IF (OLD.receipt_id,OLD.asset_id,OLD.resource_model_id,OLD.asset_tag,OLD.owner_component_id,
     OLD.initial_location_ref,OLD.condition_code,OLD.supplier_ref,OLD.procurement_ref,
     OLD.received_tick,OLD.received_by_ref,OLD.decision_id,OLD.reason,OLD.source_ref,OLD.source_event_id)
    IS DISTINCT FROM
    (NEW.receipt_id,NEW.asset_id,NEW.resource_model_id,NEW.asset_tag,NEW.owner_component_id,
     NEW.initial_location_ref,NEW.condition_code,NEW.supplier_ref,NEW.procurement_ref,
     NEW.received_tick,NEW.received_by_ref,NEW.decision_id,NEW.reason,NEW.source_ref,NEW.source_event_id)
    OR OLD.receipt_state<>'pending_inspection' OR NEW.receipt_state NOT IN ('accepted','rejected') THEN
  RAISE EXCEPTION 'BP09 receipt origin is immutable and may be accepted or rejected only once';
 END IF;
 RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_asset_receipt_guard BEFORE UPDATE OR DELETE ON sw_police.resource_asset_receipt
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_asset_receipt_change();
CREATE TRIGGER resource_asset_receipt_no_truncate BEFORE TRUNCATE ON sw_police.resource_asset_receipt
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_receipt_inspection_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_asset_receipt_inspection
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_receipt_inspection_no_truncate BEFORE TRUNCATE ON sw_police.resource_asset_receipt_inspection
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_receipt_event_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_asset_receipt_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_receipt_event_no_truncate BEFORE TRUNCATE ON sw_police.resource_asset_receipt_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_RECEIPT_STAGED','Serialized police resource physically received pending inspection'),
 ('RESOURCE_ASSET_RECEIPT_INSPECTED','Evidence-backed inspection of staged serialized resource receipt recorded'),
 ('RESOURCE_ASSET_RECEIPT_ACCEPTED','Serialized police resource receipt accepted into the asset register'),
 ('RESOURCE_ASSET_RECEIPT_REJECTED','Serialized police resource receipt rejected or held')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_stage_asset_receipt(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_receipt_id text,p_asset_id text,p_resource_model_id text,p_asset_tag text,
 p_owner_component_id text,p_initial_location_ref text,p_condition_code text,
 p_supplier_ref text,p_procurement_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $stage_asset_receipt$
DECLARE actor text; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_asset_receipt',p_receipt_id,p_expected_tick);
 IF p_receipt_id IS NULL OR length(btrim(p_receipt_id)) NOT BETWEEN 1 AND 80
  OR p_asset_id IS NULL OR length(btrim(p_asset_id)) NOT BETWEEN 1 AND 120
  OR p_resource_model_id IS NULL OR p_asset_tag IS NULL OR length(btrim(p_asset_tag)) NOT BETWEEN 1 AND 120
  OR p_owner_component_id IS NULL OR p_initial_location_ref IS NULL OR p_supplier_ref IS NULL
  OR p_procurement_ref IS NULL OR p_condition_code NOT IN ('new','good','fair','poor','unknown')
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 staged receipt requires asset identity, supplier, procurement reference and reason';
 END IF;
 attrs:=jsonb_build_object('operation','asset_receipt_stage','receipt_id',p_receipt_id,
  'asset_id',p_asset_id,'resource_model_id',p_resource_model_id,'asset_tag',p_asset_tag,
  'owner_component_id',p_owner_component_id,'initial_location_ref',p_initial_location_ref,
  'condition_code',p_condition_code,'supplier_ref',p_supplier_ref,'procurement_ref',p_procurement_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'receipt_id'=p_receipt_id AND e.attributes->>'asset_id'=p_asset_id
   AND e.attributes->>'resource_model_id'=p_resource_model_id AND e.attributes->>'asset_tag'=p_asset_tag
   AND e.attributes->>'owner_component_id'=p_owner_component_id
   AND e.attributes->>'initial_location_ref'=p_initial_location_ref
   AND e.attributes->>'condition_code'=p_condition_code
   AND e.attributes->>'supplier_ref'=p_supplier_ref AND e.attributes->>'procurement_ref'=p_procurement_ref
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 staged receipt idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset WHERE asset_id=p_asset_id OR asset_tag=p_asset_tag)
  OR EXISTS(SELECT 1 FROM sw_police.resource_asset_receipt WHERE asset_id=p_asset_id OR asset_tag=p_asset_tag) THEN
  RAISE EXCEPTION 'BP09 receipt asset identity or tag already exists';
 END IF;
 PERFORM 1 FROM sw_police.resource_model WHERE resource_model_id=p_resource_model_id AND active=true;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP09 receipt requires an active resource model'; END IF;
 event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_RECEIPT_STAGED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 INSERT INTO sw_police.resource_asset_receipt(
  receipt_id,asset_id,resource_model_id,asset_tag,owner_component_id,initial_location_ref,
  condition_code,supplier_ref,procurement_ref,received_tick,receipt_state,received_by_ref,
  decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,p_asset_id,p_resource_model_id,p_asset_tag,p_owner_component_id,p_initial_location_ref,
  p_condition_code,p_supplier_ref,p_procurement_ref,p_expected_tick,'pending_inspection',actor,
  p_decision_id,p_reason,p_source_ref,event_id);
 INSERT INTO sw_police.resource_asset_receipt_event(
  receipt_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,'staged',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$stage_asset_receipt$;

CREATE FUNCTION sw_police.bp09_record_asset_receipt_inspection(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_receipt_inspection_id text,p_receipt_id text,p_outcome text,p_evidence_ref text,
 p_inspector_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $record_asset_receipt_inspection$
DECLARE actor text; receipt sw_police.resource_asset_receipt%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_asset_receipt',p_receipt_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'receipt_inspection_id'=p_receipt_inspection_id
   AND e.attributes->>'receipt_id'=p_receipt_id AND e.attributes->>'outcome'=p_outcome
   AND e.attributes->>'evidence_ref'=p_evidence_ref AND e.attributes->>'inspector_ref'=p_inspector_ref
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 receipt inspection idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT receipt FROM sw_police.resource_asset_receipt WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF receipt.receipt_state<>'pending_inspection' OR p_outcome NOT IN ('passed','failed','discrepant')
  OR p_evidence_ref IS NULL OR p_inspector_ref IS NULL
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 receipt inspection requires a pending receipt, evidence, inspector and outcome';
 END IF;
 attrs:=jsonb_build_object('operation','asset_receipt_inspection','receipt_inspection_id',p_receipt_inspection_id,
  'receipt_id',p_receipt_id,'outcome',p_outcome,'evidence_ref',p_evidence_ref,
  'inspector_ref',p_inspector_ref,'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_RECEIPT_INSPECTED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 INSERT INTO sw_police.resource_asset_receipt_inspection(
  receipt_inspection_id,receipt_id,outcome,evidence_ref,inspector_ref,inspection_tick,
  actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_inspection_id,p_receipt_id,p_outcome,p_evidence_ref,p_inspector_ref,
  p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 INSERT INTO sw_police.resource_asset_receipt_event(
  receipt_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,'inspected',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$record_asset_receipt_inspection$;

CREATE FUNCTION sw_police.bp09_accept_asset_receipt(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_receipt_id text,p_receipt_inspection_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $accept_asset_receipt$
DECLARE actor text; receipt sw_police.resource_asset_receipt%ROWTYPE;
 inspection sw_police.resource_asset_receipt_inspection%ROWTYPE; event_id bigint; asset_event_id bigint;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_asset_receipt',p_receipt_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'receipt_id'=p_receipt_id AND e.attributes->>'inspection_id'=p_receipt_inspection_id
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 asset receipt acceptance idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT receipt FROM sw_police.resource_asset_receipt WHERE receipt_id=p_receipt_id FOR UPDATE;
 SELECT * INTO STRICT inspection FROM sw_police.resource_asset_receipt_inspection
  WHERE receipt_inspection_id=p_receipt_inspection_id AND receipt_id=p_receipt_id;
 IF receipt.receipt_state<>'pending_inspection' OR inspection.outcome<>'passed'
  OR inspection.inspection_tick>p_expected_tick
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 asset receipt acceptance requires a passed, evidence-backed inspection';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset WHERE asset_id=receipt.asset_id OR asset_tag=receipt.asset_tag) THEN
  RAISE EXCEPTION 'BP09 accepted receipt asset identity already exists';
 END IF;
 asset_event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_REGISTERED',p_expected_tick,actor,
  'BP09:ASSET-RECEIPT:'||receipt.receipt_id,'BP09:ASSET-RECEIPT:'||receipt.receipt_id,
  jsonb_build_object('operation','asset_register_from_receipt','asset_id',receipt.asset_id,
   'resource_model_id',receipt.resource_model_id,'asset_tag',receipt.asset_tag,
   'owner_component_id',receipt.owner_component_id,'location_ref',receipt.initial_location_ref,
   'condition_code',receipt.condition_code,'receipt_id',receipt.receipt_id,'decision_id',p_decision_id));
 INSERT INTO sw_police.resource_asset(
  asset_id,resource_model_id,asset_tag,lifecycle_state,serviceability_state,condition_code,
  owner_component_id,location_ref,acquired_tick,source_ref
 ) VALUES(receipt.asset_id,receipt.resource_model_id,receipt.asset_tag,'registered','unknown',
  receipt.condition_code,receipt.owner_component_id,receipt.initial_location_ref,p_expected_tick,
  'BP09:ASSET-RECEIPT:'||receipt.receipt_id);
 INSERT INTO sw_police.resource_asset_event(
  asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
  prior_serviceability_state,resulting_serviceability_state,effective_tick,
  source_event_id,actor_ref,reason,source_ref
 ) VALUES(receipt.asset_id,'registered',NULL,'registered',NULL,'unknown',p_expected_tick,
  asset_event_id,actor,'Asset accepted from staged receipt','BP09:ASSET-RECEIPT:'||receipt.receipt_id);
 event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_RECEIPT_ACCEPTED',p_expected_tick,actor,p_source_ref,p_idempotency_key,
  jsonb_build_object('operation','asset_receipt_accept','receipt_id',p_receipt_id,
   'inspection_id',p_receipt_inspection_id,'asset_id',receipt.asset_id,'decision_id',p_decision_id,'reason',p_reason));
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_asset_receipt SET receipt_state='accepted',completed_tick=p_expected_tick,
  completed_by_ref=actor,completion_decision_id=p_decision_id,completion_reason=p_reason,
  completion_source_ref=p_source_ref,completion_event_id=event_id WHERE receipt_id=p_receipt_id;
 INSERT INTO sw_police.resource_asset_receipt_event(
  receipt_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,'accepted',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$accept_asset_receipt$;

CREATE FUNCTION sw_police.bp09_reject_asset_receipt(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_receipt_id text,p_receipt_inspection_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $reject_asset_receipt$
DECLARE actor text; receipt sw_police.resource_asset_receipt%ROWTYPE;
 inspection sw_police.resource_asset_receipt_inspection%ROWTYPE; event_id bigint;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_asset_receipt',p_receipt_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'receipt_id'=p_receipt_id AND e.attributes->>'inspection_id'=p_receipt_inspection_id
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 receipt rejection idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT receipt FROM sw_police.resource_asset_receipt WHERE receipt_id=p_receipt_id FOR UPDATE;
 SELECT * INTO STRICT inspection FROM sw_police.resource_asset_receipt_inspection
  WHERE receipt_inspection_id=p_receipt_inspection_id AND receipt_id=p_receipt_id;
 IF receipt.receipt_state<>'pending_inspection' OR inspection.outcome NOT IN ('failed','discrepant')
  OR inspection.inspection_tick>p_expected_tick
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 receipt rejection requires a failed or discrepant inspection';
 END IF;
 event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_RECEIPT_REJECTED',p_expected_tick,actor,p_source_ref,p_idempotency_key,
  jsonb_build_object('operation','asset_receipt_reject','receipt_id',p_receipt_id,
   'inspection_id',p_receipt_inspection_id,'asset_id',receipt.asset_id,'decision_id',p_decision_id,'reason',p_reason));
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_asset_receipt SET receipt_state='rejected',completed_tick=p_expected_tick,
  completed_by_ref=actor,completion_decision_id=p_decision_id,completion_reason=p_reason,
  completion_source_ref=p_source_ref,completion_event_id=event_id WHERE receipt_id=p_receipt_id;
 INSERT INTO sw_police.resource_asset_receipt_event(
  receipt_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,'rejected',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$reject_asset_receipt$;

CREATE VIEW sw_police.resource_asset_receipt_queue AS
SELECT r.receipt_id,r.asset_id,r.resource_model_id,r.asset_tag,r.supplier_ref,r.procurement_ref,
 r.received_tick,r.receipt_state,i.receipt_inspection_id,i.outcome AS latest_inspection_outcome,
 i.evidence_ref,i.inspection_tick
FROM sw_police.resource_asset_receipt r
LEFT JOIN LATERAL (
 SELECT i0.* FROM sw_police.resource_asset_receipt_inspection i0
 WHERE i0.receipt_id=r.receipt_id ORDER BY i0.inspection_tick DESC,i0.receipt_inspection_id DESC LIMIT 1
) i ON true;

ALTER TABLE sw_police.resource_asset_receipt OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_asset_receipt_inspection OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_asset_receipt_event OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_asset_receipt_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_stage_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_record_asset_receipt_inspection(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_accept_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_reject_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.resource_asset_receipt,sw_police.resource_asset_receipt_inspection,
 sw_police.resource_asset_receipt_event,sw_police.resource_asset_receipt_queue
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_asset_receipt,sw_police.resource_asset_receipt_inspection,
 sw_police.resource_asset_receipt_event,sw_police.resource_asset_receipt_queue
 TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_asset_receipt_change(),
 sw_police.bp09_stage_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,text,text),
 sw_police.bp09_record_asset_receipt_inspection(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text),
 sw_police.bp09_accept_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text),
 sw_police.bp09_reject_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_stage_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,text,text),
 sw_police.bp09_record_asset_receipt_inspection(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text),
 sw_police.bp09_accept_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text),
 sw_police.bp09_reject_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text)
 TO sw_game_command;
