-- BP09 staged stock/consumable receipts with inspection and controlled inventory acceptance.
-- Procurement orders, invoice and payment remain BP34-owned.
DO $preflight$
BEGIN
 IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
  OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
  OR to_regclass('sw_police.resource_stock_lot') IS NULL
  OR to_regclass('sw_police.resource_stock_event') IS NULL THEN
  RAISE EXCEPTION 'BP09 staged stock receipts require the stock ledger foundation';
 END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_stock_receipt (
 receipt_id text PRIMARY KEY,
 stock_item_id text NOT NULL REFERENCES sw_police.resource_stock_item(stock_item_id) ON DELETE RESTRICT,
 lot_reference text NOT NULL,
 location_ref text NOT NULL,
 expected_quantity numeric(14,3) NOT NULL CHECK(expected_quantity>0),
 expiry_tick bigint,
 supplier_ref text NOT NULL,
 procurement_ref text NOT NULL,
 receipt_state text NOT NULL CHECK(receipt_state IN ('pending_inspection','accepted','rejected')),
 received_tick bigint NOT NULL CHECK(received_tick>=0),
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
CREATE INDEX resource_stock_receipt_queue_idx ON sw_police.resource_stock_receipt(received_tick,receipt_id)
 WHERE receipt_state='pending_inspection';

CREATE TABLE sw_police.resource_stock_receipt_inspection (
 inspection_id text PRIMARY KEY,
 receipt_id text NOT NULL REFERENCES sw_police.resource_stock_receipt(receipt_id) ON DELETE RESTRICT,
 outcome text NOT NULL CHECK(outcome IN ('passed','failed','discrepant')),
 quantity_verified numeric(14,3) NOT NULL CHECK(quantity_verified>=0),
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
CREATE INDEX resource_stock_receipt_inspection_latest_idx
 ON sw_police.resource_stock_receipt_inspection(receipt_id,inspection_tick DESC,inspection_id);

CREATE TABLE sw_police.resource_stock_receipt_event (
 receipt_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 receipt_id text NOT NULL REFERENCES sw_police.resource_stock_receipt(receipt_id) ON DELETE RESTRICT,
 event_kind text NOT NULL CHECK(event_kind IN ('staged','inspected','accepted','rejected')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT
);

CREATE FUNCTION sw_police.guard_resource_stock_receipt_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'BP09 stock receipt changes require an owner-controlled writer';
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 stock receipt records cannot be deleted'; END IF;
 IF (OLD.receipt_id,OLD.stock_item_id,OLD.lot_reference,OLD.location_ref,OLD.expected_quantity,
     OLD.expiry_tick,OLD.supplier_ref,OLD.procurement_ref,OLD.received_tick,OLD.received_by_ref,
     OLD.decision_id,OLD.reason,OLD.source_ref,OLD.source_event_id)
    IS DISTINCT FROM
    (NEW.receipt_id,NEW.stock_item_id,NEW.lot_reference,NEW.location_ref,NEW.expected_quantity,
     NEW.expiry_tick,NEW.supplier_ref,NEW.procurement_ref,NEW.received_tick,NEW.received_by_ref,
     NEW.decision_id,NEW.reason,NEW.source_ref,NEW.source_event_id)
    OR OLD.receipt_state<>'pending_inspection' OR NEW.receipt_state NOT IN ('accepted','rejected') THEN
  RAISE EXCEPTION 'BP09 stock receipt origin is immutable and may complete only once';
 END IF;
 RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_stock_receipt_guard BEFORE UPDATE OR DELETE ON sw_police.resource_stock_receipt
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_stock_receipt_change();
CREATE TRIGGER resource_stock_receipt_no_truncate BEFORE TRUNCATE ON sw_police.resource_stock_receipt
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_receipt_inspection_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_stock_receipt_inspection
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_receipt_inspection_no_truncate BEFORE TRUNCATE ON sw_police.resource_stock_receipt_inspection
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_receipt_event_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_stock_receipt_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_receipt_event_no_truncate BEFORE TRUNCATE ON sw_police.resource_stock_receipt_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_STOCK_RECEIPT_STAGED','Police stock delivery recorded pending inspection and acceptance'),
 ('POLICE_STOCK_RECEIPT_INSPECTED','Police stock receipt inspection evidence recorded'),
 ('POLICE_STOCK_RECEIPT_ACCEPTED','Police stock receipt accepted into on-hand inventory'),
 ('POLICE_STOCK_RECEIPT_REJECTED','Police stock receipt rejected'),
 ('RESOURCE_STOCK_MOVEMENT_RECORDED','Police stock movement recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_stage_stock_receipt(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_receipt_id text,p_stock_item_id text,p_lot_reference text,p_location_ref text,
 p_expected_quantity numeric,p_expiry_tick bigint,p_supplier_ref text,p_procurement_ref text,
 p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $stage_stock_receipt$
DECLARE actor text; item sw_police.resource_stock_item%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_receipt',p_receipt_id,p_expected_tick);
 IF p_receipt_id IS NULL OR length(btrim(p_receipt_id)) NOT BETWEEN 1 AND 80
  OR p_stock_item_id IS NULL OR p_lot_reference IS NULL OR length(btrim(p_lot_reference)) NOT BETWEEN 1 AND 120
  OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
  OR p_expected_quantity IS NULL OR p_expected_quantity<=0 OR p_supplier_ref IS NULL
  OR p_procurement_ref IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stock receipt requires item, lot, location, positive quantity, supplier and procurement reference';
 END IF;
 SELECT * INTO STRICT item FROM sw_police.resource_stock_item WHERE stock_item_id=p_stock_item_id;
 IF NOT item.expiry_tracked AND p_expiry_tick IS NOT NULL THEN
  RAISE EXCEPTION 'non-expiry-tracked stock cannot carry an expiry tick';
 END IF;
 IF item.expiry_tracked AND (p_expiry_tick IS NULL OR p_expiry_tick<=p_expected_tick) THEN
  RAISE EXCEPTION 'expiry-tracked stock receipt requires a future expiry tick';
 END IF;
 attrs:=jsonb_build_object('operation','stock_receipt_stage','receipt_id',p_receipt_id,
  'stock_item_id',p_stock_item_id,'lot_reference',p_lot_reference,'location_ref',p_location_ref,
  'expected_quantity',p_expected_quantity,'expiry_tick',p_expiry_tick,'supplier_ref',p_supplier_ref,
  'procurement_ref',p_procurement_ref,'decision_id',p_decision_id,'reason',p_reason);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'receipt_id'=p_receipt_id AND e.attributes->>'stock_item_id'=p_stock_item_id
   AND e.attributes->>'lot_reference'=p_lot_reference AND e.attributes->>'location_ref'=p_location_ref
   AND e.attributes->>'expected_quantity'=p_expected_quantity::text
   AND e.attributes->>'expiry_tick' IS NOT DISTINCT FROM p_expiry_tick::text
   AND e.attributes->>'supplier_ref'=p_supplier_ref AND e.attributes->>'procurement_ref'=p_procurement_ref
   AND e.attributes->>'actor_ref'=actor
   AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 staged stock receipt idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_stock_lot WHERE stock_item_id=p_stock_item_id AND lot_reference=p_lot_reference)
  OR EXISTS(SELECT 1 FROM sw_police.resource_stock_receipt WHERE stock_item_id=p_stock_item_id AND lot_reference=p_lot_reference
    AND receipt_state<>'rejected') THEN
  RAISE EXCEPTION 'BP09 stock lot already exists or is pending another receipt';
 END IF;
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_RECEIPT_STAGED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 INSERT INTO sw_police.resource_stock_receipt(
  receipt_id,stock_item_id,lot_reference,location_ref,expected_quantity,expiry_tick,supplier_ref,
  procurement_ref,receipt_state,received_tick,received_by_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,p_stock_item_id,p_lot_reference,p_location_ref,p_expected_quantity,p_expiry_tick,
  p_supplier_ref,p_procurement_ref,'pending_inspection',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 INSERT INTO sw_police.resource_stock_receipt_event(
  receipt_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,'staged',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$stage_stock_receipt$;

CREATE FUNCTION sw_police.bp09_record_stock_receipt_inspection(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_inspection_id text,p_receipt_id text,p_outcome text,p_quantity_verified numeric,
 p_evidence_ref text,p_inspector_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $inspect_stock_receipt$
DECLARE actor text; receipt sw_police.resource_stock_receipt%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_receipt',p_receipt_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'inspection_id'=p_inspection_id AND e.attributes->>'receipt_id'=p_receipt_id
   AND e.attributes->>'outcome'=p_outcome AND e.attributes->>'quantity_verified'=p_quantity_verified::text
   AND e.attributes->>'evidence_ref'=p_evidence_ref AND e.attributes->>'inspector_ref'=p_inspector_ref
   AND e.attributes->>'actor_ref'=actor
   AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock receipt inspection idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT receipt FROM sw_police.resource_stock_receipt WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF receipt.receipt_state<>'pending_inspection' OR p_outcome NOT IN ('passed','failed','discrepant')
  OR p_quantity_verified IS NULL OR p_quantity_verified<0 OR p_quantity_verified>receipt.expected_quantity
  OR p_evidence_ref IS NULL OR p_inspector_ref IS NULL
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stock receipt inspection requires pending receipt, verified quantity, evidence and outcome';
 END IF;
 attrs:=jsonb_build_object('operation','stock_receipt_inspection','inspection_id',p_inspection_id,
  'receipt_id',p_receipt_id,'outcome',p_outcome,'quantity_verified',p_quantity_verified,
  'evidence_ref',p_evidence_ref,'inspector_ref',p_inspector_ref,'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_RECEIPT_INSPECTED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 INSERT INTO sw_police.resource_stock_receipt_inspection(
  inspection_id,receipt_id,outcome,quantity_verified,evidence_ref,inspector_ref,inspection_tick,
  actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_inspection_id,p_receipt_id,p_outcome,p_quantity_verified,p_evidence_ref,p_inspector_ref,
  p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 INSERT INTO sw_police.resource_stock_receipt_event(
  receipt_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,'inspected',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$inspect_stock_receipt$;

CREATE FUNCTION sw_police.bp09_accept_stock_receipt(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_receipt_id text,p_inspection_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $accept_stock_receipt$
DECLARE actor text; receipt sw_police.resource_stock_receipt%ROWTYPE;
 inspection sw_police.resource_stock_receipt_inspection%ROWTYPE; event_id bigint; stock_event_id bigint;
 lot_id text; attrs jsonb; balance numeric(14,3);
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_receipt',p_receipt_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'receipt_id'=p_receipt_id AND e.attributes->>'inspection_id'=p_inspection_id
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock receipt acceptance idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT receipt FROM sw_police.resource_stock_receipt WHERE receipt_id=p_receipt_id FOR UPDATE;
 SELECT * INTO STRICT inspection FROM sw_police.resource_stock_receipt_inspection
  WHERE inspection_id=p_inspection_id AND receipt_id=p_receipt_id;
 IF receipt.receipt_state<>'pending_inspection' OR inspection.outcome<>'passed'
  OR inspection.quantity_verified<=0 OR inspection.inspection_tick>p_expected_tick
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stock receipt acceptance requires passed evidence-backed inspection with positive quantity';
 END IF;
 lot_id:='SWPS-STOCK-LOT-'||md5(receipt.stock_item_id||':'||receipt.lot_reference);
 IF EXISTS(SELECT 1 FROM sw_police.resource_stock_lot WHERE stock_item_id=receipt.stock_item_id
  AND lot_reference=receipt.lot_reference) THEN RAISE EXCEPTION 'BP09 stock lot already exists'; END IF;
 attrs:=jsonb_build_object('operation','stock_movement','stock_item_id',receipt.stock_item_id,
  'lot_reference',receipt.lot_reference,'movement','receive','quantity',inspection.quantity_verified,
  'location_ref',receipt.location_ref,'expiry_tick',receipt.expiry_tick,'supplier_ref',receipt.supplier_ref,
  'receipt_id',receipt.receipt_id,'decision_id',p_decision_id,'reason',p_reason);
 stock_event_id:=sw_police.bp09_emit_event('RESOURCE_STOCK_MOVEMENT_RECORDED',p_expected_tick,actor,
  'BP09:STOCK-RECEIPT-LOT:'||receipt.receipt_id,'BP09:STOCK-RECEIPT-LOT:'||receipt.receipt_id,attrs);
 INSERT INTO sw_police.resource_stock_lot(
  stock_lot_id,stock_item_id,lot_reference,location_ref,quantity_on_hand,expiry_tick,
  lot_state,supplier_ref,receipt_ref,source_ref
 ) VALUES(lot_id,receipt.stock_item_id,receipt.lot_reference,receipt.location_ref,
  inspection.quantity_verified,receipt.expiry_tick,'available',receipt.supplier_ref,
  receipt.receipt_id,'BP09:STOCK-RECEIPT-LOT:'||receipt.receipt_id);
 INSERT INTO sw_police.resource_stock_event(
  stock_lot_id,stock_item_id,movement_kind,quantity_delta,balance_after,effective_tick,
  actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(lot_id,receipt.stock_item_id,'received',inspection.quantity_verified,
  inspection.quantity_verified,p_expected_tick,actor,p_decision_id,p_reason,
  'BP09:STOCK-RECEIPT-LOT:'||receipt.receipt_id,stock_event_id);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_RECEIPT_ACCEPTED',p_expected_tick,actor,p_source_ref,p_idempotency_key,
  jsonb_build_object('operation','stock_receipt_accept','receipt_id',p_receipt_id,
   'inspection_id',p_inspection_id,'stock_lot_id',lot_id,'quantity',inspection.quantity_verified,
   'decision_id',p_decision_id,'reason',p_reason));
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stock_receipt SET receipt_state='accepted',completed_tick=p_expected_tick,
  completed_by_ref=actor,completion_decision_id=p_decision_id,completion_reason=p_reason,
  completion_source_ref=p_source_ref,completion_event_id=event_id WHERE receipt_id=p_receipt_id;
 INSERT INTO sw_police.resource_stock_receipt_event(
  receipt_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,'accepted',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$accept_stock_receipt$;

CREATE FUNCTION sw_police.bp09_reject_stock_receipt(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_receipt_id text,p_inspection_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $reject_stock_receipt$
DECLARE actor text; receipt sw_police.resource_stock_receipt%ROWTYPE;
 inspection sw_police.resource_stock_receipt_inspection%ROWTYPE; event_id bigint;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_receipt',p_receipt_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'receipt_id'=p_receipt_id AND e.attributes->>'inspection_id'=p_inspection_id
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock receipt rejection idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT receipt FROM sw_police.resource_stock_receipt WHERE receipt_id=p_receipt_id FOR UPDATE;
 SELECT * INTO STRICT inspection FROM sw_police.resource_stock_receipt_inspection
  WHERE inspection_id=p_inspection_id AND receipt_id=p_receipt_id;
 IF receipt.receipt_state<>'pending_inspection' OR inspection.outcome NOT IN ('failed','discrepant')
  OR inspection.inspection_tick>p_expected_tick
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stock receipt rejection requires failed or discrepant inspection';
 END IF;
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_RECEIPT_REJECTED',p_expected_tick,actor,p_source_ref,p_idempotency_key,
  jsonb_build_object('operation','stock_receipt_reject','receipt_id',p_receipt_id,
   'inspection_id',p_inspection_id,'decision_id',p_decision_id,'reason',p_reason));
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stock_receipt SET receipt_state='rejected',completed_tick=p_expected_tick,
  completed_by_ref=actor,completion_decision_id=p_decision_id,completion_reason=p_reason,
  completion_source_ref=p_source_ref,completion_event_id=event_id WHERE receipt_id=p_receipt_id;
 INSERT INTO sw_police.resource_stock_receipt_event(
  receipt_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_receipt_id,'rejected',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$reject_stock_receipt$;

CREATE VIEW sw_police.resource_stock_receipt_status AS
SELECT r.receipt_id,r.stock_item_id,r.lot_reference,r.location_ref,r.expected_quantity,
 r.receipt_state,r.received_tick,i.inspection_id,i.outcome,i.quantity_verified,
 i.evidence_ref,i.inspection_tick
FROM sw_police.resource_stock_receipt r
LEFT JOIN LATERAL (
 SELECT i0.* FROM sw_police.resource_stock_receipt_inspection i0
 WHERE i0.receipt_id=r.receipt_id ORDER BY i0.inspection_tick DESC,i0.inspection_id DESC LIMIT 1
) i ON true;

ALTER TABLE sw_police.resource_stock_receipt OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_stock_receipt_inspection OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_stock_receipt_event OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_stock_receipt_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_stage_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,numeric,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_record_stock_receipt_inspection(uuid,uuid,text,bigint,text,text,text,numeric,text,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_accept_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_reject_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.resource_stock_receipt,sw_police.resource_stock_receipt_inspection,
 sw_police.resource_stock_receipt_event,sw_police.resource_stock_receipt_status
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_stock_receipt,sw_police.resource_stock_receipt_inspection,
 sw_police.resource_stock_receipt_event,sw_police.resource_stock_receipt_status
 TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_stock_receipt_change(),
 sw_police.bp09_stage_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,numeric,bigint,text,text,text,text,text),
 sw_police.bp09_record_stock_receipt_inspection(uuid,uuid,text,bigint,text,text,text,numeric,text,text,text,text,text),
 sw_police.bp09_accept_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text),
 sw_police.bp09_reject_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_stage_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,numeric,bigint,text,text,text,text,text),
 sw_police.bp09_record_stock_receipt_inspection(uuid,uuid,text,bigint,text,text,text,numeric,text,text,text,text,text),
 sw_police.bp09_accept_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text),
 sw_police.bp09_reject_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text)
 TO sw_game_command;
