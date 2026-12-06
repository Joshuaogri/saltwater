-- BP09 staged stock/consumable receipt, inspection and controlled acceptance.
-- Pending deliveries are not on-hand inventory. Only an accepted, inspected receipt
-- can create a positive stock movement. Proposal only; not applied to Neon.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_STOCK_RECEIPT_STAGED','Police stock delivery recorded pending inspection and acceptance'),
 ('POLICE_STOCK_RECEIPT_INSPECTED','Police stock receipt inspection evidence recorded'),
 ('POLICE_STOCK_RECEIPT_ACCEPTED','Police stock receipt accepted into on-hand inventory'),
 ('POLICE_STOCK_RECEIPT_REJECTED','Police stock receipt rejected'),
 ('POLICE_STOCK_RECEIPT_DISCREPANCY_RESOLVED','Police stock receipt discrepancy resolved with evidence')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_stock_receipt (
 receipt_id text PRIMARY KEY,
 stock_item_id text NOT NULL REFERENCES sw_police.stock_item(stock_item_id),
 lot_reference text NOT NULL,
 quantity_received numeric(14,3) NOT NULL CHECK(quantity_received>0),
 location_ref text NOT NULL,
 expiry_tick bigint,
 supplier_ref text,
 procurement_ref text NOT NULL,
 received_tick bigint NOT NULL CHECK(received_tick>=0),
 received_by_ref text NOT NULL,
 condition_code text NOT NULL CHECK(condition_code IN ('good','fair','poor','unknown')),
 discrepancy_state text NOT NULL CHECK(discrepancy_state IN ('none','open','resolved')),
 discrepancy_detail text,
 source_ref text NOT NULL UNIQUE,
 receipt_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 receipt_state text NOT NULL CHECK(receipt_state IN ('pending_inspection','pending_acceptance','accepted','rejected')),
 accepted_tick bigint,
 accepted_by_ref text,
 acceptance_decision_id text,
 acceptance_reason text,
 stock_movement_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK((discrepancy_state='none' AND discrepancy_detail IS NULL)
  OR (discrepancy_state IN ('open','resolved') AND discrepancy_detail IS NOT NULL)),
 CHECK((receipt_state='accepted' AND accepted_tick IS NOT NULL AND accepted_by_ref IS NOT NULL
  AND acceptance_decision_id IS NOT NULL AND acceptance_reason IS NOT NULL
  AND stock_movement_event_id IS NOT NULL)
  OR (receipt_state<>'accepted' AND accepted_tick IS NULL AND accepted_by_ref IS NULL
  AND acceptance_decision_id IS NULL AND acceptance_reason IS NULL
  AND stock_movement_event_id IS NULL)),
 UNIQUE(stock_item_id,lot_reference,receipt_id)
);
CREATE INDEX resource_stock_receipt_state_idx
 ON sw_police.resource_stock_receipt(receipt_state,received_tick);
CREATE INDEX resource_stock_receipt_procurement_idx
 ON sw_police.resource_stock_receipt(procurement_ref,received_tick);

