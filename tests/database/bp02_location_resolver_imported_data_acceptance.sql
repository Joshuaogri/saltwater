-- Post-import proof for representative stable BP02 identity-map locations.
DO $test$
DECLARE
  location_ref text;
  resolved_id integer;
BEGIN
  FOREACH location_ref IN ARRAY ARRAY[
    'bp02:bp02_district:SW-D01',
    'bp02:bp02_neighbourhood:SW-D01-N1',
    'bp02:bp02_landmark:SW-POI-001',
    'bp02:bp02_route:SW-RT-001',
    'bp02:bp02_geo_zone:SW-TERR-001',
    'bp02:bp02_road:SWR-B1'
  ] LOOP
    resolved_id:=sw_geo.resolve_bp02_location(location_ref);
    IF resolved_id IS NULL OR resolved_id<=0 THEN
      RAISE EXCEPTION 'BP02 imported identity % has no canonical spatial_id',location_ref;
    END IF;
  END LOOP;

  BEGIN
    PERFORM sw_geo.resolve_bp02_location('bp02:bp02_address:SW-ADDR-001');
    RAISE EXCEPTION 'unapproved operational address unexpectedly resolved as canonical geography';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unapproved operational address unexpectedly resolved as canonical geography' THEN
      RAISE;
    END IF;
  END;
END
$test$;
