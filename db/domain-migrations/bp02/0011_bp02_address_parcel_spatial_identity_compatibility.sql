-- BP02 v11: restore canonical spatial identity and recording columns on parcel/address rows.
-- Runtime compatibility is additive: no source IDs, records, spatial IDs, or journeys are rewritten.
BEGIN;
SET LOCAL ROLE sw_geo_owner;

DO $preflight$
DECLARE has_duplicates boolean;
BEGIN
  IF to_regclass('sw_geo.bp02_parcel') IS NULL
     OR to_regclass('sw_geo.bp02_address') IS NULL
     OR to_regclass('sw_geo.entity') IS NULL THEN
    RAISE EXCEPTION 'BP02 parcel/address spatial identity compatibility requires the existing canonical tables';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema='sw_geo' AND table_name='bp02_address' AND column_name='spatial_id') THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_geo.bp02_address WHERE spatial_id IS NOT NULL GROUP BY spatial_id HAVING count(*)>1)'
      INTO STRICT has_duplicates;
    IF has_duplicates THEN
      RAISE EXCEPTION 'BP02 address spatial identity contains duplicates; refusing to add uniqueness';
    END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema='sw_geo' AND table_name='bp02_parcel' AND column_name='spatial_id') THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_geo.bp02_parcel WHERE spatial_id IS NOT NULL GROUP BY spatial_id HAVING count(*)>1)'
      INTO STRICT has_duplicates;
    IF has_duplicates THEN
      RAISE EXCEPTION 'BP02 parcel spatial identity contains duplicates; refusing to add uniqueness';
    END IF;
  END IF;
END
$preflight$;

ALTER TABLE sw_geo.bp02_parcel
  ADD COLUMN IF NOT EXISTS spatial_id integer;
ALTER TABLE sw_geo.bp02_parcel
  ADD COLUMN IF NOT EXISTS recorded_at timestamptz NOT NULL DEFAULT clock_timestamp();
ALTER TABLE sw_geo.bp02_address
  ADD COLUMN IF NOT EXISTS spatial_id integer;
ALTER TABLE sw_geo.bp02_address
  ADD COLUMN IF NOT EXISTS recorded_at timestamptz NOT NULL DEFAULT clock_timestamp();

DO $constraints$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_geo.bp02_parcel'::regclass
      AND conname='bp02_parcel_spatial_id_key'
  ) THEN
    ALTER TABLE sw_geo.bp02_parcel
      ADD CONSTRAINT bp02_parcel_spatial_id_key UNIQUE(spatial_id);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_geo.bp02_parcel'::regclass
      AND conname='bp02_parcel_spatial_id_fkey'
  ) THEN
    ALTER TABLE sw_geo.bp02_parcel
      ADD CONSTRAINT bp02_parcel_spatial_id_fkey
      FOREIGN KEY(spatial_id) REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_geo.bp02_address'::regclass
      AND conname='bp02_address_spatial_id_key'
  ) THEN
    ALTER TABLE sw_geo.bp02_address
      ADD CONSTRAINT bp02_address_spatial_id_key UNIQUE(spatial_id);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_geo.bp02_address'::regclass
      AND conname='bp02_address_spatial_id_fkey'
  ) THEN
    ALTER TABLE sw_geo.bp02_address
      ADD CONSTRAINT bp02_address_spatial_id_fkey
      FOREIGN KEY(spatial_id) REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT;
  END IF;
END
$constraints$;

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_geo' AND table_name='bp02_address'
      AND column_name='spatial_id' AND is_nullable='YES'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_geo' AND table_name='bp02_address'
      AND column_name='recorded_at' AND is_nullable='NO'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_geo' AND table_name='bp02_parcel'
      AND column_name='spatial_id' AND is_nullable='YES'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_geo' AND table_name='bp02_parcel'
      AND column_name='recorded_at' AND is_nullable='NO'
  ) THEN
    RAISE EXCEPTION 'BP02 parcel/address spatial identity compatibility verification failed';
  END IF;
END
$verify$;

COMMIT;
