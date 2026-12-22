-- BP02 canonical location-record resolver for authorised consumers.
-- Exposes accepted BP02 district/neighbourhood references without exposing geometry tables.
BEGIN;

SET LOCAL ROLE sw_geo_owner;

CREATE OR REPLACE FUNCTION sw_geo.resolve_bp02_location_record(p_location_ref text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_geo
AS $bp02$
DECLARE
  v_location jsonb;
BEGIN
  IF p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 160 THEN
    RAISE EXCEPTION 'BP02 location reference must contain 1 to 160 characters';
  END IF;

  SELECT jsonb_build_object(
    'release_id',r.release_id,
    'source_dataset',r.source_dataset,
    'package_sha256',r.package_sha256,
    'location_kind','district',
    'source_id',d.source_id,
    'name',d.name,
    'bounds',d.bounds,
    'record',d.record
  )
  INTO v_location
  FROM sw_geo.bp02_district d
  CROSS JOIN sw_geo.bp02_release r
  WHERE d.source_id=p_location_ref
    AND r.release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
    AND r.source_dataset='SW-GEO-V1'
    AND r.gameplay_release_accepted
    AND r.production_seed_approved;

  IF v_location IS NULL THEN
    SELECT jsonb_build_object(
      'release_id',r.release_id,
      'source_dataset',r.source_dataset,
      'package_sha256',r.package_sha256,
      'location_kind','neighbourhood',
      'source_id',h.source_id,
      'district_source_id',h.district_source_id,
      'name',h.name,
      'geometry',h.geometry,
      'record',h.record
    )
    INTO v_location
    FROM sw_geo.bp02_neighbourhood h
    CROSS JOIN sw_geo.bp02_release r
    WHERE h.source_id=p_location_ref
      AND r.release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
      AND r.source_dataset='SW-GEO-V1'
      AND r.gameplay_release_accepted
      AND r.production_seed_approved;
  END IF;

  IF v_location IS NULL THEN
    RAISE EXCEPTION 'BP02 canonical location reference % is not in the accepted operational geography release',
      p_location_ref;
  END IF;

  RETURN v_location;
END
$bp02$;

REVOKE ALL ON FUNCTION sw_geo.resolve_bp02_location_record(text) FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_geo TO sw_game_command,sw_game_readonly,sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_geo.resolve_bp02_location_record(text)
  TO sw_game_command,sw_game_readonly,sw_police_owner;

COMMIT;