CREATE TABLE sw_police.resource_stock_receipt_inspection (
 inspection_id text PRIMARY KEY,
 receipt_id text NOT NULL REFERENCES sw_police.resource_stock_receipt(receipt_id),
 inspection_kind text NOT NULL CHECK(inspection_kind IN ('quantity','identity','condition','expiry','quality')),
 outcome text NOT NULL CHECK(outcome IN ('passed','failed','restricted','quarantined')),
 checklist_version text NOT NULL CHECK(length(btrim(checklist_version)) BETWEEN 1 AND 120),
 findings text NOT NULL CHECK(length(btrim(findings)) BETWEEN 5 AND 4000),
 inspected_tick bigint NOT NULL CHECK(inspected_tick>=0),
 inspector_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_stock_receipt_inspection_history_idx
 ON sw_police.resource_stock_receipt_inspection(receipt_id,inspected_tick DESC,source_event_id DESC);
CREATE TRIGGER resource_stock_receipt_inspection_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_stock_receipt_inspection
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_stock_event_mutation();

CREATE TABLE sw_police.resource_stock_receipt_discrepancy_resolution (
 resolution_id text PRIMARY KEY,
 receipt_id text NOT NULL REFERENCES sw_police.resource_stock_receipt(receipt_id),
 resolved_tick bigint NOT NULL CHECK(resolved_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 resolution_detail text NOT NULL CHECK(length(btrim(resolution_detail)) BETWEEN 10 AND 2000),
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE TRIGGER resource_stock_receipt_resolution_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_stock_receipt_discrepancy_resolution
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_stock_event_mutation();

CREATE FUNCTION sw_police.guard_resource_stock_receipt()
RETURNS trigger LANGUAGE plpgsql AS $stock_receipt_guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'stock receipt records cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['receipt_state','discrepancy_state','accepted_tick','accepted_by_ref',
   'acceptance_decision_id','acceptance_reason','stock_movement_event_id'])
  IS DISTINCT FROM
  (to_jsonb(OLD)-ARRAY['receipt_state','discrepancy_state','accepted_tick','accepted_by_ref',
   'acceptance_decision_id','acceptance_reason','stock_movement_event_id']) THEN
  RAISE EXCEPTION 'stock receipt facts are immutable; use linked resolution evidence';
 END IF;
 IF OLD.receipt_state NOT IN ('pending_inspection','pending_acceptance')
  OR NEW.receipt_state NOT IN ('pending_acceptance','accepted','rejected') THEN
  RAISE EXCEPTION 'invalid stock receipt state transition';
 END IF;
 IF NEW.discrepancy_state IS DISTINCT FROM OLD.discrepancy_state
  AND NOT (OLD.discrepancy_state='open' AND NEW.discrepancy_state='resolved') THEN
  RAISE EXCEPTION 'only an open stock receipt discrepancy may be resolved';
 END IF;
 RETURN NEW;
END
$stock_receipt_guard$;
CREATE TRIGGER resource_stock_receipt_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_stock_receipt
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_stock_receipt();

CREATE FUNCTION sw_police.guard_received_stock_event_source()
RETURNS trigger LANGUAGE plpgsql AS $stock_event_receipt_gate$
DECLARE v_receipt sw_police.resource_stock_receipt%ROWTYPE;
BEGIN
 IF NEW.movement_kind='received' THEN
  SELECT * INTO v_receipt FROM sw_police.resource_stock_receipt
  WHERE source_ref=NEW.source_ref AND receipt_state='accepted'
  FOR SHARE;
  IF NOT FOUND OR v_receipt.stock_item_id<>NEW.stock_item_id
   OR v_receipt.quantity_received<>NEW.quantity_delta
   OR v_receipt.lot_reference<>(SELECT lot_reference FROM sw_police.stock_lot
     WHERE stock_lot_id=NEW.stock_lot_id)
   OR v_receipt.location_ref<>(SELECT location_ref FROM sw_police.stock_lot
     WHERE stock_lot_id=NEW.stock_lot_id)
   OR v_receipt.expiry_tick IS DISTINCT FROM (SELECT expiry_tick FROM sw_police.stock_lot
     WHERE stock_lot_id=NEW.stock_lot_id)
   OR v_receipt.stock_movement_event_id IS NULL
   OR NOT EXISTS(
    SELECT 1 FROM sw_core.simulation_event e
    WHERE e.event_id=NEW.source_event_id
     AND e.source_ref=v_receipt.source_ref
     AND e.subject_kind='stock_item' AND e.subject_ref = v_receipt.stock_item_id
     AND e.attributes @> jsonb_build_object(
      'operation','bp09_stock_movement','movement','receive',
      'stock_item_id',v_receipt.stock_item_id,
      'quantity',v_receipt.quantity_received,
      'location_ref',v_receipt.location_ref
     )
   ) THEN
   RAISE EXCEPTION 'positive stock receipt movement requires matching accepted staged receipt and canonical movement event';
  END IF;
 END IF;
 RETURN NEW;
END
$stock_event_receipt_gate$;
CREATE TRIGGER stock_event_requires_accepted_receipt
BEFORE INSERT ON sw_police.stock_event
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_received_stock_event_source();

CREATE FUNCTION sw_police.record_resource_stock_receipt(
 p_receipt_id text,p_stock_item_id text,p_lot_reference text,p_quantity numeric,
 p_location_ref text,p_expiry_tick bigint,p_supplier_ref text,p_procurement_ref text,
 p_condition_code text,p_discrepancy_detail text,p_actor_ref text,p_decision_id text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $stage_stock_receipt$
DECLARE v_tick bigint; v_type smallint; v_event bigint; v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
BEGIN
 IF length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_stock_item_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_lot_reference,''))) NOT BETWEEN 1 AND 160
 OR p_quantity IS NULL OR p_quantity<=0
 OR length(btrim(coalesce(p_location_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_procurement_ref,''))) NOT BETWEEN 1 AND 200
 OR p_condition_code NOT IN ('good','fair','poor','unknown')
 OR (p_discrepancy_detail IS NOT NULL AND length(btrim(p_discrepancy_detail)) NOT BETWEEN 5 AND 2000)
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock receipt requires valid item, lot, quantity, location, procurement, condition, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:RECEIPT:'||p_idempotency_key,9020));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.receive','stock_item',p_stock_item_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit stock receipt staging';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_stage_stock_receipt','receipt_id',p_receipt_id,
  'stock_item_id',p_stock_item_id,'lot_reference',p_lot_reference,'quantity',p_quantity,
  'location_ref',p_location_ref,'expiry_tick',p_expiry_tick,'supplier_ref',p_supplier_ref,
  'procurement_ref',p_procurement_ref,'condition_code',p_condition_code,
  'discrepancy_detail',p_discrepancy_detail,'actor_ref',p_actor_ref,'decision_id',p_decision_id);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:RECEIPT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock receipt staging idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.stock_item i WHERE i.stock_item_id=p_stock_item_id
  AND i.expiry_tracked AND p_expiry_tick IS NULL) THEN
  RAISE EXCEPTION 'expiry-tracked stock requires an expiry tick';
 END IF;
 IF p_expiry_tick IS NOT NULL AND p_expiry_tick<=v_tick THEN
  RAISE EXCEPTION 'already-expired stock cannot be staged for available inventory';
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_RECEIPT_STAGED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_stock_receipt',NULL,p_receipt_id,
  p_source_ref,v_attrs,'BP09:STOCK:RECEIPT:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 INSERT INTO sw_police.resource_stock_receipt(receipt_id,stock_item_id,lot_reference,
  quantity_received,location_ref,expiry_tick,supplier_ref,procurement_ref,received_tick,
  received_by_ref,condition_code,discrepancy_state,discrepancy_detail,source_ref,
  receipt_event_id,receipt_state)
 VALUES(p_receipt_id,p_stock_item_id,p_lot_reference,p_quantity,p_location_ref,
  p_expiry_tick,p_supplier_ref,p_procurement_ref,v_tick,p_actor_ref,p_condition_code,
  CASE WHEN p_discrepancy_detail IS NULL THEN 'none' ELSE 'open' END,
  p_discrepancy_detail,p_source_ref,v_event,
  CASE WHEN p_discrepancy_detail IS NULL THEN 'pending_inspection' ELSE 'pending_inspection' END);
 RETURN v_event;
