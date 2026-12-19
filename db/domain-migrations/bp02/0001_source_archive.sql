-- BP02-owned migration stream, anchored to the live 0004 geography foundation.
-- sw_geo.source_archive is owned by global migration 0004; do not recreate it here.
BEGIN;
CREATE SCHEMA IF NOT EXISTS sw_geo;
DO $preflight$
BEGIN
  IF to_regclass('sw_geo.source_archive') IS NULL
     OR to_regclass('sw_geo.entity') IS NULL
     OR to_regclass('sw_geo.network_node') IS NULL
     OR to_regclass('sw_geo.network_segment') IS NULL
     OR to_regclass('sw_geo.bp02_parcel') IS NULL
     OR to_regclass('sw_geo.bp02_address') IS NULL THEN
    RAISE EXCEPTION 'BP02 migration requires the existing global 0004 geography foundation';
  END IF;
END
$preflight$;
CREATE TABLE sw_geo.bp02_schema_migration (
  version integer PRIMARY KEY CHECK (version > 0),
  migration_name text NOT NULL UNIQUE,
  checksum_sha256 char(64) NOT NULL CHECK (checksum_sha256 ~ '^[0-9a-f]{64}$'),
  applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
REVOKE ALL ON sw_geo.bp02_schema_migration FROM PUBLIC;
COMMIT;
