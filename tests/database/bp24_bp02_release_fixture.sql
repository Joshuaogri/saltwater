-- Minimal BP02-owned release catalogue required by BP03 migration 0010.
-- This is a disposable fixture only; no production BP02 data is copied or modified.
BEGIN;
DO $role$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='neondb_owner') THEN
    CREATE ROLE neondb_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE INHERIT NOREPLICATION NOBYPASSRLS;
  END IF;
END $role$;
SET LOCAL ROLE sw_geo_owner;
CREATE TABLE sw_geo.bp02_release (
  release_id text PRIMARY KEY,
  source_dataset text NOT NULL,
  package_sha256 char(64) NOT NULL
    CHECK (rtrim(package_sha256::text) ~ '^[0-9a-f]{64}$'),
  source_hashes jsonb NOT NULL CHECK (jsonb_typeof(source_hashes)='object'),
  gameplay_release_accepted boolean NOT NULL CHECK (gameplay_release_accepted),
  production_seed_approved boolean NOT NULL DEFAULT false,
  record_counts jsonb NOT NULL CHECK (jsonb_typeof(record_counts)='object'),
  imported_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
RESET ROLE;
COMMIT;
