-- BP09 staged receipt and acceptance for serialized physical assets.
-- Procurement authority/order/payment remain BP34-owned. Proposal only; not applied or tested.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_RECEIPT_RECORDED','Serialized resource physically received pending inspection and acceptance'),
 ('RESOURCE_ASSET_RECEIPT_ACCEPTED','Serialized resource receipt accepted into the asset register'),
 ('RESOURCE_ASSET_RECEIPT_REJECTED','Serialized resource receipt rejected or held as discrepant'),
 ('RESOURCE_ASSET_RECEIPT_DISCREPANCY_RESOLVED','Serialized resource receipt discrepancy resolved with authority and evidence')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_asset_receipt (
 receipt_id text PRIMARY KEY,
 procurement_ref text NOT NULL,
 supplier_or_transferor_ref text NOT NULL,
 receipt_kind text NOT NULL CHECK(receipt_kind IN ('purchase','donation','transfer','recovered_property')),
 resource_model_id text NOT NULL REFERENCES sw_police.resource_model(resource_model_id),
 manufacturer_serial_ref text,
 proposed_asset_tag text NOT NULL,
 received_tick bigint NOT NULL CHECK(received_tick>=0),
 received_by_ref text NOT NULL,
 receiving_location_ref text NOT NULL,
 owner_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
 expected_description text NOT NULL,
 received_description text NOT NULL,
 condition_code text NOT NULL CHECK(condition_code IN ('new','good','fair','poor','unknown')),
 inspection_outcome text NOT NULL CHECK(inspection_outcome IN ('pending','passed','failed','not_required')),
 discrepancy_state text NOT NULL CHECK(discrepancy_state IN ('none','open','resolved')),
 discrepancy_detail text,
 warranty_ref text,
 service_contract_ref text,
 UNIQUE(manufacturer_serial_ref),
 source_ref text NOT NULL UNIQUE,
 receipt_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 receipt_state text NOT NULL CHECK(receipt_state IN ('pending_acceptance','accepted','rejected')),
 accepted_tick bigint,
 accepted_by_ref text,
 acceptance_decision_id text,
 acceptance_reason text,
 accepted_asset_id text UNIQUE,
 CHECK((discrepancy_state='none' AND discrepancy_detail IS NULL)
   OR (discrepancy_state IN ('open','resolved') AND discrepancy_detail IS NOT NULL)),
 CHECK((receipt_state='accepted' AND accepted_tick IS NOT NULL AND accepted_by_ref IS NOT NULL
   AND acceptance_decision_id IS NOT NULL AND acceptance_reason IS NOT NULL AND accepted_asset_id IS NOT NULL)
   OR (receipt_state<>'accepted' AND accepted_tick IS NULL AND accepted_by_ref IS NULL
   AND acceptance_decision_id IS NULL AND acceptance_reason IS NULL AND accepted_asset_id IS NULL))
);
CREATE INDEX resource_asset_receipt_procurement_idx
 ON sw_police.resource_asset_receipt(procurement_ref,received_tick);
CREATE INDEX resource_asset_receipt_state_idx
 ON sw_police.resource_asset_receipt(receipt_state,discrepancy_state);

CREATE FUNCTION sw_police.guard_resource_asset_receipt()
RETURNS trigger LANGUAGE plpgsql AS $receipt_guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'receipt records cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['receipt_state','discrepancy_state','accepted_tick','accepted_by_ref',
   'acceptance_decision_id','acceptance_reason','accepted_asset_id'])
  IS DISTINCT FROM
  (to_jsonb(OLD)-ARRAY['receipt_state','accepted_tick','accepted_by_ref',
   'acceptance_decision_id','acceptance_reason','accepted_asset_id']) THEN
  RAISE EXCEPTION 'receipt facts are immutable; record a linked discrepancy or correction';
 END IF;
 IF OLD.receipt_state<>'pending_acceptance'
  OR NEW.receipt_state NOT IN ('accepted','rejected') THEN
  RAISE EXCEPTION 'invalid receipt state transition';
 END IF;
 IF NEW.discrepancy_state IS DISTINCT FROM OLD.discrepancy_state
  AND NOT (OLD.discrepancy_state='open' AND NEW.discrepancy_state='resolved') THEN
  RAISE EXCEPTION 'only an open discrepancy may be resolved';
 END IF;
 RETURN NEW;
