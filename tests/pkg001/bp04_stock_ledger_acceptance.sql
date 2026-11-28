\\set ON_ERROR_STOP on
BEGIN;
INSERT INTO sw_property.stock_item(stock_item_id,owner_business_id,sku,item_name,quantity_unit,inventory_tracking_enabled,source_dataset) VALUES
('SWST-TRACKED','NPC-BUSINESS-001','GEN-001','General supplies','units',true,'bp04_stock_ledger_acceptance'),
('SWST-UNTRACKED','NPC-BUSINESS-002','GEN-002','Untracked service','units',false,'bp04_stock_ledger_acceptance');
INSERT INTO sw_property.stock_movement(stock_item_id,movement_type,quantity_delta,effective_tick,recorded_tick,actor_ref,reason,source_ref,causal_event_ref,idempotency_key) VALUES
('SWST-TRACKED','receipt',100,1,1,'npc:warehouse-clerk','Supplier delivery','supplier-delivery:001','purchase-order:001','movement:001'),
('SWST-TRACKED','issue',-30,2,2,'npc:store-manager','Business consumption','internal-issue:001','work-order:001','movement:002'),
('SWST-TRACKED','adjustment',-5,3,3,'npc:stock-controller','Damaged stock write-down','stocktake:001','inspection:001','movement:003');
DO $bp04$
DECLARE v_qty numeric(18,3);
BEGIN
 SELECT quantity_on_hand INTO v_qty FROM sw_property.stock_on_hand WHERE stock_item_id='SWST-TRACKED';
 IF v_qty<>65 THEN RAISE EXCEPTION 'stock ledger reconciliation expected 65, received %',v_qty; END IF;
 IF (SELECT count(*) FROM sw_property.stock_movement WHERE stock_item_id='SWST-TRACKED')<>3 THEN RAISE EXCEPTION 'stock movement count does not reconcile'; END IF;
 BEGIN
  INSERT INTO sw_property.stock_movement(stock_item_id,movement_type,quantity_delta,effective_tick,recorded_tick,actor_ref,reason,source_ref,idempotency_key)
  VALUES('SWST-UNTRACKED','receipt',10,4,4,'npc:clerk','Untracked receipt','supplier:002','movement:004');
  RAISE EXCEPTION 'untracked stock item accepted a movement';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='untracked stock item accepted a movement' THEN RAISE; END IF;
  IF SQLERRM NOT LIKE '%inventory-tracked%' THEN RAISE; END IF;
 END;
 BEGIN
  UPDATE sw_property.stock_movement SET reason='rewritten' WHERE idempotency_key='movement:001';
  RAISE EXCEPTION 'stock ledger allowed mutation';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='stock ledger allowed mutation' THEN RAISE; END IF;
  IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
 END;
END $bp04$;
ROLLBACK;
SELECT 'BP04 stock movement ledger and reconciliation acceptance passed' AS result;
