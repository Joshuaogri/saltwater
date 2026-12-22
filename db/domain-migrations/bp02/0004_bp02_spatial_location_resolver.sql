-- BP02-owned narrow resolver for canonical BP16 scene location references.
-- Returns only the stable spatial_id; game-command code cannot read the geography catalogue.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_geo.entity') IS NULL
     OR to_regclass('sw_geo.bp02_parcel') IS NULL
     OR to_regclass('sw_geo.bp02_address') IS NULL
     OR to_regclass('sw_geo.bp02_district') IS NULL
     OR to_regclass('sw_geo.bp02_neighbourhood') IS NULL
     OR to_regclass('sw_geo.bp02_road') IS NULL
     OR to_regclass('sw_geo.bp02_node') IS NULL
     OR to_regclass('sw_geo.bp02_segment') IS NULL
     OR to_regclass('sw_geo.bp02_access_point') IS NULL THEN
    RAISE EXCEPTION 'BP02 location resolver requires all canonical operational location owner records';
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
     OR parts[2] IS NULL
     OR parts[2] NOT IN (
       'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
       'bp02_node','bp02_segment','bp02_address','bp02_access_point'
     )
     OR parts[3] IS NULL
     OR length(btrim(parts[3])) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'BP02 location reference has an unsupported canonical form';
  END IF;

  CASE parts[2]
    WHEN 'bp02_address' THEN
      SELECT a.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_address a WHERE a.source_id=parts[3];
    WHEN 'bp02_parcel' THEN
      SELECT p.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_parcel p WHERE p.source_id=parts[3];
    WHEN 'bp02_district' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_district x JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
    WHEN 'bp02_neighbourhood' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_neighbourhood x JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
    WHEN 'bp02_road' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_road x JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
    WHEN 'bp02_node' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_node x JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
    WHEN 'bp02_segment' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_segment x JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
    WHEN 'bp02_access_point' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_access_point x JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
  END CASE;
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
