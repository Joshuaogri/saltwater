-- BP02 runtime identity bridge: connect accepted geography to the existing spatial graph.
-- Parent links use the operational tables' declared foreign-key columns, including bp02_address.parcel_source_id.
-- Independent BP02 domain migration; does not alter source geography or sw_ops ledger.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_geo.bp02_release') IS NULL
     OR to_regclass('sw_geo.bp02_district') IS NULL
     OR to_regclass('sw_geo.bp02_neighbourhood') IS NULL
     OR to_regclass('sw_geo.bp02_parcel') IS NULL
     OR to_regclass('sw_geo.bp02_road') IS NULL
     OR to_regclass('sw_geo.bp02_node') IS NULL
     OR to_regclass('sw_geo.bp02_segment') IS NULL
     OR to_regclass('sw_geo.bp02_address') IS NULL
     OR to_regclass('sw_geo.bp02_access_point') IS NULL
     OR to_regclass('sw_geo.entity') IS NULL
     OR to_regclass('sw_geo.version') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires accepted BP02 geography and existing spatial/runtime foundations';
  END IF;
  -- This bridge adds runtime identities to geography already present in BP02 tables.
  -- Production-seed approval governs importing geography, not this additive identity crosswalk.
  IF NOT EXISTS (
    SELECT 1 FROM sw_geo.bp02_release
    WHERE release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
      AND gameplay_release_accepted IS TRUE
      AND rtrim(package_sha256) ~ '^[0-9a-f]{64}$'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires the accepted operational geography release';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION 'BP02 runtime bridge source counts differ from the accepted release';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_geo.entity WHERE entity_code='saltwater-city') THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires the canonical Saltwater city identity';
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    RAISE EXCEPTION 'BP02 runtime identity map already exists; reconcile rather than duplicate it';
  END IF;
END
$preflight$;

CREATE TABLE sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

CREATE TEMP TABLE bp02_identity_seed (
  bp02_table text NOT NULL,
  bp02_source_id text NOT NULL,
  entity_code text NOT NULL,
  entity_kind smallint NOT NULL,
  display_name text NOT NULL,
  parent_table text,
  parent_source_id text,
  source_ref text NOT NULL
) ON COMMIT DROP;

INSERT INTO bp02_identity_seed
SELECT 'bp02_district',d.source_id,d.source_id,3,d.name,
       NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,n.name,
       'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,p.source_id,
       'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,r.name,
       NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,n.source_id,
       NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,s.source_id,
       'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),
       'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,a.source_id,
       NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind FROM bp02_identity_seed ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION 'BP02 identity bridge found an existing entity with a conflicting kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION 'BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION 'BP02 identity hierarchy contains an unresolved parent';
  END IF;
END
$map_check$;

INSERT INTO sw_geo.version(
  spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
)
SELECT e.spatial_id,1,0,
       COALESCE(parent_map.spatial_id,city.spatial_id),
       s.display_name,true,s.source_ref,1
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
JOIN sw_geo.entity city ON city.entity_code='saltwater-city'
LEFT JOIN sw_runtime.bp02_identity_map parent_map
  ON parent_map.bp02_table=s.parent_table
 AND parent_map.bp02_source_id=s.parent_source_id
ORDER BY s.entity_kind,s.bp02_table,s.bp02_source_id
ON CONFLICT (spatial_id,version_no) DO NOTHING;

DO $version_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual
  FROM sw_runtime.bp02_identity_map m
  JOIN sw_geo.version v ON v.spatial_id=m.spatial_id AND v.version_no=1;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION 'BP02 runtime version count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1
    FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    JOIN sw_runtime.bp02_identity_map m
      ON m.bp02_table=s.bp02_table AND m.bp02_source_id=s.bp02_source_id
    JOIN sw_geo.entity city ON city.entity_code='saltwater-city'
    LEFT JOIN sw_runtime.bp02_identity_map parent_map
      ON parent_map.bp02_table=s.parent_table
     AND parent_map.bp02_source_id=s.parent_source_id
    LEFT JOIN sw_geo.version v
      ON v.spatial_id=e.spatial_id AND v.version_no=1
    WHERE v.spatial_id IS NULL
       OR v.name IS DISTINCT FROM s.display_name
       OR v.parent_id IS DISTINCT FROM COALESCE(parent_map.spatial_id,city.spatial_id)
       OR v.active IS DISTINCT FROM TRUE
       OR v.effective_from_tick<>0
       OR v.source_ref IS DISTINCT FROM s.source_ref
  ) THEN
    RAISE EXCEPTION 'BP02 bridge found a conflicting existing canonical geography version';
  END IF;