END
$receipt_guard$;
CREATE TRIGGER resource_asset_receipt_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_receipt
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_asset_receipt();

CREATE FUNCTION sw_police.record_resource_asset_receipt(
 p_receipt_id text,p_procurement_ref text,p_supplier_or_transferor_ref text,
 p_receipt_kind text,p_resource_model_id text,p_manufacturer_serial_ref text,
 p_proposed_asset_tag text,p_received_by_ref text,p_receiving_location_ref text,
 p_owner_component_id text,p_expected_description text,p_received_description text,
 p_condition_code text,p_inspection_outcome text,p_discrepancy_detail text,
 p_warranty_ref text,p_service_contract_ref text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $record_receipt$
DECLARE
 v_tick bigint; v_model sw_police.resource_model%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb; v_discrepancy text;
BEGIN
 IF length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_procurement_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_supplier_or_transferor_ref,''))) NOT BETWEEN 1 AND 200
 OR p_receipt_kind NOT IN ('purchase','donation','transfer','recovered_property')
 OR length(btrim(coalesce(p_proposed_asset_tag,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_received_by_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_receiving_location_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_owner_component_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_expected_description,''))) NOT BETWEEN 3 AND 1000
 OR length(btrim(coalesce(p_received_description,''))) NOT BETWEEN 3 AND 1000
 OR p_condition_code NOT IN ('new','good','fair','poor','unknown')
 OR p_inspection_outcome NOT IN ('pending','passed','failed','not_required')
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'receipt requires valid procurement/provenance, model, identity, location, condition and inspection details';
 END IF;
 v_discrepancy:=nullif(btrim(p_discrepancy_detail),'');
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:RECEIPT:'||p_idempotency_key,9017));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_model FROM sw_police.resource_model
 WHERE resource_model_id=p_resource_model_id AND serialized=true;
 v_attrs:=jsonb_build_object('operation','bp09_asset_receipt','receipt_id',p_receipt_id,
  'procurement_ref',p_procurement_ref,'supplier_or_transferor_ref',p_supplier_or_transferor_ref,
  'receipt_kind',p_receipt_kind,'resource_model_id',p_resource_model_id,
  'manufacturer_serial_ref',p_manufacturer_serial_ref,'proposed_asset_tag',p_proposed_asset_tag,
  'received_by_ref',p_received_by_ref,'receiving_location_ref',p_receiving_location_ref,
  'owner_component_id',p_owner_component_id,'expected_description',p_expected_description,
  'received_description',p_received_description,'condition_code',p_condition_code,
  'inspection_outcome',p_inspection_outcome,'discrepancy_detail',v_discrepancy,
  'warranty_ref',p_warranty_ref,'service_contract_ref',p_service_contract_ref);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:RECEIPT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'receipt idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_ASSET_RECEIPT_RECORDED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset_receipt',
  p_receipt_id,p_source_ref,v_attrs,'BP09:RECEIPT:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 INSERT INTO sw_police.resource_asset_receipt(
  receipt_id,procurement_ref,supplier_or_transferor_ref,receipt_kind,resource_model_id,
  manufacturer_serial_ref,proposed_asset_tag,received_tick,received_by_ref,
  receiving_location_ref,owner_component_id,expected_description,received_description,
  condition_code,inspection_outcome,discrepancy_state,discrepancy_detail,warranty_ref,
  service_contract_ref,source_ref,receipt_event_id,receipt_state
 ) VALUES(p_receipt_id,p_procurement_ref,p_supplier_or_transferor_ref,p_receipt_kind,
  p_resource_model_id,p_manufacturer_serial_ref,p_proposed_asset_tag,v_tick,p_received_by_ref,
  p_receiving_location_ref,p_owner_component_id,p_expected_description,p_received_description,
  p_condition_code,p_inspection_outcome,
  CASE WHEN v_discrepancy IS NULL THEN 'none' ELSE 'open' END,v_discrepancy,
  p_warranty_ref,p_service_contract_ref,p_source_ref,v_event_id,'pending_acceptance');
 RETURN v_event_id;
END
$record_receipt$;

CREATE FUNCTION sw_police.reject_resource_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $resource_history_guard$
BEGIN
 RAISE EXCEPTION 'resource history is append-only';
END
$resource_history_guard$;

