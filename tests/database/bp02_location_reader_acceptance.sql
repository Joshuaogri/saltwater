-- Disposable contract test for the BP02-owned resolver consumed by BP16 scenes.
-- The workflow creates the minimal owner-owned BP02 address/parcel fixture first.

SET ROLE sw_geo_owner;
\i db/domain-migrations/bp02/0004_bp02_spatial_location_resolver.sql
RESET ROLE;

SET ROLE sw_game_command;
DO $test$
DECLARE address_id integer; parcel_id integer;
BEGIN
  address_id:=sw_geo.resolve_bp02_location('bp02:bp02_address:SW-ADDR-001');
  parcel_id:=sw_geo.resolve_bp02_location('bp02:bp02_parcel:SW-PARCEL-001');
  IF address_id IS NULL OR address_id<=0 OR parcel_id IS NULL OR parcel_id<=0 THEN
    RAISE EXCEPTION 'BP02 canonical address/parcel location did not resolve';
  END IF;
  IF sw_geo.resolve_bp02_location('bp02:bp02_address:UNKNOWN') IS NOT NULL THEN
    RAISE EXCEPTION 'BP02 unknown location unexpectedly resolved';
  END IF;
  BEGIN
    PERFORM 1 FROM sw_geo.bp02_address;
    RAISE EXCEPTION 'game command role unexpectedly read BP02 address rows';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END
$test$;
RESET ROLE;

SET ROLE sw_game_readonly;
DO $test$
BEGIN
  BEGIN
    PERFORM sw_geo.resolve_bp02_location('bp02:bp02_address:SW-ADDR-001');
    RAISE EXCEPTION 'read-only role unexpectedly executed the BP02 resolver';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END
$test$;
RESET ROLE;
