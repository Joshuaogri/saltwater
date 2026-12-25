-- BP09 controlled stock, consumables, lot expiry and reconciliation.
-- All quantities are event-backed; stock balances cannot become negative.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 stock requires the authorized resource writer foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_stock_item (
  stock_item_id text PRIMARY KEY,
  item_code text NOT NULL UNIQUE,
  item_name text NOT NULL,
  unit_of_measure text NOT NULL,
  lot_tracked boolean NOT NULL DEFAULT true,
  expiry_tracked boolean NOT NULL DEFAULT false,
  reorder_threshold numeric(14,3) NOT NULL DEFAULT 0 CHECK(reorder_threshold>=0),
  restricted_use boolean NOT NULL DEFAULT false,
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(NOT expiry_tracked OR lot_tracked)
);
CREATE TABLE sw_police.resource_stock_lot (
  stock_lot_id text PRIMARY KEY,
  stock_item_id text NOT NULL REFERENCES sw_police.resource_stock_item(stock_item_id) ON DELETE RESTRICT,
  lot_reference text NOT NULL,
  location_ref text NOT NULL,
  quantity_on_hand numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_on_hand>=0),
  expiry_tick bigint,
  lot_state text NOT NULL DEFAULT 'available'
    CHECK(lot_state IN ('available','held','recalled','expired','depleted')),
  supplier_ref text,
  receipt_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(stock_item_id,lot_reference),
  CHECK(expiry_tick IS NULL OR expiry_tick>=0)
);
CREATE INDEX resource_stock_lot_issue_idx
  ON sw_police.resource_stock_lot(stock_item_id,lot_state,expiry_tick,stock_lot_id);

CREATE TABLE sw_police.resource_stock_event (
  stock_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  stock_lot_id text NOT NULL REFERENCES sw_police.resource_stock_lot(stock_lot_id) ON DELETE RESTRICT,
  stock_item_id text NOT NULL REFERENCES sw_police.resource_stock_item(stock_item_id) ON DELETE RESTRICT,
  movement_kind text NOT NULL CHECK(movement_kind IN
    ('received','issued','adjusted_in','adjusted_out')),
  quantity_delta numeric(14,3) NOT NULL CHECK(quantity_delta<>0),
  balance_after numeric(14,3) NOT NULL CHECK(balance_after>=0),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_stock_event_history_idx
  ON sw_police.resource_stock_event(stock_lot_id,effective_tick DESC,stock_event_id DESC);

CREATE FUNCTION sw_police.guard_resource_stock_lot_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 stock balances require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 stock lots cannot be deleted'; END IF;
  IF (OLD.stock_lot_id,OLD.stock_item_id,OLD.lot_reference,OLD.location_ref,
      OLD.expiry_tick,OLD.supplier_ref,OLD.receipt_ref,OLD.source_ref)
     IS DISTINCT FROM
     (NEW.stock_lot_id,NEW.stock_item_id,NEW.lot_reference,NEW.location_ref,
      NEW.expiry_tick,NEW.supplier_ref,NEW.receipt_ref,NEW.source_ref) THEN
    RAISE EXCEPTION 'BP09 stock lot identity, location and receipt facts are immutable';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_stock_item_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_stock_item
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_item_no_truncate
BEFORE TRUNCATE ON sw_police.resource_stock_item
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_lot_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_stock_lot
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_stock_lot_change();
CREATE TRIGGER resource_stock_lot_no_truncate
BEFORE TRUNCATE ON sw_police.resource_stock_lot
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_stock_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_stock_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_STOCK_ITEM_REGISTERED','Police stock item or consumable registered'),
 ('RESOURCE_STOCK_MOVEMENT_RECORDED','Police stock receipt, issue or adjustment recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_register_stock_item(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_stock_item_id text,p_item_code text,p_item_name text,p_unit_of_measure text,
  p_lot_tracked boolean,p_expiry_tracked boolean,p_reorder_threshold numeric,
  p_restricted_use boolean,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_stock_item$
DECLARE actor text; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_stock_item',p_stock_item_id,p_expected_tick);
  IF p_stock_item_id IS NULL OR length(btrim(p_stock_item_id)) NOT BETWEEN 1 AND 160
     OR p_item_code IS NULL OR length(btrim(p_item_code)) NOT BETWEEN 1 AND 80
     OR p_item_name IS NULL OR length(btrim(p_item_name)) NOT BETWEEN 1 AND 200
     OR p_unit_of_measure IS NULL OR length(btrim(p_unit_of_measure)) NOT BETWEEN 1 AND 40
     OR p_lot_tracked IS NULL OR p_expiry_tracked IS NULL OR p_restricted_use IS NULL
     OR p_reorder_threshold IS NULL OR p_reorder_threshold<0
     OR (p_expiry_tracked AND NOT p_lot_tracked) THEN
    RAISE EXCEPTION 'BP09 stock item has invalid identity, unit, tracking or reorder controls';
  END IF;
  attrs:=jsonb_build_object('operation','stock_item_register','stock_item_id',p_stock_item_id,
    'item_code',p_item_code,'item_name',p_item_name,'unit_of_measure',p_unit_of_measure,
    'lot_tracked',p_lot_tracked,'expiry_tracked',p_expiry_tracked,
    'reorder_threshold',p_reorder_threshold,'restricted_use',p_restricted_use,
    'decision_id',p_decision_id);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'stock_item_id'=p_stock_item_id
        AND e.attributes->>'item_code'=p_item_code AND e.attributes->>'item_name'=p_item_name
        AND e.attributes->>'unit_of_measure'=p_unit_of_measure
        AND e.attributes->>'lot_tracked'=p_lot_tracked::text
        AND e.attributes->>'expiry_tracked'=p_expiry_tracked::text
        AND e.attributes->>'reorder_threshold'=p_reorder_threshold::text
        AND e.attributes->>'restricted_use'=p_restricted_use::text
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock item idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.resource_stock_item WHERE stock_item_id=p_stock_item_id
    OR item_code=p_item_code) THEN
    RAISE EXCEPTION 'stock item ID or code already exists; replay the original idempotency key';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_STOCK_ITEM_REGISTERED',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_stock_item(
    stock_item_id,item_code,item_name,unit_of_measure,lot_tracked,expiry_tracked,
    reorder_threshold,restricted_use,source_ref
  ) VALUES(p_stock_item_id,p_item_code,p_item_name,p_unit_of_measure,p_lot_tracked,
    p_expiry_tracked,p_reorder_threshold,p_restricted_use,p_source_ref);
  RETURN event_id;
