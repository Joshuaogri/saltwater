-- BP02-owned narrow resolver for canonical BP16 scene location references.
-- Returns only the stable spatial_id; game-command code cannot read the geography catalogue.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_geo.entity') IS NULL
     OR to_regclass('sw_geo.bp02_district') IS NULL
     OR to_regclass('sw_geo.bp02_neighbourhood') IS NULL
     OR to_regclass('sw_geo.bp02_feature') IS NULL
     OR to_regclass('sw_geo.bp02_route') IS NULL
     OR to_regclass('sw_geo.bp02_road') IS NULL THEN
    RAISE EXCEPTION 'BP02 location resolver requires the six canonical identity-map owner relations';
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
       'bp02_district','bp02_neighbourhood','bp02_landmark',
       'bp02_route','bp02_geo_zone','bp02_road'
     )
     OR parts[3] IS NULL
     OR length(btrim(parts[3])) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'BP02 location reference has an unsupported canonical form';
  END IF;

  CASE parts[2]
    WHEN 'bp02_district' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_district x
      JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
    WHEN 'bp02_neighbourhood' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_neighbourhood x
      JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
    WHEN 'bp02_landmark' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_feature x
      JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3] AND x.entity_type='landmark';
    WHEN 'bp02_route' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_route x
      JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
    WHEN 'bp02_geo_zone' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_feature x
      JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3]
        AND x.entity_type IN ('terrain_feature','harbour_water','constructed_water');
    WHEN 'bp02_road' THEN
      SELECT e.spatial_id INTO resolved_spatial_id
      FROM sw_geo.bp02_road x
      JOIN sw_geo.entity e ON e.entity_code=x.source_id
      WHERE x.source_id=parts[3];
  END CASE;
  RETURN resolved_spatial_id;
END
$bp02$;

REVOKE ALL ON FUNCTION sw_geo.resolve_bp02_location(text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_geo.resolve_bp02_location(text)
  TO sw_game_command,sw_game_readonly;

COMMENT ON FUNCTION sw_geo.resolve_bp02_location(text) IS
  'BP02-owned, least-privilege resolver for the six approved stable SW-GEO-V1 entity types; returns only the database-local spatial_id.';

DO $verify$
BEGIN
  IF NOT has_function_privilege('sw_game_command','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR has_function_privilege('public','sw_geo.resolve_bp02_location(text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP02 location resolver ACL or least-privilege boundary failed';
  END IF;
END
$verify$;

COMMIT;