END
$stage_stock_receipt$;

CREATE FUNCTION sw_police.record_resource_stock_receipt_inspection(
 p_inspection_id text,p_receipt_id text,p_inspection_kind text,p_outcome text,
 p_checklist_version text,p_findings text,p_actor_ref text,p_decision_id text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $inspect_stock_receipt$
DECLARE v_tick bigint; v_receipt sw_police.resource_stock_receipt%ROWTYPE;
 v_type smallint; v_event bigint; v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
BEGIN
 IF length(btrim(coalesce(p_inspection_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR p_inspection_kind NOT IN ('quantity','identity','condition','expiry','quality')
 OR p_outcome NOT IN ('passed','failed','restricted','quarantined')
 OR length(btrim(coalesce(p_checklist_version,''))) NOT BETWEEN 1 AND 120
 OR length(btrim(coalesce(p_findings,''))) NOT BETWEEN 5 AND 4000
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock receipt inspection requires checklist, outcome, findings, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:INSPECT:'||p_idempotency_key,9021));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_receipt FROM sw_police.resource_stock_receipt
 WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF v_receipt.receipt_state<>'pending_inspection' THEN
  RAISE EXCEPTION 'only stock receipts awaiting inspection may be inspected';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.inspect_receipt','resource_stock_receipt',p_receipt_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit stock receipt inspection';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_stock_receipt_inspection',
  'inspection_id',p_inspection_id,'receipt_id',p_receipt_id,
  'inspection_kind',p_inspection_kind,'outcome',p_outcome,
  'checklist_version',p_checklist_version,'findings',p_findings,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:INSPECT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock inspection idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_RECEIPT_DISCREPANCY_RESOLVED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_stock_receipt',NULL,p_receipt_id,
  p_source_ref,v_attrs,'BP09:STOCK:INSPECT:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 INSERT INTO sw_police.resource_stock_receipt_inspection(
  inspection_id,receipt_id,inspection_kind,outcome,checklist_version,findings,
  inspected_tick,inspector_ref,decision_id,source_ref,source_event_id)
 VALUES(p_inspection_id,p_receipt_id,p_inspection_kind,p_outcome,p_checklist_version,
  p_findings,v_tick,p_actor_ref,p_decision_id,p_source_ref,v_event);
 RETURN v_event;
END
$inspect_stock_receipt$;

CREATE FUNCTION sw_police.resolve_resource_stock_receipt_discrepancy(
 p_resolution_id text,p_receipt_id text,p_actor_ref text,p_decision_id text,
 p_resolution_detail text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $resolve_stock_receipt$
DECLARE v_tick bigint; v_receipt sw_police.resource_stock_receipt%ROWTYPE;
 v_type smallint; v_event bigint; v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
BEGIN
 IF length(btrim(coalesce(p_resolution_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_resolution_detail,''))) NOT BETWEEN 10 AND 2000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock discrepancy resolution requires evidence, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:RESOLVE:'||p_idempotency_key,9022));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_receipt FROM sw_police.resource_stock_receipt
 WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF v_receipt.receipt_state<>'pending_inspection' OR v_receipt.discrepancy_state<>'open' THEN
  RAISE EXCEPTION 'only open discrepancies on pending stock receipts may be resolved';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.resolve_receipt_discrepancy','resource_stock_receipt',p_receipt_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit discrepancy resolution';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_stock_receipt_discrepancy_resolved',
  'resolution_id',p_resolution_id,'receipt_id',p_receipt_id,
  'resolution_detail',p_resolution_detail,'actor_ref',p_actor_ref,'decision_id',p_decision_id);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:RESOLVE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock discrepancy resolution idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_RECEIPT_INSPECTED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_stock_receipt',NULL,p_receipt_id,
  p_source_ref,v_attrs,'BP09:STOCK:RESOLVE:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 INSERT INTO sw_police.resource_stock_receipt_discrepancy_resolution(
  resolution_id,receipt_id,resolved_tick,actor_ref,decision_id,resolution_detail,
  source_ref,source_event_id)
 VALUES(p_resolution_id,p_receipt_id,v_tick,p_actor_ref,p_decision_id,
  p_resolution_detail,p_source_ref,v_event);
 UPDATE sw_police.resource_stock_receipt SET discrepancy_state='resolved'
 WHERE receipt_id=p_receipt_id;
 RETURN v_event;
END
$resolve_stock_receipt$;

CREATE FUNCTION sw_police.accept_resource_stock_receipt(
 p_receipt_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $accept_stock_receipt$
DECLARE v_tick bigint; v_receipt sw_police.resource_stock_receipt%ROWTYPE;
 v_latest sw_police.resource_stock_receipt_inspection%ROWTYPE;
 v_type smallint; v_event bigint; v_movement_event bigint;
 v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
BEGIN
 IF length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock receipt acceptance requires actor, authority, reason and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:ACCEPT:'||p_idempotency_key,9023));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_receipt FROM sw_police.resource_stock_receipt
 WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF v_receipt.receipt_state<>'pending_inspection'
 OR v_receipt.discrepancy_state NOT IN ('none','resolved')
 OR v_receipt.condition_code NOT IN ('good','fair') THEN
  RAISE EXCEPTION 'stock receipt has unresolved discrepancy or unacceptable condition';
 END IF;
 SELECT * INTO v_latest FROM sw_police.resource_stock_receipt_inspection
 WHERE receipt_id=p_receipt_id ORDER BY inspected_tick DESC,source_event_id DESC LIMIT 1;
 IF NOT FOUND OR v_latest.outcome<>'passed' THEN
  RAISE EXCEPTION 'latest stock receipt inspection must have passed';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.accept_receipt','resource_stock_receipt',p_receipt_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit stock receipt acceptance';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_accept_stock_receipt',
  'receipt_id',p_receipt_id,'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:ACCEPT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock receipt acceptance idempotency conflict';
  END IF;
  IF v_receipt.stock_movement_event_id IS NULL THEN
   RAISE EXCEPTION 'accepted receipt is missing its stock movement link';
  END IF;
  RETURN v_receipt.stock_movement_event_id;
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_RECEIPT_ACCEPTED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_stock_receipt',NULL,p_receipt_id,
  p_source_ref,v_attrs,'BP09:STOCK:ACCEPT:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 UPDATE sw_police.resource_stock_receipt SET receipt_state='accepted',
  accepted_tick=v_tick,accepted_by_ref=p_actor_ref,acceptance_decision_id=p_decision_id,
  acceptance_reason=p_reason,stock_movement_event_id=v_event
 WHERE receipt_id=p_receipt_id;
 v_movement_event:=sw_police.record_stock_movement(
  v_receipt.stock_item_id,v_receipt.lot_reference,'receive',v_receipt.quantity_received,
  v_receipt.location_ref,v_receipt.expiry_tick,v_receipt.supplier_ref,
  p_actor_ref,p_decision_id,'Accepted staged receipt '||p_receipt_id||': '||p_reason,
  v_receipt.source_ref,'RECEIPT:'||p_receipt_id
 );
 UPDATE sw_police.resource_stock_receipt SET stock_movement_event_id=v_movement_event
 WHERE receipt_id=p_receipt_id;
 RETURN v_movement_event;
END
$accept_stock_receipt$;

CREATE FUNCTION sw_police.reject_resource_stock_receipt(
 p_receipt_id text,p_actor_ref text,p_decision_id text,p_rejection_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $reject_stock_receipt$
DECLARE v_tick bigint; v_receipt sw_police.resource_stock_receipt%ROWTYPE;
 v_type smallint; v_event bigint; v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
BEGIN
 IF length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_rejection_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock receipt rejection requires actor, authority, reason and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:REJECT:'||p_idempotency_key,9024));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_receipt FROM sw_police.resource_stock_receipt
 WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF v_receipt.receipt_state<>'pending_inspection' THEN
  RAISE EXCEPTION 'only pending stock receipts may be rejected';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.reject_receipt','resource_stock_receipt',p_receipt_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit stock receipt rejection';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_reject_stock_receipt',
  'receipt_id',p_receipt_id,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'rejection_reason',p_rejection_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:REJECT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock receipt rejection idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_RECEIPT_REJECTED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_stock_receipt',NULL,p_receipt_id,
  p_source_ref,v_attrs,'BP09:STOCK:REJECT:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 UPDATE sw_police.resource_stock_receipt SET receipt_state='rejected'
 WHERE receipt_id=p_receipt_id;
 RETURN v_event;
END
$reject_stock_receipt$;

CREATE VIEW sw_police.resource_stock_receipt_status AS
SELECT r.receipt_id,r.stock_item_id,r.lot_reference,r.quantity_received,r.location_ref,
 r.receipt_state,r.discrepancy_state,r.condition_code,
 (SELECT i.outcome FROM sw_police.resource_stock_receipt_inspection i
  WHERE i.receipt_id=r.receipt_id ORDER BY i.inspected_tick DESC,i.source_event_id DESC LIMIT 1)
  AS latest_inspection_outcome,
 r.accepted_tick,r.stock_movement_event_id
FROM sw_police.resource_stock_receipt r;

REVOKE ALL ON sw_police.resource_stock_receipt,sw_police.resource_stock_receipt_inspection,
 sw_police.resource_stock_receipt_discrepancy_resolution FROM PUBLIC,sw_game_command;
GRANT SELECT ON sw_police.resource_stock_receipt,sw_police.resource_stock_receipt_inspection,
 sw_police.resource_stock_receipt_discrepancy_resolution,sw_police.resource_stock_receipt_status
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_resource_stock_receipt(
 text,text,text,numeric,text,bigint,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_resource_stock_receipt(
 text,text,text,numeric,text,bigint,text,text,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_resource_stock_receipt_inspection(
 text,text,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_resource_stock_receipt_inspection(
 text,text,text,text,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.resolve_resource_stock_receipt_discrepancy(
 text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.resolve_resource_stock_receipt_discrepancy(
 text,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.accept_resource_stock_receipt(
 text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.accept_resource_stock_receipt(
 text,text,text,text,text,text
) TO sw_game_command;

REVOKE ALL ON FUNCTION sw_police.reject_resource_stock_receipt(
 text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.reject_resource_stock_receipt(
 text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_police.resource_stock_receipt IS
 'Pending bulk-stock delivery. Quantities remain outside on-hand stock until an authorised acceptance posts one idempotent stock movement.';
COMMIT;