CREATE TABLE sw_police.resource_asset_identity (
 asset_identity_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
 identity_namespace text NOT NULL,
 identity_value text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 UNIQUE(identity_namespace,identity_value)
);
CREATE INDEX resource_asset_identity_asset_idx
 ON sw_police.resource_asset_identity(asset_id);
CREATE TRIGGER resource_asset_identity_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_identity
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TABLE sw_police.resource_asset_receipt_discrepancy_resolution (
 resolution_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 receipt_id text NOT NULL UNIQUE REFERENCES sw_police.resource_asset_receipt(receipt_id),
 resolved_tick bigint NOT NULL CHECK(resolved_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 resolution_detail text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE TRIGGER resource_asset_receipt_discrepancy_resolution_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_receipt_discrepancy_resolution
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

CREATE FUNCTION sw_police.resolve_resource_asset_receipt_discrepancy(
 p_receipt_id text,p_actor_ref text,p_decision_id text,p_resolution_detail text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $resolve_receipt_discrepancy$
DECLARE
 v_tick bigint; v_receipt sw_police.resource_asset_receipt%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_resolution_detail,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'discrepancy resolution requires receipt, authority, detail and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:RECEIPT:RESOLVE:'||p_idempotency_key,9017));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_resolve_receipt_discrepancy',
  'receipt_id',p_receipt_id,'actor_ref',p_actor_ref,'decision_id',p_decision_id,
  'resolution_detail',p_resolution_detail);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:RECEIPT:RESOLVE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'discrepancy resolution idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_receipt FROM sw_police.resource_asset_receipt
 WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF v_receipt.receipt_state<>'pending_acceptance' OR v_receipt.discrepancy_state<>'open' THEN
  RAISE EXCEPTION 'only an open discrepancy on a pending receipt can be resolved';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.resolve_receipt_discrepancy','resource_asset_receipt',p_receipt_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit discrepancy resolution';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_ASSET_RECEIPT_DISCREPANCY_RESOLVED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset_receipt',
  p_receipt_id,p_source_ref,v_attrs,'BP09:RECEIPT:RESOLVE:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.resource_asset_receipt SET discrepancy_state='resolved'
 WHERE receipt_id=p_receipt_id;
 INSERT INTO sw_police.resource_asset_receipt_discrepancy_resolution(
  receipt_id,resolved_tick,actor_ref,decision_id,resolution_detail,source_ref,source_event_id
 ) VALUES(p_receipt_id,v_tick,p_actor_ref,p_decision_id,p_resolution_detail,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$resolve_receipt_discrepancy$;

CREATE FUNCTION sw_police.accept_resource_asset_receipt(
 p_receipt_id text,p_asset_id text,p_asset_tag text,p_actor_ref text,
 p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $accept_receipt$
DECLARE
 v_tick bigint; v_receipt sw_police.resource_asset_receipt%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb; v_serviceability text; v_condition text;
BEGIN
 IF length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_asset_tag,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'asset acceptance requires receipt, assigned identity, authority, reason and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:ASSET:ACCEPT:'||p_idempotency_key,9017));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_accept_asset_receipt','receipt_id',p_receipt_id,
  'asset_id',p_asset_id,'asset_tag',p_asset_tag,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:ASSET:ACCEPT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'asset acceptance idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_receipt FROM sw_police.resource_asset_receipt
 WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF v_receipt.receipt_state<>'pending_acceptance'
 OR v_receipt.discrepancy_state NOT IN ('none','resolved')
 OR v_receipt.inspection_outcome NOT IN ('passed','not_required')
 OR v_receipt.condition_code IN ('poor','unknown') THEN
  RAISE EXCEPTION 'receipt has unresolved discrepancy or failed/pending inspection/condition and cannot be accepted';
 END IF;
 IF p_asset_tag<>v_receipt.proposed_asset_tag THEN
  RAISE EXCEPTION 'accepted asset tag must match the recorded proposed tag';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_identity i
  WHERE i.identity_namespace='manufacturer_serial'
   AND i.identity_value=v_receipt.manufacturer_serial_ref) THEN
  RAISE EXCEPTION 'manufacturer serial is already registered to another asset';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.accept_receipt','resource_asset_receipt',p_receipt_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit receipt acceptance';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_ASSET_RECEIPT_ACCEPTED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset',p_asset_id,
  p_source_ref,v_attrs,'BP09:ASSET:ACCEPT:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 v_serviceability:=CASE WHEN v_receipt.condition_code IN ('new','good','fair')
  THEN 'serviceable' ELSE 'unknown' END;
 INSERT INTO sw_police.resource_asset(
  asset_id,resource_model_id,asset_tag,lifecycle_state,serviceability_state,
  condition_code,owner_component_id,location_ref,acquired_tick,source_ref
 ) VALUES(p_asset_id,v_receipt.resource_model_id,p_asset_tag,'available',
  v_serviceability,v_receipt.condition_code,v_receipt.owner_component_id,
  v_receipt.receiving_location_ref,v_tick,p_source_ref);
 INSERT INTO sw_police.resource_asset_identity(asset_id,identity_namespace,identity_value,source_ref)
 SELECT p_asset_id,'manufacturer_serial',v_receipt.manufacturer_serial_ref,p_source_ref||':SERIAL'
 WHERE v_receipt.manufacturer_serial_ref IS NOT NULL;
 INSERT INTO sw_police.resource_asset_event(
  asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
  prior_serviceability_state,resulting_serviceability_state,effective_tick,
  source_event_id,actor_ref,reason,source_ref
 ) VALUES(p_asset_id,'registered',NULL,'available',NULL,v_serviceability,
  v_tick,v_event_id,p_actor_ref,p_reason,p_source_ref);
 UPDATE sw_police.resource_asset_receipt SET receipt_state='accepted',
  accepted_tick=v_tick,accepted_by_ref=p_actor_ref,acceptance_decision_id=p_decision_id,
  acceptance_reason=p_reason,accepted_asset_id=p_asset_id
 WHERE receipt_id=p_receipt_id;
 RETURN v_event_id;
