-- BP02-owned narrow resolver for canonical BP16 scene location references.
-- Returns only the stable spatial_id; game-command code cannot read the geography catalogue.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_geo.bp02_parcel') IS NULL
     OR to_regclass('sw_geo.bp02_address') IS NULL THEN
    RAISE EXCEPTION 'BP02 location resolver requires the parcel and address owner records';
  END IF;
END
$preflight$;

CREATE FUNCTION sw_geo.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_geo
AS $bp02$
DECLARE
  parts text[];
  resolved_spatial_id integer;
BEGIN
  IF p_location_ref IS NULL
     OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'BP02 location reference is required';
  END IF;
  parts:=string_to_array(p_location_ref,':');
  IF array_length(parts,1)<>3
     OR parts[1]<>'bp02'
     OR parts[2] NOT IN ('bp02_address','bp02_parcel')
     OR parts[3] IS NULL
     OR length(btrim(parts[3])) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'BP02 location reference has an unsupported canonical form';
  END IF;

  IF parts[2]='bp02_address' THEN
    SELECT address.spatial_id INTO resolved_spatial_id
    FROM sw_geo.bp02_address address
    WHERE address.source_id=parts[3];
  ELSE
    SELECT parcel.spatial_id INTO resolved_spatial_id
    FROM sw_geo.bp02_parcel parcel
    WHERE parcel.source_id=parts[3];
  END IF;
  RETURN resolved_spatial_id;
END
$bp02$;

REVOKE ALL ON FUNCTION sw_geo.resolve_bp02_location(text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_geo.resolve_bp02_location(text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_geo.resolve_bp02_location(text) IS
  'BP02-owned, least-privilege resolver for canonical bp02_address/bp02_parcel location refs; returns only the spatial_id.';

DO $verify$
BEGIN
  IF NOT has_function_privilege('sw_game_command','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR has_function_privilege('public','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_geo.bp02_address','SELECT')
     OR has_table_privilege('sw_game_command','sw_geo.bp02_parcel','SELECT') THEN
    RAISE EXCEPTION 'BP02 location resolver ACL or least-privilege boundary failed';
  END IF;
END
$verify$;

COMMIT;
