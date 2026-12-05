-- BP09 controlled stock, consumables, lot expiry and reconciliation.
-- Proposal only: not applied to Neon and not acceptance-tested.
BEGIN;

CREATE TABLE sw_police.stock_item (
 stock_item_id text PRIMARY KEY,
 item_code text NOT NULL UNIQUE,
 item_name text NOT NULL,
 unit_of_measure text NOT NULL,
 lot_tracked boolean NOT NULL DEFAULT true,
 expiry_tracked boolean NOT NULL DEFAULT false,
 reorder_threshold numeric(14,3) NOT NULL DEFAULT 0 CHECK(reorder_threshold>=0),
 restricted_use boolean NOT NULL DEFAULT false,
 source_ref text NOT NULL UNIQUE,
 CHECK(NOT expiry_tracked OR lot_tracked)
);

CREATE TABLE sw_police.stock_lot (
 stock_lot_id text PRIMARY KEY,
 stock_item_id text NOT NULL REFERENCES sw_police.stock_item(stock_item_id),
 lot_reference text NOT NULL,
 location_ref text NOT NULL,
 quantity_on_hand numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_on_hand>=0),
 expiry_tick bigint,
 lot_state text NOT NULL DEFAULT 'available'
  CHECK(lot_state IN ('available','held','recalled','expired','depleted')),
 supplier_ref text,
 receipt_ref text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 UNIQUE(stock_item_id,lot_reference),
 CHECK(expiry_tick IS NULL OR expiry_tick>=0)
);
CREATE INDEX stock_lot_issue_idx
 ON sw_police.stock_lot(stock_item_id,lot_state,expiry_tick,stock_lot_id);

