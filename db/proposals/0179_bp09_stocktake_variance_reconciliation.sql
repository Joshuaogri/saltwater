-- BP09 controlled stocktake counts and variance reconciliation.
-- Counts are immutable observations; only a separate BP30-authorised reconciliation
-- can change on-hand quantity through the canonical stock movement writer.
-- Proposal only: not applied to Neon and acceptance tests remain deferred.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_STOCKTAKE_COUNT_RECORDED','Police stocktake count recorded against a specific stock lot'),
 ('POLICE_STOCKTAKE_VARIANCE_RECONCILED','Police stocktake variance reconciled through the stock movement ledger')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.stocktake_count (
 stocktake_id text PRIMARY KEY,
 stock_lot_id text NOT NULL REFERENCES sw_police.stock_lot(stock_lot_id),
 stock_item_id text NOT NULL REFERENCES sw_police.stock_item(stock_item_id),
 location_ref text NOT NULL,
 expected_quantity numeric(14,3) NOT NULL CHECK(expected_quantity>=0),
 counted_quantity numeric(14,3) NOT NULL CHECK(counted_quantity>=0),
 variance_quantity numeric(14,3) GENERATED ALWAYS AS (counted_quantity-expected_quantity) STORED,
 counted_tick bigint NOT NULL CHECK(counted_tick>=0),
 counted_by_ref text NOT NULL,
 count_decision_id text NOT NULL,
 count_reason text NOT NULL CHECK(length(btrim(count_reason)) BETWEEN 10 AND 1000),
 count_source_ref text NOT NULL UNIQUE,
 count_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 reconciliation_state text NOT NULL DEFAULT 'pending'
  CHECK(reconciliation_state IN ('pending','no_variance','reconciled','superseded')),
 reconciliation_tick bigint,
 reconciliation_by_ref text,
 reconciliation_decision_id text,
 reconciliation_reason text,
 reconciliation_source_ref text UNIQUE,
 reconciliation_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK((reconciliation_state='pending' AND reconciliation_tick IS NULL
   AND reconciliation_by_ref IS NULL AND reconciliation_decision_id IS NULL
   AND reconciliation_reason IS NULL AND reconciliation_source_ref IS NULL
   AND reconciliation_event_id IS NULL)
  OR (reconciliation_state='no_variance' AND variance_quantity=0
   AND reconciliation_tick IS NOT NULL AND reconciliation_by_ref IS NOT NULL
   AND reconciliation_decision_id IS NOT NULL AND reconciliation_reason IS NOT NULL
   AND reconciliation_source_ref IS NOT NULL AND reconciliation_event_id IS NOT NULL)
  OR (reconciliation_state='reconciled' AND variance_quantity<>0
   AND reconciliation_tick IS NOT NULL AND reconciliation_by_ref IS NOT NULL
   AND reconciliation_decision_id IS NOT NULL AND reconciliation_reason IS NOT NULL
   AND reconciliation_source_ref IS NOT NULL AND reconciliation_event_id IS NOT NULL)
  OR reconciliation_state='superseded')
);
CREATE INDEX stocktake_lot_history_idx
 ON sw_police.stocktake_count(stock_lot_id,counted_tick DESC,stocktake_id);

CREATE FUNCTION sw_police.guard_stocktake_count_mutation()
RETURNS trigger LANGUAGE plpgsql AS $stocktake_guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'stocktake observations cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['reconciliation_state','reconciliation_tick',
   'reconciliation_by_ref','reconciliation_decision_id','reconciliation_reason',
   'reconciliation_source_ref','reconciliation_event_id'])
  IS DISTINCT FROM
  (to_jsonb(OLD)-ARRAY['reconciliation_state','reconciliation_tick',
   'reconciliation_by_ref','reconciliation_decision_id','reconciliation_reason',
   'reconciliation_source_ref','reconciliation_event_id']) THEN
  RAISE EXCEPTION 'stocktake observation facts are immutable';
 END IF;
 IF OLD.reconciliation_state<>'pending'
  OR NEW.reconciliation_state NOT IN ('no_variance','reconciled','superseded') THEN
  RAISE EXCEPTION 'stocktake reconciliation is already closed or transition invalid';
 END IF;
 RETURN NEW;
END
$stocktake_guard$;
CREATE TRIGGER stocktake_count_immutable
BEFORE UPDATE OR DELETE ON sw_police.stocktake_count
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_stocktake_count_mutation();