END
$version_check$;

CREATE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_geo AS $resolve$
DECLARE v_table text; v_source_id text; v_spatial_id integer;
BEGIN
  IF p_location_ref IS NULL OR left(p_location_ref,5)<>'bp02:' THEN
    RAISE EXCEPTION 'location reference must use bp02:<table>:<source_id>';
  END IF;
  v_table:=split_part(p_location_ref,':',2);
  v_source_id:=substring(p_location_ref from length('bp02:'||v_table||':')+1);
  IF v_table NOT IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  ) OR v_source_id='' THEN
    RAISE EXCEPTION 'unsupported or incomplete BP02 location reference';
  END IF;
  SELECT spatial_id INTO v_spatial_id FROM sw_runtime.bp02_identity_map
  WHERE bp02_table=v_table AND bp02_source_id=v_source_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP02 location reference does not resolve: %',p_location_ref; END IF;
  RETURN v_spatial_id;
END
$resolve$;

REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;

COMMIT;
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires the accepted operational geography release';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION 'BP02 runtime bridge source counts differ from the accepted release';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_geo.entity WHERE entity_code='saltwater-city') THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires the canonical Saltwater city identity';
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    RAISE EXCEPTION 'BP02 runtime identity map already exists; reconcile rather than duplicate it';
  END IF;
END
$preflight$;

CREATE TABLE sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

CREATE TEMP TABLE bp02_identity_seed (
  bp02_table text NOT NULL,
  bp02_source_id text NOT NULL,
  entity_code text NOT NULL,
  entity_kind smallint NOT NULL,
  display_name text NOT NULL,
  parent_table text,
  parent_source_id text,
  source_ref text NOT NULL
) ON COMMIT DROP;

INSERT INTO bp02_identity_seed
SELECT 'bp02_district',d.source_id,d.source_id,3,d.name,
       NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,n.name,
       'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,p.source_id,
       'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,r.name,
       NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,n.source_id,
       NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,s.source_id,
       'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),
       'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,a.source_id,
       NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind FROM bp02_identity_seed ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION 'BP02 identity bridge found an existing entity with a conflicting kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION 'BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION 'BP02 identity hierarchy contains an unresolved parent';
  END IF;
END
$map_check$;

INSERT INTO sw_geo.version(
  spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
)
SELECT e.spatial_id,1,0,
       COALESCE(parent_map.spatial_id,city.spatial_id),
       s.display_name,true,s.source_ref,1
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
JOIN sw_geo.entity city ON city.entity_code='saltwater-city'
LEFT JOIN sw_runtime.bp02_identity_map parent_map
  ON parent_map.bp02_table=s.parent_table
 AND parent_map.bp02_source_id=s.parent_source_id
ORDER BY s.entity_kind,s.bp02_table,s.bp02_source_id
ON CONFLICT (spatial_id,version_no) DO NOTHING;

DO $version_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual
  FROM sw_runtime.bp02_identity_map m
  JOIN sw_geo.version v ON v.spatial_id=m.spatial_id AND v.version_no=1;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION 'BP02 runtime version count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1
    FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    JOIN sw_runtime.bp02_identity_map m
      ON m.bp02_table=s.bp02_table AND m.bp02_source_id=s.bp02_source_id
    JOIN sw_geo.entity city ON city.entity_code='saltwater-city'
    LEFT JOIN sw_runtime.bp02_identity_map parent_map
      ON parent_map.bp02_table=s.parent_table
     AND parent_map.bp02_source_id=s.parent_source_id
    LEFT JOIN sw_geo.version v
      ON v.spatial_id=e.spatial_id AND v.version_no=1
    WHERE v.spatial_id IS NULL
       OR v.name IS DISTINCT FROM s.display_name
       OR v.parent_id IS DISTINCT FROM COALESCE(parent_map.spatial_id,city.spatial_id)
       OR v.active IS DISTINCT FROM TRUE
       OR v.effective_from_tick<>0
       OR v.source_ref IS DISTINCT FROM s.source_ref
  ) THEN
    RAISE EXCEPTION 'BP02 bridge found a conflicting existing canonical geography version';
  END IF;
END
$version_check$;