END
$accept_receipt$;

CREATE FUNCTION sw_police.reject_resource_asset_receipt(
 p_receipt_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $reject_receipt$
DECLARE
 v_tick bigint; v_receipt sw_police.resource_asset_receipt%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'receipt rejection requires receipt, authority, reason and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:ASSET:REJECT:'||p_idempotency_key,9017));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_reject_asset_receipt','receipt_id',p_receipt_id,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:ASSET:REJECT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'receipt rejection idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_receipt FROM sw_police.resource_asset_receipt
 WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF v_receipt.receipt_state<>'pending_acceptance' THEN
  RAISE EXCEPTION 'only pending receipts can be rejected';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.reject_receipt','resource_asset_receipt',p_receipt_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit receipt rejection';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_ASSET_RECEIPT_REJECTED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset_receipt',
  p_receipt_id,p_source_ref,v_attrs,'BP09:ASSET:REJECT:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.resource_asset_receipt SET receipt_state='rejected'
 WHERE receipt_id=p_receipt_id;
 RETURN v_event_id;
END
$reject_receipt$;

CREATE VIEW sw_police.resource_asset_receipt_queue AS
SELECT r.receipt_id,r.procurement_ref,r.supplier_or_transferor_ref,r.receipt_kind,
 r.resource_model_id,r.proposed_asset_tag,r.received_tick,r.received_by_ref,
 r.receiving_location_ref,r.condition_code,r.inspection_outcome,r.discrepancy_state,
 r.receipt_state,r.accepted_asset_id,s.world_tick
FROM sw_police.resource_asset_receipt r CROSS JOIN sw_runtime.state s
WHERE s.singleton=1;

REVOKE ALL ON sw_police.resource_asset_receipt FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_asset_receipt,sw_police.resource_asset_receipt_queue,
 sw_police.resource_asset_identity,sw_police.resource_asset_receipt_discrepancy_resolution
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_resource_asset_receipt(
 text,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_resource_asset_receipt(
 text,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.resolve_resource_asset_receipt_discrepancy(
 text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.resolve_resource_asset_receipt_discrepancy(
 text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.accept_resource_asset_receipt(
 text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.accept_resource_asset_receipt(
 text,text,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.reject_resource_asset_receipt(
 text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.reject_resource_asset_receipt(
 text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_police.resource_asset_receipt IS
 'BP09 physical receipt register. Receipt is not acceptance or payment. Only an accepted, discrepancy-free and inspected serialized receipt creates an operational asset record; procurement authority and finance remain BP34-owned.';
COMMIT;
