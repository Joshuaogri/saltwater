-- BP09 evidence-backed stocktake counts and controlled variance reconciliation.
DO $preflight$
BEGIN
 IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
  OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
  OR to_regclass('sw_police.resource_stock_lot') IS NULL
  OR to_regclass('sw_police.resource_stock_event') IS NULL THEN
  RAISE EXCEPTION 'BP09 stocktake requires the canonical stock ledger foundation';
 END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_stocktake (
 stocktake_id text PRIMARY KEY,
 stock_lot_id text NOT NULL REFERENCES sw_police.resource_stock_lot(stock_lot_id) ON DELETE RESTRICT,
 stock_item_id text NOT NULL REFERENCES sw_police.resource_stock_item(stock_item_id) ON DELETE RESTRICT,
 location_ref text NOT NULL,
 system_quantity numeric(14,3) NOT NULL CHECK(system_quantity>=0),
 counted_quantity numeric(14,3) CHECK(counted_quantity IS NULL OR counted_quantity>=0),
 variance_quantity numeric(14,3),
 stocktake_state text NOT NULL CHECK(stocktake_state IN ('open','counted','reconciled','cancelled')),
 opened_tick bigint NOT NULL CHECK(opened_tick>=0),
 counted_tick bigint,
 reconciled_tick bigint,
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 evidence_ref text,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 count_source_ref text UNIQUE,
 count_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 reconcile_source_ref text UNIQUE,
 reconcile_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 CHECK((stocktake_state='open' AND counted_tick IS NULL AND counted_quantity IS NULL AND count_event_id IS NULL AND reconcile_event_id IS NULL)
  OR (stocktake_state='counted' AND counted_tick IS NOT NULL AND counted_quantity IS NOT NULL AND count_event_id IS NOT NULL AND reconcile_event_id IS NULL)
  OR (stocktake_state='reconciled' AND counted_tick IS NOT NULL AND counted_quantity IS NOT NULL AND count_event_id IS NOT NULL AND reconcile_event_id IS NOT NULL AND reconciled_tick IS NOT NULL)
  OR stocktake_state='cancelled')
);
CREATE INDEX resource_stocktake_lot_idx ON sw_police.resource_stocktake(stock_lot_id,opened_tick DESC);