CREATE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_geo AS $resolve$
DECLARE v_table text; v_source_id text; v_spatial_id integer;
BEGIN
  IF p_location_ref IS NULL OR left(p_location_ref,5)<>'bp02:' THEN
    RAISE EXCEPTION 'location reference must use bp02:<table>:<source_id>';
  END IF;
  v_table:=split_part(p_location_ref,':',2);
  v_source_id:=substring(p_location_ref from length('bp02:'||v_table||':')+1);
  IF v_table NOT IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  ) OR v_source_id='' THEN
    RAISE EXCEPTION 'unsupported or incomplete BP02 location reference';
  END IF;
  SELECT spatial_id INTO v_spatial_id FROM sw_runtime.bp02_identity_map
  WHERE bp02_table=v_table AND bp02_source_id=v_source_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP02 location reference does not resolve: %',p_location_ref; END IF;
  RETURN v_spatial_id;
END
$resolve$;

REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;

COMMIT;
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires the accepted operational geography release';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION 'BP02 runtime bridge source counts differ from the accepted release';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_geo.entity WHERE entity_code='saltwater-city') THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires the canonical Saltwater city identity';
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    RAISE EXCEPTION 'BP02 runtime identity map already exists; reconcile rather than duplicate it';
  END IF;
END
$preflight$;

CREATE TABLE sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

CREATE TEMP TABLE bp02_identity_seed (
  bp02_table text NOT NULL,
  bp02_source_id text NOT NULL,
  entity_code text NOT NULL,
  entity_kind smallint NOT NULL,
  display_name text NOT NULL,
  parent_table text,
  parent_source_id text,
  source_ref text NOT NULL
) ON COMMIT DROP;

INSERT INTO bp02_identity_seed
SELECT 'bp02_district',d.source_id,d.source_id,3,d.name,
       NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,n.name,
       'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,p.source_id,
       'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,r.name,
       NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,n.source_id,
       NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,s.source_id,
       'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),
       'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,a.source_id,
       NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind FROM bp02_identity_seed ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION 'BP02 identity bridge found an existing entity with a conflicting kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION 'BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION 'BP02 identity hierarchy contains an unresolved parent';
  END IF;
END
$map_check$;

INSERT INTO sw_geo.version(
  spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
)
SELECT e.spatial_id,1,0,
       COALESCE(parent_map.spatial_id,city.spatial_id),
       s.display_name,true,s.source_ref,1
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
JOIN sw_geo.entity city ON city.entity_code='saltwater-city'
LEFT JOIN sw_runtime.bp02_identity_map parent_map
  ON parent_map.bp02_table=s.parent_table
 AND parent_map.bp02_source_id=s.parent_source_id
ORDER BY s.entity_kind,s.bp02_table,s.bp02_source_id
ON CONFLICT (spatial_id,version_no) DO NOTHING;

DO $version_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual
  FROM sw_runtime.bp02_identity_map m
  JOIN sw_geo.version v ON v.spatial_id=m.spatial_id AND v.version_no=1;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION 'BP02 runtime version count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1
    FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    JOIN sw_runtime.bp02_identity_map m
      ON m.bp02_table=s.bp02_table AND m.bp02_source_id=s.bp02_source_id
    JOIN sw_geo.entity city ON city.entity_code='saltwater-city'
    LEFT JOIN sw_runtime.bp02_identity_map parent_map
      ON parent_map.bp02_table=s.parent_table
     AND parent_map.bp02_source_id=s.parent_source_id
    LEFT JOIN sw_geo.version v
      ON v.spatial_id=e.spatial_id AND v.version_no=1
    WHERE v.spatial_id IS NULL
       OR v.name IS DISTINCT FROM s.display_name
       OR v.parent_id IS DISTINCT FROM COALESCE(parent_map.spatial_id,city.spatial_id)
       OR v.active IS DISTINCT FROM TRUE
       OR v.effective_from_tick<>0
       OR v.source_ref IS DISTINCT FROM s.source_ref
  ) THEN
    RAISE EXCEPTION 'BP02 bridge found a conflicting existing canonical geography version';
  END IF;
END
$version_check$;

CREATE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_geo AS $resolve$
DECLARE v_table text; v_source_id text; v_spatial_id integer;
BEGIN
  IF p_location_ref IS NULL OR left(p_location_ref,5)<>'bp02:' THEN
    RAISE EXCEPTION 'location reference must use bp02:<table>:<source_id>';
  END IF;
  v_table:=split_part(p_location_ref,':',2);
  v_source_id:=substring(p_location_ref from length('bp02:'||v_table||':')+1);
  IF v_table NOT IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  ) OR v_source_id='' THEN
    RAISE EXCEPTION 'unsupported or incomplete BP02 location reference';
  END IF;
  SELECT spatial_id INTO v_spatial_id FROM sw_runtime.bp02_identity_map
  WHERE bp02_table=v_table AND bp02_source_id=v_source_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP02 location reference does not resolve: %',p_location_ref; END IF;
  RETURN v_spatial_id;
