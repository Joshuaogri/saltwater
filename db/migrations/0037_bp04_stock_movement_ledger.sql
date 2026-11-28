BEGIN;
CREATE TABLE sw_property.stock_item (
 stock_item_id text PRIMARY KEY, owner_business_id text NOT NULL, sku text NOT NULL,
 item_name text NOT NULL, quantity_unit text NOT NULL,
 inventory_tracking_enabled boolean NOT NULL DEFAULT true, source_dataset text NOT NULL,
 UNIQUE(owner_business_id,sku),
 CHECK(length(trim(owner_business_id)) BETWEEN 1 AND 200),
 CHECK(length(trim(sku)) BETWEEN 1 AND 100),
 CHECK(length(trim(item_name)) BETWEEN 1 AND 200),
 CHECK(length(trim(quantity_unit)) BETWEEN 1 AND 40)
);
CREATE TABLE sw_property.stock_movement (
 movement_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 stock_item_id text NOT NULL REFERENCES sw_property.stock_item(stock_item_id) DEFERRABLE INITIALLY DEFERRED,
 movement_type text NOT NULL CHECK(movement_type IN ('receipt','issue','return','adjustment','transfer_in','transfer_out','write_off')),
 quantity_delta numeric(18,3) NOT NULL CHECK(quantity_delta<>0),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0), recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
 actor_ref text NOT NULL CHECK(length(trim(actor_ref)) BETWEEN 1 AND 200),
 reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 500),
 source_ref text NOT NULL CHECK(length(trim(source_ref)) BETWEEN 1 AND 200),
 causal_event_ref text, idempotency_key text NOT NULL CHECK(length(trim(idempotency_key)) BETWEEN 1 AND 128),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
 UNIQUE(stock_item_id,idempotency_key)
);
CREATE INDEX stock_movement_item_tick_idx ON sw_property.stock_movement(stock_item_id,effective_tick,movement_id);
CREATE FUNCTION sw_property.guard_stock_movement() RETURNS trigger LANGUAGE plpgsql AS $bp04$
DECLARE v_enabled boolean;
BEGIN
 SELECT inventory_tracking_enabled INTO v_enabled FROM sw_property.stock_item WHERE stock_item_id=NEW.stock_item_id;
 IF NOT FOUND OR NOT v_enabled THEN RAISE EXCEPTION 'stock movements require an existing inventory-tracked item'; END IF;
 RETURN NEW;
END $bp04$;
CREATE TRIGGER stock_movement_tracking_guard BEFORE INSERT ON sw_property.stock_movement
 FOR EACH ROW EXECUTE FUNCTION sw_property.guard_stock_movement();
CREATE FUNCTION sw_property.reject_stock_movement_mutation() RETURNS trigger LANGUAGE plpgsql AS $bp04$
BEGIN RAISE EXCEPTION 'stock movement ledger is append-only'; END $bp04$;
CREATE TRIGGER stock_movement_immutable BEFORE UPDATE OR DELETE ON sw_property.stock_movement
 FOR EACH ROW EXECUTE FUNCTION sw_property.reject_stock_movement_mutation();
CREATE VIEW sw_property.stock_on_hand AS
 SELECT i.stock_item_id,i.owner_business_id,i.sku,i.item_name,i.quantity_unit,i.inventory_tracking_enabled,
 CASE WHEN i.inventory_tracking_enabled THEN COALESCE(sum(m.quantity_delta),0)::numeric(18,3) ELSE NULL::numeric(18,3) END quantity_on_hand
 FROM sw_property.stock_item i LEFT JOIN sw_property.stock_movement m USING(stock_item_id)
 GROUP BY i.stock_item_id,i.owner_business_id,i.sku,i.item_name,i.quantity_unit,i.inventory_tracking_enabled;
REVOKE ALL ON FUNCTION sw_property.guard_stock_movement() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_property.reject_stock_movement_mutation() FROM PUBLIC;
COMMIT;
