-- BP09 fresh-schema foundation: police resource catalogue, inventory and readiness projections.
-- No catalogue rows, assets, allocations, people, properties or facilities are seeded.
-- The migration runner owns the transaction and checksum ledger.
DO $preflight$
BEGIN
  IF to_regnamespace('sw_police') IS NULL
     OR to_regclass('sw_police.unit_profile') IS NULL
     OR to_regclass('sw_police.unit_resource_readiness') IS NULL THEN
    RAISE EXCEPTION 'BP09 0001 requires the BP05/BP08 police schema, unit profiles and BP08 attestation table';
  END IF;
  IF (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness'::regclass)<>'r' THEN
    RAISE EXCEPTION 'BP09 must preserve the BP08-owned unit_resource_readiness attestation table';
  END IF;
  IF to_regclass('sw_police.resource_category') IS NOT NULL
     OR to_regclass('sw_police.resource_model') IS NOT NULL
     OR to_regclass('sw_police.resource_asset') IS NOT NULL
     OR to_regclass('sw_police.resource_allocation') IS NOT NULL THEN
    RAISE EXCEPTION 'BP09 0001 refuses partially installed resource catalogue objects; reconcile before migration';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_category (
  category_code text PRIMARY KEY CHECK (category_code ~ '^[A-Z][A-Z0-9_]{1,39}$'),
  category_name text NOT NULL CHECK (length(btrim(category_name)) BETWEEN 2 AND 120),
  description text NOT NULL CHECK (length(btrim(description)) BETWEEN 2 AND 1000),
  active boolean NOT NULL DEFAULT true,
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE TABLE sw_police.resource_model (
  resource_model_id text PRIMARY KEY CHECK (resource_model_id ~ '^[A-Z0-9][A-Z0-9._:-]{1,79}$'),
  category_code text NOT NULL REFERENCES sw_police.resource_category(category_code),
  model_name text NOT NULL CHECK (length(btrim(model_name)) BETWEEN 2 AND 160),
  description text NOT NULL CHECK (length(btrim(description)) BETWEEN 2 AND 2000),
  serialized boolean NOT NULL,
  active boolean NOT NULL DEFAULT true,
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_model_category_active_idx ON sw_police.resource_model(category_code,active,model_name);

CREATE TABLE sw_police.unit_resource_requirement (
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  resource_model_id text NOT NULL REFERENCES sw_police.resource_model(resource_model_id),
  minimum_quantity integer NOT NULL CHECK (minimum_quantity>=0),
  required_for_dispatch boolean NOT NULL DEFAULT true,
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY(unit_id,resource_model_id)
);
CREATE INDEX unit_resource_requirement_dispatch_idx ON sw_police.unit_resource_requirement(unit_id,required_for_dispatch);

CREATE TABLE sw_police.resource_asset (
  asset_id text PRIMARY KEY CHECK (asset_id ~ '^[A-Z0-9][A-Z0-9._:-]{1,99}$'),
  resource_model_id text NOT NULL REFERENCES sw_police.resource_model(resource_model_id),
  lifecycle_state text NOT NULL CHECK (lifecycle_state IN ('registered','allocated','issued','maintenance','quarantined','written_off','disposed')),
  serviceability_state text NOT NULL CHECK (serviceability_state IN ('unknown','serviceable','unserviceable')),
  location_ref text NOT NULL CHECK (length(btrim(location_ref)) BETWEEN 1 AND 240),
  source_ref text NOT NULL UNIQUE,
  created_tick bigint NOT NULL CHECK (created_tick>=0),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_model_state_idx ON sw_police.resource_asset(resource_model_id,lifecycle_state,serviceability_state);

CREATE TABLE sw_police.resource_allocation (
  resource_allocation_id uuid PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  status text NOT NULL CHECK (status IN ('active','released')),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick>=0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CONSTRAINT resource_allocation_effective_ck CHECK (effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick),
  CONSTRAINT resource_allocation_state_tick_ck CHECK ((status='active' AND effective_to_tick IS NULL) OR (status='released' AND effective_to_tick IS NOT NULL))
);
CREATE UNIQUE INDEX resource_allocation_one_active_asset_uq ON sw_police.resource_allocation(asset_id) WHERE status='active' AND effective_to_tick IS NULL;
CREATE INDEX resource_allocation_unit_active_idx ON sw_police.resource_allocation(unit_id,status,effective_to_tick,asset_id);

ALTER TABLE sw_police.resource_category OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_model OWNER TO sw_police_owner;
ALTER TABLE sw_police.unit_resource_requirement OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_asset OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_allocation OWNER TO sw_police_owner;

CREATE VIEW sw_police.unit_resource_inventory AS
SELECT req.unit_id,req.resource_model_id,model.model_name,req.minimum_quantity,
  count(asset.asset_id) FILTER (WHERE allocation.status='active' AND allocation.effective_to_tick IS NULL AND asset.lifecycle_state='allocated')::integer AS allocated_quantity,
  count(asset.asset_id) FILTER (WHERE allocation.status='active' AND allocation.effective_to_tick IS NULL AND asset.lifecycle_state='allocated' AND asset.serviceability_state='serviceable')::integer AS serviceable_quantity
FROM sw_police.unit_resource_requirement req
JOIN sw_police.resource_model model ON model.resource_model_id=req.resource_model_id
LEFT JOIN sw_police.resource_allocation allocation ON allocation.unit_id=req.unit_id AND allocation.status='active' AND allocation.effective_to_tick IS NULL
LEFT JOIN sw_police.resource_asset asset ON asset.asset_id=allocation.asset_id AND asset.resource_model_id=req.resource_model_id
GROUP BY req.unit_id,req.resource_model_id,model.model_name,req.minimum_quantity;
ALTER VIEW sw_police.unit_resource_inventory OWNER TO sw_police_owner;

-- BP08 owns unit_resource_readiness as an attestation table; BP09 owns this derived projection.
CREATE VIEW sw_police.unit_resource_readiness_projection AS
SELECT unit.unit_id,
  COALESCE(bool_and(COALESCE(inventory.serviceable_quantity,0)>=requirement.minimum_quantity) FILTER (WHERE requirement.required_for_dispatch),false) AS resources_ready,
  count(requirement.resource_model_id) FILTER (WHERE requirement.required_for_dispatch)::integer AS requirement_count,
  count(requirement.resource_model_id) FILTER (WHERE requirement.required_for_dispatch AND COALESCE(inventory.serviceable_quantity,0)>=requirement.minimum_quantity)::integer AS satisfied_requirements
FROM sw_police.unit_profile unit
LEFT JOIN sw_police.unit_resource_requirement requirement ON requirement.unit_id=unit.unit_id
LEFT JOIN sw_police.unit_resource_inventory inventory ON inventory.unit_id=requirement.unit_id AND inventory.resource_model_id=requirement.resource_model_id
GROUP BY unit.unit_id;
ALTER VIEW sw_police.unit_resource_readiness_projection OWNER TO sw_police_owner;

REVOKE ALL ON sw_police.resource_category,sw_police.resource_model,sw_police.unit_resource_requirement,sw_police.resource_asset,sw_police.resource_allocation FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON sw_police.unit_resource_inventory,sw_police.unit_resource_readiness_projection FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_police TO sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.unit_resource_inventory,sw_police.unit_resource_readiness_projection TO sw_game_command,sw_game_readonly;

DO $verify$
BEGIN
  IF (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness'::regclass)<>'r'
     OR (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness_projection'::regclass)<>'v'
     OR NOT has_table_privilege('sw_game_command','sw_police.unit_resource_inventory','SELECT')
     OR NOT has_table_privilege('sw_game_readonly','sw_police.unit_resource_readiness_projection','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.resource_allocation','UPDATE') THEN
    RAISE EXCEPTION 'BP09 0001 object ownership or least-privilege verification failed';
  END IF;
END
$verify$;