CREATE FUNCTION sw_police.record_stocktake_count(
 p_stocktake_id text,p_stock_lot_id text,p_counted_quantity numeric,
 p_actor_ref text,p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $record_stocktake$
DECLARE
 v_tick bigint; v_lot sw_police.stock_lot%ROWTYPE; v_type smallint;
 v_event bigint; v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_stocktake_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_stock_lot_id,''))) NOT BETWEEN 1 AND 160
 OR p_counted_quantity IS NULL OR p_counted_quantity<0
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stocktake requires lot, non-negative count, reason, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCKTAKE:COUNT:'||p_idempotency_key,9040));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_lot FROM sw_police.stock_lot
 WHERE stock_lot_id=p_stock_lot_id FOR UPDATE;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.count','stock_item',v_lot.stock_item_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit stocktake count';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_stocktake_count',
  'stocktake_id',p_stocktake_id,'stock_lot_id',p_stock_lot_id,
  'expected_quantity',v_lot.quantity_on_hand,'counted_quantity',p_counted_quantity,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCKTAKE:COUNT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref
   OR (v_prior.attributes-'expected_quantity')<>(v_attrs-'expected_quantity') THEN
   RAISE EXCEPTION 'stocktake count idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCKTAKE_COUNT_RECORDED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'stock_lot',NULL,p_stock_lot_id,
  p_source_ref,v_attrs,'BP09:STOCKTAKE:COUNT:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 INSERT INTO sw_police.stocktake_count(stocktake_id,stock_lot_id,stock_item_id,
  location_ref,expected_quantity,counted_quantity,counted_tick,counted_by_ref,
  count_decision_id,count_reason,count_source_ref,count_event_id)
 VALUES(p_stocktake_id,p_stock_lot_id,v_lot.stock_item_id,v_lot.location_ref,
  v_lot.quantity_on_hand,p_counted_quantity,v_tick,p_actor_ref,p_decision_id,
  p_reason,p_source_ref,v_event);
 RETURN v_event;
END
$record_stocktake$;

CREATE FUNCTION sw_police.reconcile_stocktake_variance(
 p_stocktake_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $reconcile_stocktake$
DECLARE
 v_tick bigint; v_count sw_police.stocktake_count%ROWTYPE;
 v_lot sw_police.stock_lot%ROWTYPE; v_type smallint; v_event bigint;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb;
 v_movement text; v_quantity numeric(14,3);
BEGIN
 IF length(btrim(coalesce(p_stocktake_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 20 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stocktake reconciliation requires count, detailed reason, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCKTAKE:RECONCILE:'||p_idempotency_key,9041));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_count FROM sw_police.stocktake_count
 WHERE stocktake_id=p_stocktake_id FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_stocktake_reconcile',
  'stocktake_id',p_stocktake_id,'variance_quantity',v_count.variance_quantity,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCKTAKE:RECONCILE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stocktake reconciliation idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 IF v_count.reconciliation_state<>'pending' THEN
  RAISE EXCEPTION 'stocktake count is already reconciled or superseded';
 END IF;
 SELECT * INTO STRICT v_lot FROM sw_police.stock_lot
 WHERE stock_lot_id=v_count.stock_lot_id FOR UPDATE;
 IF v_lot.quantity_on_hand<>v_count.expected_quantity
  OR v_lot.location_ref<>v_count.location_ref THEN
  RAISE EXCEPTION 'stock changed after count; record a fresh count before reconciliation';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.adjust','stock_item',v_count.stock_item_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit stocktake variance adjustment';
 END IF;
 IF v_count.variance_quantity=0 THEN
  SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
  WHERE event_code='POLICE_STOCKTAKE_VARIANCE_RECONCILED';
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
   subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
  VALUES(v_type,transaction_timestamp(),v_tick,'stocktake',NULL,p_stocktake_id,
   p_source_ref,v_attrs,'BP09:STOCKTAKE:RECONCILE:'||p_idempotency_key)
  RETURNING event_id INTO v_event;
  UPDATE sw_police.stocktake_count SET reconciliation_state='no_variance',
   reconciliation_tick=v_tick,reconciliation_by_ref=p_actor_ref,
   reconciliation_decision_id=p_decision_id,reconciliation_reason=p_reason,
   reconciliation_source_ref=p_source_ref,reconciliation_event_id=v_event
  WHERE stocktake_id=p_stocktake_id;
  RETURN v_event;
 END IF;
 v_movement:=CASE WHEN v_count.variance_quantity>0 THEN 'adjust_in' ELSE 'adjust_out' END;
 v_quantity:=abs(v_count.variance_quantity);
 v_event:=sw_police.record_stock_movement(
  v_count.stock_item_id,v_lot.lot_reference,v_movement,v_quantity,
  v_lot.location_ref,v_lot.expiry_tick,v_lot.supplier_ref,p_actor_ref,
  p_decision_id,'Stocktake '||p_stocktake_id||': '||p_reason,
  p_source_ref||':MOVEMENT','STKTAKE-'||md5(p_idempotency_key));
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCKTAKE_VARIANCE_RECONCILED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'stocktake',NULL,p_stocktake_id,
  p_source_ref,v_attrs,'BP09:STOCKTAKE:RECONCILE:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 UPDATE sw_police.stocktake_count SET reconciliation_state='reconciled',
  reconciliation_tick=v_tick,reconciliation_by_ref=p_actor_ref,
  reconciliation_decision_id=p_decision_id,reconciliation_reason=p_reason,
  reconciliation_source_ref=p_source_ref,reconciliation_event_id=v_event
 WHERE stocktake_id=p_stocktake_id;
 RETURN v_event;
END
$reconcile_stocktake$;

REVOKE ALL ON sw_police.stocktake_count FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.stocktake_count TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_stocktake_count(text,text,numeric,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_stocktake_count(text,text,numeric,text,text,text,text,text)
 TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.reconcile_stocktake_variance(text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.reconcile_stocktake_variance(text,text,text,text,text,text)
 TO sw_game_command;

COMMENT ON TABLE sw_police.stocktake_count IS
 'Immutable physical count observation and separately authorised variance reconciliation. Counts never silently overwrite inventory balances.';

COMMIT;
