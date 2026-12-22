-- BP02 migration 0003: narrow SW-UNS geography identity verifier.
-- BP02 retains geography row-lock authority; BP01 receives EXECUTE only.
BEGIN;

SET LOCAL ROLE sw_geo_owner;

DO $preflight$
BEGIN
  IF to_regrole('sw_names_owner') IS NULL THEN
    RAISE EXCEPTION 'sw_names_owner must exist before installing the BP02 SW-UNS adapter';
  END IF;
  IF (SELECT nspowner FROM pg_namespace WHERE nspname='sw_geo')
       <> (SELECT oid FROM pg_roles WHERE rolname='sw_geo_owner') THEN
    RAISE EXCEPTION 'sw_geo schema is not owned by sw_geo_owner';
  END IF;
END
$preflight$;

CREATE FUNCTION sw_geo.assert_sw_uns_geography_exists(p_spatial_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_geo
AS $fn$
BEGIN
  IF p_spatial_id IS NULL THEN
    RAISE EXCEPTION 'BP02 SW-UNS geography identity must be a numeric spatial ID'
      USING ERRCODE='22023';
  END IF;

  PERFORM 1 FROM sw_geo.entity WHERE spatial_id=p_spatial_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP02 geography entity does not exist: spatial ID %',p_spatial_id
      USING ERRCODE='23503';
  END IF;
END
$fn$;

REVOKE ALL ON FUNCTION sw_geo.assert_sw_uns_geography_exists(bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command,sw_schema_verifier;
GRANT USAGE ON SCHEMA sw_geo TO sw_names_owner;
GRANT EXECUTE ON FUNCTION sw_geo.assert_sw_uns_geography_exists(bigint)
  TO sw_names_owner;

RESET ROLE;
COMMIT;