END
$resolve$;

REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;

COMMIT;
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires the accepted operational geography release';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION 'BP02 runtime bridge source counts differ from the accepted release';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_geo.entity WHERE entity_code='saltwater-city') THEN
    RAISE EXCEPTION 'BP02 runtime bridge requires the canonical Saltwater city identity';
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    RAISE EXCEPTION 'BP02 runtime identity map already exists; reconcile rather than duplicate it';
  END IF;
END
$preflight$;

CREATE TABLE sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

CREATE TEMP TABLE bp02_identity_seed (
  bp02_table text NOT NULL,
  bp02_source_id text NOT NULL,
  entity_code text NOT NULL,
  entity_kind smallint NOT NULL,
  display_name text NOT NULL,
  parent_table text,
  parent_source_id text,
  source_ref text NOT NULL
) ON COMMIT DROP;

INSERT INTO bp02_identity_seed
SELECT 'bp02_district',d.source_id,d.source_id,3,d.name,
       NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,n.name,
       'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,p.source_id,
       'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,r.name,
       NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,n.source_id,
       NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,s.source_id,
       'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),
       'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,a.source_id,
       NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind FROM bp02_identity_seed ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION 'BP02 identity bridge found an existing entity with a conflicting kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION 'BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION 'BP02 identity hierarchy contains an unresolved parent';
  END IF;
END
$map_check$;

INSERT INTO sw_geo.version(
  spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
)
SELECT e.spatial_id,1,0,
       COALESCE(parent_map.spatial_id,city.spatial_id),
       s.display_name,true,s.source_ref,1
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
JOIN sw_geo.entity city ON city.entity_code='saltwater-city'
LEFT JOIN sw_runtime.bp02_identity_map parent_map
  ON parent_map.bp02_table=s.parent_table
 AND parent_map.bp02_source_id=s.parent_source_id
ORDER BY s.entity_kind,s.bp02_table,s.bp02_source_id
ON CONFLICT (spatial_id,version_no) DO NOTHING;

DO $version_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual
  FROM sw_runtime.bp02_identity_map m
  JOIN sw_geo.version v ON v.spatial_id=m.spatial_id AND v.version_no=1;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION 'BP02 runtime version count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1
    FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    JOIN sw_runtime.bp02_identity_map m
      ON m.bp02_table=s.bp02_table AND m.bp02_source_id=s.bp02_source_id
    JOIN sw_geo.entity city ON city.entity_code='saltwater-city'
    LEFT JOIN sw_runtime.bp02_identity_map parent_map
      ON parent_map.bp02_table=s.parent_table
     AND parent_map.bp02_source_id=s.parent_source_id
    LEFT JOIN sw_geo.version v
      ON v.spatial_id=e.spatial_id AND v.version_no=1
    WHERE v.spatial_id IS NULL
       OR v.name IS DISTINCT FROM s.display_name
       OR v.parent_id IS DISTINCT FROM COALESCE(parent_map.spatial_id,city.spatial_id)
       OR v.active IS DISTINCT FROM TRUE
       OR v.effective_from_tick<>0
       OR v.source_ref IS DISTINCT FROM s.source_ref
  ) THEN
    RAISE EXCEPTION 'BP02 bridge found a conflicting existing canonical geography version';
  END IF;
END
$version_check$;

CREATE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_geo AS $resolve$
DECLARE v_table text; v_source_id text; v_spatial_id integer;
BEGIN
  IF p_location_ref IS NULL OR left(p_location_ref,5)<>'bp02:' THEN
    RAISE EXCEPTION 'location reference must use bp02:<table>:<source_id>';
  END IF;
  v_table:=split_part(p_location_ref,':',2);
  v_source_id:=substring(p_location_ref from length('bp02:'||v_table||':')+1);
  IF v_table NOT IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  ) OR v_source_id='' THEN
    RAISE EXCEPTION 'unsupported or incomplete BP02 location reference';
  END IF;
  SELECT spatial_id INTO v_spatial_id FROM sw_runtime.bp02_identity_map
  WHERE bp02_table=v_table AND bp02_source_id=v_source_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP02 location reference does not resolve: %',p_location_ref; END IF;
  RETURN v_spatial_id;
END
$resolve$;

REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;

COMMIT;