CREATE TABLE sw_police.resource_stocktake_event (
 stocktake_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 stocktake_id text NOT NULL REFERENCES sw_police.resource_stocktake(stocktake_id) ON DELETE RESTRICT,
 event_kind text NOT NULL CHECK(event_kind IN ('opened','counted','reconciled','cancelled')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 system_quantity numeric(14,3),
 counted_quantity numeric(14,3),
 variance_quantity numeric(14,3),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 evidence_ref text,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT
);

CREATE FUNCTION sw_police.guard_resource_stocktake_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'BP09 stocktake changes require an owner-controlled writer';
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 stocktake records cannot be deleted'; END IF;
 IF (OLD.stocktake_id,OLD.stock_lot_id,OLD.stock_item_id,OLD.location_ref,OLD.system_quantity,
     OLD.opened_tick,OLD.actor_ref,OLD.decision_id,OLD.reason,OLD.source_ref,OLD.source_event_id)
    IS DISTINCT FROM
    (NEW.stocktake_id,NEW.stock_lot_id,NEW.stock_item_id,NEW.location_ref,NEW.system_quantity,
     NEW.opened_tick,NEW.actor_ref,NEW.decision_id,NEW.reason,NEW.source_ref,NEW.source_event_id)
    OR OLD.stocktake_state NOT IN ('open','counted')
    OR NOT ((OLD.stocktake_state='open' AND NEW.stocktake_state IN ('counted','cancelled'))
      OR (OLD.stocktake_state='counted' AND NEW.stocktake_state IN ('reconciled','cancelled'))) THEN
  RAISE EXCEPTION 'BP09 stocktake origin is immutable and state transition is invalid';
 END IF;
 RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_stocktake_guard BEFORE UPDATE OR DELETE ON sw_police.resource_stocktake
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_stocktake_change();
CREATE TRIGGER resource_stocktake_no_truncate BEFORE TRUNCATE ON sw_police.resource_stocktake
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stocktake_event_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_stocktake_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stocktake_event_no_truncate BEFORE TRUNCATE ON sw_police.resource_stocktake_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_STOCKTAKE_OPENED','Police stocktake opened against a controlled inventory lot'),
 ('POLICE_STOCKTAKE_COUNTED','Evidence-backed physical stock count recorded'),
 ('POLICE_STOCKTAKE_RECONCILED','Approved stocktake variance reconciled to the stock ledger')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_open_stocktake(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_stocktake_id text,p_stock_lot_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $open_stocktake$
DECLARE actor text; lot sw_police.resource_stock_lot%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_lot',p_stock_lot_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'stocktake_id'=p_stocktake_id AND e.attributes->>'stock_lot_id'=p_stock_lot_id
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stocktake open idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT lot FROM sw_police.resource_stock_lot WHERE stock_lot_id=p_stock_lot_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM sw_police.resource_stocktake WHERE stock_lot_id=p_stock_lot_id AND stocktake_state IN ('open','counted')) THEN
  RAISE EXCEPTION 'stock lot already has an open or counted stocktake';
 END IF;
 IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stocktake requires a reason';
 END IF;
 attrs:=jsonb_build_object('operation','stocktake_open','stocktake_id',p_stocktake_id,
  'stock_lot_id',p_stock_lot_id,'system_quantity',lot.quantity_on_hand,
  'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCKTAKE_OPENED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 INSERT INTO sw_police.resource_stocktake(
  stocktake_id,stock_lot_id,stock_item_id,location_ref,system_quantity,stocktake_state,
  opened_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_stocktake_id,p_stock_lot_id,lot.stock_item_id,lot.location_ref,lot.quantity_on_hand,
  'open',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 INSERT INTO sw_police.resource_stocktake_event(
  stocktake_id,event_kind,effective_tick,system_quantity,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_stocktake_id,'opened',p_expected_tick,lot.quantity_on_hand,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$open_stocktake$;

CREATE FUNCTION sw_police.bp09_record_stocktake_count(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_stocktake_id text,p_counted_quantity numeric,p_evidence_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $record_stocktake_count$
DECLARE actor text; take sw_police.resource_stocktake%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stocktake',p_stocktake_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'stocktake_id'=p_stocktake_id
   AND e.attributes->>'counted_quantity'=p_counted_quantity::text
   AND e.attributes->>'evidence_ref'=p_evidence_ref AND e.attributes->>'actor_ref'=actor;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stocktake count idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT take FROM sw_police.resource_stocktake WHERE stocktake_id=p_stocktake_id FOR UPDATE;
 IF take.stocktake_state<>'open' OR p_counted_quantity IS NULL OR p_counted_quantity<0
  OR p_evidence_ref IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stocktake count requires an open stocktake, non-negative count, evidence and reason';
 END IF;
 attrs:=jsonb_build_object('operation','stocktake_count','stocktake_id',p_stocktake_id,
  'stock_lot_id',take.stock_lot_id,'system_quantity',take.system_quantity,
  'counted_quantity',p_counted_quantity,'evidence_ref',p_evidence_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCKTAKE_COUNTED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stocktake SET stocktake_state='counted',counted_quantity=p_counted_quantity,
  variance_quantity=p_counted_quantity-system_quantity,counted_tick=p_expected_tick,
  evidence_ref=p_evidence_ref,count_source_ref=p_source_ref,count_event_id=event_id
  WHERE stocktake_id=p_stocktake_id;
 INSERT INTO sw_police.resource_stocktake_event(
  stocktake_id,event_kind,effective_tick,system_quantity,counted_quantity,variance_quantity,
  actor_ref,decision_id,reason,evidence_ref,source_ref,source_event_id
 ) VALUES(p_stocktake_id,'counted',p_expected_tick,take.system_quantity,p_counted_quantity,
  p_counted_quantity-take.system_quantity,actor,p_decision_id,p_reason,p_evidence_ref,p_source_ref,event_id);
 RETURN event_id;
END
$record_stocktake_count$;

CREATE FUNCTION sw_police.bp09_reconcile_stocktake(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_stocktake_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $reconcile_stocktake$
DECLARE actor text; take sw_police.resource_stocktake%ROWTYPE; lot sw_police.resource_stock_lot%ROWTYPE;
 event_id bigint; stock_event_id bigint; attrs jsonb; delta numeric(14,3);
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stocktake',p_stocktake_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'stocktake_id'=p_stocktake_id AND e.attributes->>'actor_ref'=actor
   AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stocktake reconciliation idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT take FROM sw_police.resource_stocktake WHERE stocktake_id=p_stocktake_id FOR UPDATE;
 SELECT * INTO STRICT lot FROM sw_police.resource_stock_lot WHERE stock_lot_id=take.stock_lot_id FOR UPDATE;
 IF take.stocktake_state<>'counted' OR lot.quantity_on_hand<>take.system_quantity
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stocktake must be counted and its system balance must not have changed before reconciliation';
 END IF;
 IF take.counted_quantity < COALESCE((
  SELECT sum(c.quantity_reserved-c.quantity_issued) FROM sw_police.resource_stock_request_commitment c
  WHERE c.stock_lot_id=lot.stock_lot_id AND c.commitment_state IN ('reserved','partially_issued')
 ),0) THEN
  RAISE EXCEPTION 'stocktake count cannot reduce lot below active reserved commitments';
 END IF;
 attrs:=jsonb_build_object('operation','stocktake_reconcile','stocktake_id',p_stocktake_id,
  'stock_lot_id',lot.stock_lot_id,'system_quantity',take.system_quantity,
  'counted_quantity',take.counted_quantity,'variance_quantity',take.variance_quantity,
  'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCKTAKE_RECONCILED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 delta:=take.counted_quantity-take.system_quantity;
 IF delta<>0 THEN
  stock_event_id:=sw_police.bp09_emit_event('RESOURCE_STOCK_MOVEMENT_RECORDED',p_expected_tick,actor,
   p_source_ref||':LEDGER',p_idempotency_key||':LEDGER',
   jsonb_build_object('operation','stock_movement','stock_item_id',lot.stock_item_id,
    'lot_reference',lot.lot_reference,'movement',CASE WHEN delta>0 THEN 'adjust_in' ELSE 'adjust_out' END,
    'quantity',abs(delta),'location_ref',lot.location_ref,'decision_id',p_decision_id,
    'reason','Stocktake variance reconciliation'));
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_stock_lot SET quantity_on_hand=take.counted_quantity,
   lot_state=CASE WHEN take.counted_quantity=0 THEN 'depleted' ELSE 'available' END
   WHERE stock_lot_id=lot.stock_lot_id;
  INSERT INTO sw_police.resource_stock_event(
   stock_lot_id,stock_item_id,movement_kind,quantity_delta,balance_after,effective_tick,
   actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(lot.stock_lot_id,lot.stock_item_id,CASE WHEN delta>0 THEN 'adjusted_in' ELSE 'adjusted_out' END,
   delta,take.counted_quantity,p_expected_tick,actor,p_decision_id,p_reason,p_source_ref||':LEDGER',stock_event_id);
 END IF;
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stocktake SET stocktake_state='reconciled',reconciled_tick=p_expected_tick,
  reconcile_source_ref=p_source_ref,reconcile_event_id=event_id WHERE stocktake_id=p_stocktake_id;
 INSERT INTO sw_police.resource_stocktake_event(
  stocktake_id,event_kind,effective_tick,system_quantity,counted_quantity,variance_quantity,
  actor_ref,decision_id,reason,evidence_ref,source_ref,source_event_id
 ) VALUES(p_stocktake_id,'reconciled',p_expected_tick,take.system_quantity,take.counted_quantity,
  take.variance_quantity,actor,p_decision_id,p_reason,take.evidence_ref,p_source_ref,event_id);
 RETURN event_id;
END
$reconcile_stocktake$;

CREATE VIEW sw_police.resource_stocktake_status AS
SELECT stocktake_id,stock_lot_id,stock_item_id,location_ref,system_quantity,
 counted_quantity,variance_quantity,stocktake_state,opened_tick,counted_tick,reconciled_tick,
 evidence_ref,actor_ref,decision_id
FROM sw_police.resource_stocktake;

ALTER TABLE sw_police.resource_stocktake OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_stocktake_event OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_stocktake_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_open_stocktake(uuid,uuid,text,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_record_stocktake_count(uuid,uuid,text,bigint,text,numeric,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_reconcile_stocktake(uuid,uuid,text,bigint,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.resource_stocktake,sw_police.resource_stocktake_event,sw_police.resource_stocktake_status
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_stocktake,sw_police.resource_stocktake_event,sw_police.resource_stocktake_status
 TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_stocktake_change(),
 sw_police.bp09_open_stocktake(uuid,uuid,text,bigint,text,text,text,text,text),
 sw_police.bp09_record_stocktake_count(uuid,uuid,text,bigint,text,numeric,text,text,text,text),
 sw_police.bp09_reconcile_stocktake(uuid,uuid,text,bigint,text,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_open_stocktake(uuid,uuid,text,bigint,text,text,text,text,text),
 sw_police.bp09_record_stocktake_count(uuid,uuid,text,bigint,text,numeric,text,text,text,text),
 sw_police.bp09_reconcile_stocktake(uuid,uuid,text,bigint,text,text,text,text)
 TO sw_game_command;