CREATE TABLE sw_police.stock_event (
 stock_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 stock_lot_id text NOT NULL REFERENCES sw_police.stock_lot(stock_lot_id),
 stock_item_id text NOT NULL REFERENCES sw_police.stock_item(stock_item_id),
 movement_kind text NOT NULL CHECK(movement_kind IN
  ('received','issued','adjusted_in','adjusted_out','held','released','recalled')),
 quantity_delta numeric(14,3) NOT NULL CHECK(quantity_delta<>0),
 balance_after numeric(14,3) NOT NULL CHECK(balance_after>=0),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX stock_event_history_idx
 ON sw_police.stock_event(stock_lot_id,effective_tick DESC,stock_event_id DESC);

CREATE FUNCTION sw_police.reject_stock_event_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
 RAISE EXCEPTION 'stock movement history is append-only';
END
$bp09$;
CREATE TRIGGER stock_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.stock_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_stock_event_mutation();

CREATE FUNCTION sw_police.record_stock_movement(
 p_stock_item_id text,p_lot_reference text,p_movement text,p_quantity numeric,
 p_location_ref text,p_expiry_tick bigint,p_supplier_ref text,
 p_actor_ref text,p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_stock$
DECLARE
 v_tick bigint; v_item sw_police.stock_item%ROWTYPE;
 v_lot sw_police.stock_lot%ROWTYPE; v_event sw_core.simulation_event%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_stock_event_id bigint;
 v_delta numeric(14,3); v_balance numeric(14,3); v_kind text;
 v_lot_id text; v_attributes jsonb; v_action text;
BEGIN
 IF length(btrim(coalesce(p_stock_item_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_lot_reference,''))) NOT BETWEEN 1 AND 160
 OR p_movement NOT IN ('receive','issue','adjust_in','adjust_out')
 OR p_quantity IS NULL OR p_quantity<=0
 OR length(btrim(coalesce(p_location_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock movement requires valid item, lot, quantity, location, actor, authority, reason and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_item FROM sw_police.stock_item
 WHERE stock_item_id=p_stock_item_id;
 IF v_item.expiry_tracked AND p_expiry_tick IS NULL AND p_movement='receive' THEN
  RAISE EXCEPTION 'expiry-tracked stock requires an expiry tick at receipt';
 END IF;
 IF p_expiry_tick IS NOT NULL AND p_expiry_tick<=v_tick AND p_movement='receive' THEN
  RAISE EXCEPTION 'already-expired stock cannot be received into available inventory';
 END IF;
 v_attributes:=jsonb_build_object('operation','bp09_stock_movement',
  'stock_item_id',p_stock_item_id,'lot_reference',p_lot_reference,
  'movement',p_movement,'quantity',p_quantity,'location_ref',p_location_ref,
  'expiry_tick',p_expiry_tick,'supplier_ref',p_supplier_ref,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_event FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:'||p_idempotency_key;
 IF FOUND THEN
  IF v_event.subject_kind<>'stock_item' OR v_event.subject_id<>p_stock_item_id
   OR v_event.source_ref<>p_source_ref OR v_event.attributes<>v_attributes THEN
   RAISE EXCEPTION 'stock movement idempotency conflict';
  END IF;
  RETURN v_event.event_id;
 END IF;
 v_action:=CASE p_movement WHEN 'receive' THEN 'resource.stock.receive'
  WHEN 'issue' THEN 'resource.stock.issue'
  ELSE 'resource.stock.adjust' END;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,v_action,
  'stock_item',p_stock_item_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit this stock movement';
 END IF;
 SELECT * INTO v_lot FROM sw_police.stock_lot
 WHERE stock_item_id=p_stock_item_id AND lot_reference=p_lot_reference
 FOR UPDATE;
 IF p_movement='receive' THEN
  IF FOUND THEN
   IF v_lot.location_ref<>p_location_ref OR v_lot.expiry_tick IS DISTINCT FROM p_expiry_tick
    OR v_lot.lot_state NOT IN ('available','depleted') THEN
    RAISE EXCEPTION 'existing lot identity, location or expiry conflicts with receipt';
   END IF;
   v_lot_id:=v_lot.stock_lot_id;
  ELSE
   v_lot_id:='SWPS-STOCK-LOT-'||substr(encode(digest(p_stock_item_id||':'||p_lot_reference,'sha256'),'hex'),1,32);
   INSERT INTO sw_police.stock_lot(stock_lot_id,stock_item_id,lot_reference,
    location_ref,quantity_on_hand,expiry_tick,lot_state,supplier_ref,receipt_ref,source_ref)
   VALUES(v_lot_id,p_stock_item_id,p_lot_reference,p_location_ref,0,p_expiry_tick,
    'available',p_supplier_ref,p_source_ref,p_source_ref);
   SELECT * INTO STRICT v_lot FROM sw_police.stock_lot WHERE stock_lot_id=v_lot_id FOR UPDATE;
  END IF;
  v_delta:=p_quantity; v_kind:='received';
 ELSIF NOT FOUND THEN
  RAISE EXCEPTION 'stock lot does not exist';
 ELSE
  IF v_lot.location_ref<>p_location_ref THEN
   RAISE EXCEPTION 'stock lot is held at a different location';
  END IF;
  IF v_lot.lot_state<>'available' THEN
   RAISE EXCEPTION 'held, recalled, expired or depleted stock cannot be issued or adjusted';
  END IF;
  IF v_lot.expiry_tick IS NOT NULL AND v_lot.expiry_tick<=v_tick THEN
   UPDATE sw_police.stock_lot SET lot_state='expired' WHERE stock_lot_id=v_lot.stock_lot_id;
   RAISE EXCEPTION 'expired stock cannot be issued or adjusted';
  END IF;
  IF p_movement='issue' THEN
   IF v_item.lot_tracked AND EXISTS(
    SELECT 1 FROM sw_police.stock_lot earlier
    WHERE earlier.stock_item_id=p_stock_item_id AND earlier.lot_state='available'
     AND earlier.quantity_on_hand>0 AND earlier.stock_lot_id<>v_lot.stock_lot_id
     AND (earlier.expiry_tick IS NULL OR earlier.expiry_tick>v_tick)
     AND (earlier.expiry_tick IS NULL AND v_lot.expiry_tick IS NOT NULL
       OR earlier.expiry_tick<v_lot.expiry_tick
       OR earlier.expiry_tick IS NOT DISTINCT FROM v_lot.expiry_tick
          AND earlier.stock_lot_id<v_lot.stock_lot_id)
   ) THEN RAISE EXCEPTION 'issue must follow first-expiring-first-out lot order'; END IF;
   v_delta:=-p_quantity; v_kind:='issued';
  ELSIF p_movement='adjust_in' THEN
   v_delta:=p_quantity; v_kind:='adjusted_in';
  ELSE
   v_delta:=-p_quantity; v_kind:='adjusted_out';
  END IF;
 END IF;
 v_balance:=coalesce(v_lot.quantity_on_hand,0)+v_delta;
 IF v_balance<0 THEN RAISE EXCEPTION 'stock movement would create a negative balance'; END IF;
 IF p_movement<>'receive' AND p_movement IN ('adjust_in','adjust_out')
  AND length(btrim(p_reason))<20 THEN
  RAISE EXCEPTION 'stock reconciliation adjustment requires a detailed variance reason';
 END IF;
 SELECT event_type_id INTO v_event_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_MOVEMENT_RECORDED';
 IF v_event_type IS NULL THEN
  INSERT INTO sw_core.event_type(event_code,description)
  VALUES('POLICE_STOCK_MOVEMENT_RECORDED','Police stock or consumable movement recorded')
  RETURNING event_type_id INTO v_event_type;
 END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  subject_id,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'stock_item',p_stock_item_id,
  p_source_ref,v_attributes,'BP09:STOCK:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.stock_lot SET quantity_on_hand=v_balance,
  lot_state=CASE WHEN v_balance=0 THEN 'depleted' ELSE 'available' END
 WHERE stock_lot_id=v_lot.stock_lot_id;
 INSERT INTO sw_police.stock_event(stock_lot_id,stock_item_id,movement_kind,
  quantity_delta,balance_after,effective_tick,actor_ref,decision_id,reason,
  source_ref,source_event_id)
 VALUES(v_lot.stock_lot_id,p_stock_item_id,v_kind,v_delta,v_balance,v_tick,
  p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id)
 RETURNING stock_event_id INTO v_stock_event_id;
 RETURN v_event_id;
END
$bp09_stock$;

CREATE VIEW sw_police.stock_inventory_status AS
SELECT i.stock_item_id,i.item_code,i.item_name,i.unit_of_measure,
 i.reorder_threshold,coalesce(sum(l.quantity_on_hand) FILTER
  (WHERE l.lot_state='available' AND (l.expiry_tick IS NULL OR l.expiry_tick>s.world_tick)),0) AS usable_quantity,
 coalesce(sum(l.quantity_on_hand) FILTER(WHERE l.lot_state='held'),0) AS held_quantity,
 coalesce(sum(l.quantity_on_hand) FILTER(WHERE l.lot_state='recalled'),0) AS recalled_quantity,
 coalesce(sum(l.quantity_on_hand) FILTER(WHERE l.expiry_tick IS NOT NULL
  AND l.expiry_tick<=s.world_tick),0) AS expired_quantity,
 (coalesce(sum(l.quantity_on_hand) FILTER
  (WHERE l.lot_state='available' AND (l.expiry_tick IS NULL OR l.expiry_tick>s.world_tick)),0)
  <=i.reorder_threshold) AS replenishment_due
FROM sw_police.stock_item i CROSS JOIN sw_runtime.state s
LEFT JOIN sw_police.stock_lot l ON l.stock_item_id=i.stock_item_id
WHERE s.singleton=1
GROUP BY i.stock_item_id,i.item_code,i.item_name,i.unit_of_measure,i.reorder_threshold,s.world_tick;

REVOKE ALL ON sw_police.stock_item,sw_police.stock_lot,sw_police.stock_event,
 sw_police.stock_inventory_status FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.stock_item,sw_police.stock_lot,sw_police.stock_event,
 sw_police.stock_inventory_status TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_stock_movement(
 text,text,text,numeric,text,bigint,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_stock_movement(
 text,text,text,numeric,text,bigint,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON VIEW sw_police.stock_inventory_status IS
 'Tick-aware stock projection. Only available, non-expired lots count as usable; shortages and held/recalled/expired quantities remain separately visible.';
COMMENT ON FUNCTION sw_police.record_stock_movement(
 text,text,text,numeric,text,bigint,text,text,text,text,text,text
) IS
 'BP30-authorised, BP37-timed, idempotent stock receipt, issue and reasoned reconciliation writer. Lot movements are append-recorded and balances cannot become negative.';

COMMIT;