END
$bp09_stock_item$;

CREATE FUNCTION sw_police.bp09_record_stock_movement(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_stock_item_id text,p_lot_reference text,p_movement text,p_quantity numeric,
  p_location_ref text,p_expiry_tick bigint,p_supplier_ref text,p_reason text,
  p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_stock_movement$
DECLARE actor text; item sw_police.resource_stock_item%ROWTYPE; lot sw_police.resource_stock_lot%ROWTYPE;
  event_id bigint; lot_id text; delta numeric(14,3); balance numeric(14,3);
  movement_kind text; attrs jsonb; first_lot text;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_stock_item',p_stock_item_id,p_expected_tick);
  IF p_lot_reference IS NULL OR length(btrim(p_lot_reference)) NOT BETWEEN 1 AND 160
     OR p_movement IS NULL OR p_movement NOT IN ('receive','issue','adjust_in','adjust_out')
     OR p_quantity IS NULL OR p_quantity<=0
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 stock movement requires a lot, positive quantity, location and reason';
  END IF;
  SELECT * INTO STRICT item FROM sw_police.resource_stock_item WHERE stock_item_id=p_stock_item_id;
  IF NOT item.expiry_tracked AND p_expiry_tick IS NOT NULL THEN
    RAISE EXCEPTION 'non-expiry-tracked stock cannot receive an expiry tick';
  END IF;
  IF p_movement<>'receive' AND (p_expiry_tick IS NOT NULL OR p_supplier_ref IS NOT NULL) THEN
    RAISE EXCEPTION 'supplier and expiry details are only accepted for stock receipts';
  END IF;
  IF item.expiry_tracked AND p_movement='receive'
     AND (p_expiry_tick IS NULL OR p_expiry_tick<=p_expected_tick) THEN
    RAISE EXCEPTION 'expiry-tracked stock requires a future expiry tick at receipt';
  END IF;
  IF p_movement='receive' AND p_supplier_ref IS NULL THEN
    RAISE EXCEPTION 'stock receipt requires a supplier reference';
  END IF;
  attrs:=jsonb_build_object('operation','stock_movement','stock_item_id',p_stock_item_id,
    'lot_reference',p_lot_reference,'movement',p_movement,'quantity',p_quantity,
    'location_ref',p_location_ref,'expiry_tick',p_expiry_tick,'supplier_ref',p_supplier_ref,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'stock_item_id'=p_stock_item_id
        AND e.attributes->>'lot_reference'=p_lot_reference AND e.attributes->>'movement'=p_movement
        AND e.attributes->>'quantity'=p_quantity::text AND e.attributes->>'location_ref'=p_location_ref
        AND e.attributes->>'expiry_tick' IS NOT DISTINCT FROM p_expiry_tick::text
        AND e.attributes->>'supplier_ref' IS NOT DISTINCT FROM p_supplier_ref
        AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock movement idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO lot FROM sw_police.resource_stock_lot
    WHERE stock_item_id=p_stock_item_id AND lot_reference=p_lot_reference FOR UPDATE;
  IF p_movement='receive' THEN
    IF FOUND THEN
      IF lot.location_ref<>p_location_ref OR lot.expiry_tick IS DISTINCT FROM p_expiry_tick
         OR lot.supplier_ref IS DISTINCT FROM p_supplier_ref
         OR lot.lot_state NOT IN ('available','depleted') THEN
        RAISE EXCEPTION 'stock lot identity, location or expiry conflicts with receipt';
      END IF;
      lot_id:=lot.stock_lot_id;
    ELSE
      lot_id:='SWPS-STOCK-LOT-'||md5(p_stock_item_id||':'||p_lot_reference);
      INSERT INTO sw_police.resource_stock_lot(
        stock_lot_id,stock_item_id,lot_reference,location_ref,quantity_on_hand,
        expiry_tick,lot_state,supplier_ref,receipt_ref,source_ref
      ) VALUES(lot_id,p_stock_item_id,p_lot_reference,p_location_ref,0,p_expiry_tick,
        'available',p_supplier_ref,p_source_ref,p_source_ref);
      SELECT * INTO STRICT lot FROM sw_police.resource_stock_lot WHERE stock_lot_id=lot_id FOR UPDATE;
    END IF;
    delta:=p_quantity; movement_kind:='received';
  ELSE
    IF NOT FOUND THEN RAISE EXCEPTION 'stock lot does not exist'; END IF;
    IF lot.location_ref<>p_location_ref THEN RAISE EXCEPTION 'stock lot is held at another location'; END IF;
    IF lot.lot_state<>'available' THEN RAISE EXCEPTION 'held, recalled, expired or depleted stock cannot be issued or adjusted'; END IF;
    IF lot.expiry_tick IS NOT NULL AND lot.expiry_tick<=p_expected_tick THEN
      RAISE EXCEPTION 'expired stock cannot be issued or adjusted';
    END IF;
    IF p_movement='issue' THEN
      IF item.lot_tracked THEN
        SELECT stock_lot_id INTO first_lot FROM sw_police.resource_stock_lot
        WHERE stock_item_id=p_stock_item_id AND lot_state='available'
          AND quantity_on_hand>0 AND (expiry_tick IS NULL OR expiry_tick>p_expected_tick)
        ORDER BY expiry_tick NULLS LAST,stock_lot_id LIMIT 1;
        IF first_lot IS DISTINCT FROM lot.stock_lot_id THEN
          RAISE EXCEPTION 'stock issue must follow first-expiring-first-out lot order';
        END IF;
      END IF;
      delta:=-p_quantity; movement_kind:='issued';
    ELSIF p_movement='adjust_in' THEN
      delta:=p_quantity; movement_kind:='adjusted_in';
    ELSE
      delta:=-p_quantity; movement_kind:='adjusted_out';
    END IF;
  END IF;
  balance:=lot.quantity_on_hand+delta;
  IF balance<0 THEN RAISE EXCEPTION 'stock movement would create a negative balance'; END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_STOCK_MOVEMENT_RECORDED',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs||jsonb_build_object('stock_lot_id',lot.stock_lot_id,
    'balance_after',balance,'movement_kind',movement_kind));
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_stock_lot SET quantity_on_hand=balance,
    lot_state=CASE WHEN balance=0 THEN 'depleted' ELSE 'available' END
    WHERE stock_lot_id=lot.stock_lot_id;
  INSERT INTO sw_police.resource_stock_event(
    stock_lot_id,stock_item_id,movement_kind,quantity_delta,balance_after,effective_tick,
    actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(lot.stock_lot_id,p_stock_item_id,movement_kind,delta,balance,p_expected_tick,
    actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_stock_movement$;

CREATE VIEW sw_police.resource_stock_balance AS
SELECT i.stock_item_id,i.item_code,i.item_name,i.unit_of_measure,i.reorder_threshold,
  l.location_ref,
  sum(l.quantity_on_hand) FILTER(WHERE l.lot_state='available'
    AND (l.expiry_tick IS NULL OR l.expiry_tick>s.world_tick)) AS available_quantity,
  sum(l.quantity_on_hand) AS physical_quantity,
  i.restricted_use,
  (sum(l.quantity_on_hand) FILTER(WHERE l.lot_state='available'
    AND (l.expiry_tick IS NULL OR l.expiry_tick>s.world_tick))<i.reorder_threshold) AS below_reorder_threshold
FROM sw_police.resource_stock_item i
JOIN sw_police.resource_stock_lot l ON l.stock_item_id=i.stock_item_id
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1
GROUP BY i.stock_item_id,i.item_code,i.item_name,i.unit_of_measure,i.reorder_threshold,
  l.location_ref,i.restricted_use;

REVOKE ALL ON sw_police.resource_stock_item,sw_police.resource_stock_lot,
  sw_police.resource_stock_event,sw_police.resource_stock_balance
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_stock_item,sw_police.resource_stock_lot,
  sw_police.resource_stock_event,sw_police.resource_stock_balance
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_stock_lot_change() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_register_stock_item(uuid,uuid,text,bigint,text,text,text,text,boolean,boolean,numeric,boolean,text,text),
  sw_police.bp09_record_stock_movement(uuid,uuid,text,bigint,text,text,text,numeric,text,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_register_stock_item(uuid,uuid,text,bigint,text,text,text,text,boolean,boolean,numeric,boolean,text,text),
  sw_police.bp09_record_stock_movement(uuid,uuid,text,bigint,text,text,text,numeric,text,bigint,text,text,text,text)
  TO sw_game_command;
