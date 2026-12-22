-- Disposable contract test for the BP02-owned resolver consumed by BP16 scenes.
-- The workflow creates the minimal owner-owned six-type identity-map fixture first.

SET ROLE sw_geo_owner;
\i db/domain-migrations/bp02/0004_bp02_spatial_location_resolver.sql
RESET ROLE;

SET ROLE sw_game_command;
DO $test$
DECLARE spatial_id integer;
BEGIN
  FOREACH spatial_id IN ARRAY ARRAY[
    sw_geo.resolve_bp02_location('bp02:bp02_district:SW-D01'),
    sw_geo.resolve_bp02_location('bp02:bp02_neighbourhood:SW-D01-N1'),
    sw_geo.resolve_bp02_location('bp02:bp02_landmark:SW-POI-001'),
    sw_geo.resolve_bp02_location('bp02:bp02_route:SW-RT-001'),
    sw_geo.resolve_bp02_location('bp02:bp02_geo_zone:SW-TERR-001'),
    sw_geo.resolve_bp02_location('bp02:bp02_road:SWR-B1')
  ] LOOP
    IF spatial_id IS NULL OR spatial_id<=0 THEN
      RAISE EXCEPTION 'BP02 canonical identity-map location did not resolve';
    END IF;
  END LOOP;
  IF sw_geo.resolve_bp02_location('bp02:bp02_district:UNKNOWN') IS NOT NULL THEN
    RAISE EXCEPTION 'BP02 unknown location unexpectedly resolved';
  END IF;
  BEGIN
    PERFORM 1 FROM sw_geo.bp02_feature;
    RAISE EXCEPTION 'game command role unexpectedly read BP02 feature rows';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END
$test$;
RESET ROLE;

SET ROLE sw_game_readonly;
DO $test$
BEGIN
  IF sw_geo.resolve_bp02_location('bp02:bp02_district:SW-D01') IS NULL THEN
    RAISE EXCEPTION 'read-only role could not resolve canonical BP02 location';
  END IF;
END
$test$;
RESET ROLE;
