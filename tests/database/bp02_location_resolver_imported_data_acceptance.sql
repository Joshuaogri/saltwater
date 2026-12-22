-- Post-import proof that the BP02 source package is bound to database-local spatial IDs.
DO $test$
DECLARE
  location_type text;
  source_ref text;
  resolved_id integer;
BEGIN
  FOREACH location_type IN ARRAY ARRAY[
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  ] LOOP
    EXECUTE format('SELECT source_id FROM sw_geo.%I ORDER BY source_id LIMIT 1',location_type)
      INTO source_ref;
    IF source_ref IS NULL THEN
      RAISE EXCEPTION 'BP02 imported location owner table % is empty',location_type;
    END IF;
    resolved_id:=sw_geo.resolve_bp02_location('bp02:'||location_type||':'||source_ref);
    IF resolved_id IS NULL OR resolved_id<=0 THEN
      RAISE EXCEPTION 'BP02 imported source %:% has no canonical spatial_id',location_type,source_ref;
    END IF;
  END LOOP;
END
$test$;
