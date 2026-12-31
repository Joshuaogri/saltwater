-- Acceptance for the BP02 identity-only runtime reconciliation.
DO $acceptance$
DECLARE
  v_total bigint;
  v_mapped bigint;
  v_invalid bigint;
BEGIN
  WITH expected AS (
    SELECT source_id,3::smallint kind,name,'SW-GEO-V1:district:'||source_id source_ref,
           (SELECT spatial_id FROM sw_geo.entity WHERE entity_code='saltwater-city') parent_id
    FROM sw_geo.bp02_district
    UNION ALL
    SELECT source_id,4::smallint,name,'SW-GEO-V1:neighbourhood:'||source_id,
           (SELECT spatial_id FROM sw_geo.entity WHERE entity_code=district_source_id)
    FROM sw_geo.bp02_neighbourhood
    UNION ALL
    SELECT source_id,
           CASE WHEN entity_type='landmark' THEN 10::smallint ELSE 5::smallint END,
           name,
           CASE WHEN entity_type='landmark' THEN 'SW-GEO-V1:landmark:' ELSE 'SW-GEO-V1:geo_zone:' END||source_id,
           (SELECT spatial_id FROM sw_geo.entity WHERE entity_code='saltwater-city')
    FROM sw_geo.bp02_feature
    WHERE entity_type IN ('landmark','terrain_feature','harbour_water','constructed_water')
    UNION ALL
    SELECT source_id,9::smallint,name,'SW-GEO-V1:route:'||source_id,
           (SELECT spatial_id FROM sw_geo.entity WHERE entity_code='saltwater-city')
    FROM sw_geo.bp02_route
    UNION ALL
    SELECT source_id,7::smallint,name,'SW-GEO-V1:road:'||source_id,
           (SELECT spatial_id FROM sw_geo.entity WHERE entity_code='saltwater-city')
    FROM sw_geo.bp02_road
  ),
  checked AS (
    SELECT x.source_id,x.kind expected_kind,x.name expected_name,x.source_ref expected_source_ref,
           x.parent_id,e.spatial_id,e.kind actual_kind,
           v.version_no,v.effective_from_tick,v.parent_id actual_parent_id,
           v.name version_name,v.active,v.source_ref actual_source_ref,v.reason_code
    FROM expected x
    LEFT JOIN sw_geo.entity e ON e.entity_code=x.source_id
    LEFT JOIN sw_geo.version v ON v.spatial_id=e.spatial_id AND v.version_no=1
  )
  SELECT count(*),count(*) FILTER(WHERE spatial_id IS NOT NULL),
         count(*) FILTER(WHERE spatial_id IS NULL OR actual_kind<>expected_kind
           OR version_no<>1 OR effective_from_tick<>0
           OR actual_parent_id IS DISTINCT FROM parent_id
           OR version_name<>expected_name OR active IS DISTINCT FROM true
           OR actual_source_ref<>expected_source_ref OR reason_code<>1)
  INTO v_total,v_mapped,v_invalid FROM checked;

  IF v_total<>100 OR v_mapped<>100 OR v_invalid<>0 THEN
    RAISE EXCEPTION 'BP02 identity acceptance failed: total %, mapped %, invalid %',v_total,v_mapped,v_invalid;
  END IF;
  IF (SELECT count(*) FROM sw_geo.entity WHERE entity_code IN ('saltwater-state','saltwater-city'))<>2 THEN
    RAISE EXCEPTION 'BP02 sovereign and city root identities were changed or lost';
  END IF;
  IF (SELECT count(*) FROM sw_geo.version WHERE spatial_id IN (
      SELECT spatial_id FROM sw_geo.entity WHERE entity_code IN ('saltwater-state','saltwater-city')
    ) AND version_no=1)<>2 THEN
    RAISE EXCEPTION 'BP02 canonical root versions were changed or lost';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_route)<>5
     OR (SELECT count(*) FROM sw_geo.bp02_feature)<>54
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION 'BP02 identity repair changed operational geography or property-world record counts';
  END IF;
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>68
     OR (SELECT player_present FROM sw_runtime.state WHERE singleton=1) IS NOT TRUE THEN
    RAISE EXCEPTION 'BP02 identity repair changed or lost live player runtime state';
  END IF;
END
$acceptance$;
