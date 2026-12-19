-- BP02-owned geography identities, immutable spatial versions, archive and candidate spatial records.
-- Schema only: this migration imports no geography, address, parcel or road-network data.
BEGIN;
SET LOCAL ROLE sw_migration_executor;

CREATE ROLE sw_geo_owner
  NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
-- CREATEROLE gives the creator an ADMIN-only membership; add the SET-only
-- membership required to switch into the owner role for DDL.
GRANT sw_geo_owner TO sw_migration_executor WITH INHERIT FALSE, SET TRUE;
RESET ROLE;

CREATE SCHEMA sw_geo AUTHORIZATION sw_geo_owner;

SET LOCAL ROLE sw_names_owner;
GRANT USAGE ON SCHEMA sw_names TO sw_geo_owner;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)
  TO sw_geo_owner;
RESET ROLE;

SET LOCAL ROLE sw_geo_owner;

CREATE TABLE sw_geo.entity (
  spatial_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entity_code text NOT NULL UNIQUE
    CHECK (btrim(entity_code) <> '' AND length(entity_code) <= 128),
  kind smallint NOT NULL CHECK (kind BETWEEN 1 AND 12),
  name_lock_version smallint NOT NULL DEFAULT 0 CHECK (name_lock_version >= 0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_geo.coordinate_reference (
  crs_id text PRIMARY KEY CHECK (btrim(crs_id) <> ''),
  units text NOT NULL CHECK (btrim(units) <> ''),
  axis_order text[] NOT NULL CHECK (cardinality(axis_order)=2),
  origin text NOT NULL CHECK (btrim(origin) <> ''),
  orientation text NOT NULL CHECK (btrim(orientation) <> ''),
  extent_width_m numeric(14,3) NOT NULL CHECK (extent_width_m > 0),
  extent_height_m numeric(14,3) NOT NULL CHECK (extent_height_m > 0),
  definition jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(definition)='object'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_geo.version (
  spatial_id integer NOT NULL REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  version_no smallint NOT NULL CHECK (version_no > 0),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick >= 0),
  parent_id integer REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  name text NOT NULL CHECK (btrim(name) <> '' AND length(name) <= 255),
  active boolean NOT NULL DEFAULT true,
  geometry_format smallint CHECK (geometry_format BETWEEN 1 AND 4),
  geometry_payload bytea,
  geometry_sha256 bytea,
  coordinate_reference_id text REFERENCES sw_geo.coordinate_reference(crs_id) ON DELETE RESTRICT,
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  reason_code smallint NOT NULL CHECK (reason_code > 0),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (spatial_id,version_no),
  CHECK (parent_id IS NULL OR parent_id <> spatial_id),
  CHECK (
    (geometry_format IS NULL AND geometry_payload IS NULL AND geometry_sha256 IS NULL)
    OR
    (geometry_format IS NOT NULL AND geometry_payload IS NOT NULL AND geometry_sha256 IS NOT NULL
      AND octet_length(geometry_payload)>0 AND octet_length(geometry_sha256)=32)
  )
);

CREATE TABLE sw_geo.source_archive (
  source_archive_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  release_code text NOT NULL UNIQUE CHECK (btrim(release_code) <> ''),
  archive_format text NOT NULL CHECK (archive_format='tar.gz'),
  compressed_bytes bigint NOT NULL CHECK (compressed_bytes > 0),
  compressed_payload bytea NOT NULL CHECK (octet_length(compressed_payload) > 0),
  uncompressed_bytes bigint NOT NULL CHECK (uncompressed_bytes >= compressed_bytes),
  source_file_count integer NOT NULL CHECK (source_file_count > 0),
  release_scope text NOT NULL CHECK (release_scope='SOURCE_ARCHIVE_ONLY'),
  archive_sha256 text NOT NULL UNIQUE CHECK (archive_sha256 ~ '^[0-9a-f]{64}$'),
  source_manifest jsonb NOT NULL CHECK (jsonb_typeof(source_manifest)='object'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (compressed_bytes=octet_length(compressed_payload)),
  CHECK (source_manifest->>'release_code'=release_code),
  CHECK (source_manifest->>'release_scope'=release_scope),
  CHECK (source_manifest->>'operational_geography_promoted'='false'),
  CHECK ((source_manifest #>> '{identity_validation,resolved}') ~ '^[0-9]+$'),
  CHECK ((source_manifest #>> '{identity_validation,unresolved}') ~ '^[0-9]+$')
);

CREATE TABLE sw_geo.road_profile (
  road_entity_code text PRIMARY KEY
    REFERENCES sw_geo.entity(entity_code) ON DELETE RESTRICT,
  axis text NOT NULL CHECK (btrim(axis) <> ''),
  road_class text NOT NULL CHECK (btrim(road_class) <> ''),
  segment_count integer NOT NULL DEFAULT 0 CHECK (segment_count >= 0),
  record jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(record)='object'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_geo.network_node (
  node_id text PRIMARY KEY CHECK (btrim(node_id) <> ''),
  x_m numeric(14,3) NOT NULL,
  y_m numeric(14,3) NOT NULL,
  degree smallint NOT NULL DEFAULT 0 CHECK (degree >= 0),
  node_kind text NOT NULL DEFAULT 'junction' CHECK (btrim(node_kind) <> ''),
  network_version text NOT NULL CHECK (btrim(network_version) <> ''),
  coordinate_reference_id text REFERENCES sw_geo.coordinate_reference(crs_id) ON DELETE RESTRICT,
  record jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(record)='object'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_geo.network_segment (
  segment_id text PRIMARY KEY CHECK (btrim(segment_id) <> ''),
  road_entity_code text NOT NULL REFERENCES sw_geo.road_profile(road_entity_code) ON DELETE RESTRICT,
  from_node_id text NOT NULL REFERENCES sw_geo.network_node(node_id) ON DELETE RESTRICT,
  to_node_id text NOT NULL REFERENCES sw_geo.network_node(node_id) ON DELETE RESTRICT,
  length_m numeric(14,3) NOT NULL CHECK (length_m > 0),
  direction text NOT NULL CHECK (btrim(direction) <> ''),
  modes text[] NOT NULL CHECK (cardinality(modes) > 0),
  access text NOT NULL CHECK (btrim(access) <> ''),
  surface text NOT NULL CHECK (btrim(surface) <> ''),
  geometry jsonb NOT NULL CHECK (jsonb_typeof(geometry) IN ('array','object')),
  network_version text NOT NULL CHECK (btrim(network_version) <> ''),
  record jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(record)='object'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (from_node_id <> to_node_id)
);

CREATE TABLE sw_geo.network_route (
  route_entity_code text PRIMARY KEY
    REFERENCES sw_geo.entity(entity_code) ON DELETE RESTRICT,
  route_type text NOT NULL CHECK (btrim(route_type) <> ''),
  network_version text NOT NULL CHECK (btrim(network_version) <> ''),
  record jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(record)='object'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_geo.network_route_node (
  route_entity_code text NOT NULL REFERENCES sw_geo.network_route(route_entity_code) ON DELETE RESTRICT,
  ordinal integer NOT NULL CHECK (ordinal > 0),
  node_id text NOT NULL REFERENCES sw_geo.network_node(node_id) ON DELETE RESTRICT,
  PRIMARY KEY (route_entity_code,ordinal),
  UNIQUE (route_entity_code,node_id,ordinal)
);

CREATE TABLE sw_geo.network_route_segment (
  route_entity_code text NOT NULL REFERENCES sw_geo.network_route(route_entity_code) ON DELETE RESTRICT,
  ordinal integer NOT NULL CHECK (ordinal > 0),
  segment_id text NOT NULL REFERENCES sw_geo.network_segment(segment_id) ON DELETE RESTRICT,
  PRIMARY KEY (route_entity_code,ordinal),
  UNIQUE (route_entity_code,segment_id,ordinal)
);

CREATE TABLE sw_geo.terrain_zone (
  terrain_zone_id text PRIMARY KEY CHECK (btrim(terrain_zone_id) <> ''),
  name text NOT NULL CHECK (btrim(name) <> ''),
  district_entity_code text REFERENCES sw_geo.entity(entity_code) ON DELETE RESTRICT,
  landform text NOT NULL CHECK (btrim(landform) <> ''),
  elevation_m numeric(14,3),
  slope_degrees numeric(8,3) CHECK (slope_degrees IS NULL OR slope_degrees >= 0),
  soil text,
  drainage text,
  water_table text,
  ground_condition text,
  vegetation text,
  geometry jsonb NOT NULL CHECK (jsonb_typeof(geometry) IN ('array','object')),
  record jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(record)='object'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_geo.physical_feature (
  physical_feature_id text PRIMARY KEY CHECK (btrim(physical_feature_id) <> ''),
  name text NOT NULL CHECK (btrim(name) <> ''),
  feature_type text NOT NULL CHECK (btrim(feature_type) <> ''),
  neighbourhood_entity_code text REFERENCES sw_geo.entity(entity_code) ON DELETE RESTRICT,
  geometry jsonb NOT NULL CHECK (jsonb_typeof(geometry) IN ('array','object')),
  dimensions jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(dimensions)='object'),
  construction jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(construction)='object'),
  traversal jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(traversal)='object'),
  description text NOT NULL DEFAULT '',
  record jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(record)='object'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- Stable portable BP02 identities used by BP03 residence and BP04 property links.
-- spatial_id is an optional bridge to the internal geography entity surrogate.
CREATE TABLE sw_geo.bp02_parcel (
  source_id text PRIMARY KEY CHECK (btrim(source_id) <> ''),
  spatial_id integer UNIQUE REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  operational_status text NOT NULL CHECK (btrim(operational_status) <> ''),
  record jsonb NOT NULL CHECK (jsonb_typeof(record)='object'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_geo.bp02_address (
  source_id text PRIMARY KEY CHECK (btrim(source_id) <> ''),
  parcel_source_id text NOT NULL REFERENCES sw_geo.bp02_parcel(source_id) ON DELETE RESTRICT,
  spatial_id integer UNIQUE REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  operational_status text NOT NULL CHECK (btrim(operational_status) <> ''),
  record jsonb NOT NULL CHECK (jsonb_typeof(record)='object'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_geo.parcel_profile (
  parcel_spatial_id integer NOT NULL REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  version_no smallint NOT NULL,
  neighbourhood_spatial_id integer NOT NULL REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  land_use_code text NOT NULL CHECK (btrim(land_use_code) <> ''),
  development_state text NOT NULL CHECK (btrim(development_state) <> ''),
  area_m2 numeric(14,3) NOT NULL CHECK (area_m2 > 0),
  area_basis text NOT NULL CHECK (btrim(area_basis) <> ''),
  geometry_quality text NOT NULL CHECK (btrim(geometry_quality) <> ''),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  confidence_code text NOT NULL CHECK (btrim(confidence_code) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (parcel_spatial_id,version_no),
  FOREIGN KEY (parcel_spatial_id,version_no)
    REFERENCES sw_geo.version(spatial_id,version_no) ON DELETE RESTRICT
);

CREATE TABLE sw_geo.address_profile (
  address_spatial_id integer NOT NULL REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  version_no smallint NOT NULL,
  parcel_spatial_id integer REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  road_spatial_id integer REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  district_spatial_id integer REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  neighbourhood_spatial_id integer REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  source_address_id text,
  source_candidate_parcel_id text,
  source_address_attributes jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (jsonb_typeof(source_address_attributes)='object'),
  candidate_frontage_road_ids text[] NOT NULL DEFAULT '{}',
  address_road_candidate_id text,
  road_frontage_match_status text,
  operational_status text NOT NULL DEFAULT 'CANDIDATE' CHECK (btrim(operational_status) <> ''),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  confidence_code text NOT NULL CHECK (btrim(confidence_code) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (address_spatial_id,version_no),
  FOREIGN KEY (address_spatial_id,version_no)
    REFERENCES sw_geo.version(spatial_id,version_no) ON DELETE RESTRICT
);

CREATE TABLE sw_geo.parcel_dossier (
  parcel_spatial_id integer NOT NULL,
  version_no smallint NOT NULL,
  dossier_status text NOT NULL CHECK (btrim(dossier_status) <> ''),
  dossier_reason text NOT NULL CHECK (btrim(dossier_reason) <> ''),
  source_manifest_sha256 text NOT NULL CHECK (source_manifest_sha256 ~ '^[0-9a-f]{64}$'),
  geometry_sha256 text NOT NULL CHECK (geometry_sha256 ~ '^[0-9a-f]{64}$'),
  geometry_vertex_count integer NOT NULL CHECK (geometry_vertex_count >= 0),
  geometry_component_count integer NOT NULL CHECK (geometry_component_count >= 0),
  area_m2 numeric(14,3) NOT NULL CHECK (area_m2 >= 0),
  perimeter_m numeric(14,3) NOT NULL CHECK (perimeter_m >= 0),
  minimum_clearance_m numeric(14,3) NOT NULL CHECK (minimum_clearance_m >= 0),
  frontage_candidate_count integer NOT NULL CHECK (frontage_candidate_count >= 0),
  frontage_candidate_ids text[] NOT NULL DEFAULT '{}',
  road_reserve_candidate_count integer NOT NULL CHECK (road_reserve_candidate_count >= 0),
  road_reserve_candidate_ids text[] NOT NULL DEFAULT '{}',
  access_candidate_count integer NOT NULL CHECK (access_candidate_count >= 0),
  access_candidate_ids text[] NOT NULL DEFAULT '{}',
  water_adjacency_candidate_count integer NOT NULL CHECK (water_adjacency_candidate_count >= 0),
  water_adjacency_candidate_ids text[] NOT NULL DEFAULT '{}',
  adjacency_candidate_count integer NOT NULL CHECK (adjacency_candidate_count >= 0),
  adjacency_candidate_ids text[] NOT NULL DEFAULT '{}',
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  confidence_code text NOT NULL CHECK (btrim(confidence_code) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (parcel_spatial_id,version_no),
  FOREIGN KEY (parcel_spatial_id,version_no)
    REFERENCES sw_geo.version(spatial_id,version_no) ON DELETE RESTRICT,
  CHECK (frontage_candidate_count=cardinality(frontage_candidate_ids)),
  CHECK (road_reserve_candidate_count=cardinality(road_reserve_candidate_ids)),
  CHECK (access_candidate_count=cardinality(access_candidate_ids)),
  CHECK (water_adjacency_candidate_count=cardinality(water_adjacency_candidate_ids)),
  CHECK (adjacency_candidate_count=cardinality(adjacency_candidate_ids))
);

CREATE TABLE sw_geo.parcel_frontage_candidate (
  parcel_spatial_id integer NOT NULL,
  version_no smallint NOT NULL,
  frontage_candidate_id text NOT NULL CHECK (btrim(frontage_candidate_id) <> ''),
  road_segment_ids text[] NOT NULL DEFAULT '{}',
  road_id text REFERENCES sw_geo.entity(entity_code) ON DELETE RESTRICT,
  road_name text NOT NULL CHECK (btrim(road_name) <> ''),
  road_class text NOT NULL CHECK (btrim(road_class) <> ''),
  contact_length_m numeric(14,3) NOT NULL CHECK (contact_length_m >= 0),
  contact_component_count integer NOT NULL CHECK (contact_component_count >= 0),
  candidate_point_x_m numeric(14,3),
  candidate_point_y_m numeric(14,3),
  review_status text NOT NULL CHECK (btrim(review_status) <> ''),
  source_manifest_sha256 text NOT NULL CHECK (source_manifest_sha256 ~ '^[0-9a-f]{64}$'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  confidence_code text NOT NULL CHECK (btrim(confidence_code) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (parcel_spatial_id,version_no,frontage_candidate_id),
  FOREIGN KEY (parcel_spatial_id,version_no)
    REFERENCES sw_geo.parcel_dossier(parcel_spatial_id,version_no) ON DELETE RESTRICT
);

CREATE TABLE sw_geo.parcel_access_location_candidate (
  access_candidate_id text PRIMARY KEY CHECK (btrim(access_candidate_id) <> ''),
  parcel_spatial_id integer NOT NULL,
  version_no smallint NOT NULL,
  frontage_candidate_id text,
  road_connection_candidate_id text,
  road_id text REFERENCES sw_geo.entity(entity_code) ON DELETE RESTRICT,
  road_segment_ids text[] NOT NULL DEFAULT '{}',
  contact_type text,
  distance_to_road_reserve_m numeric(14,3) CHECK (distance_to_road_reserve_m IS NULL OR distance_to_road_reserve_m >= 0),
  parcel_boundary_x_m numeric(14,3),
  parcel_boundary_y_m numeric(14,3),
  candidate_x_m numeric(14,3),
  candidate_y_m numeric(14,3),
  candidate_type text NOT NULL CHECK (btrim(candidate_type) <> ''),
  review_status text NOT NULL CHECK (btrim(review_status) <> ''),
  source_manifest_sha256 text NOT NULL CHECK (source_manifest_sha256 ~ '^[0-9a-f]{64}$'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  confidence_code text NOT NULL CHECK (btrim(confidence_code) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY (parcel_spatial_id,version_no)
    REFERENCES sw_geo.parcel_dossier(parcel_spatial_id,version_no) ON DELETE RESTRICT,
  FOREIGN KEY (parcel_spatial_id,version_no,frontage_candidate_id)
    REFERENCES sw_geo.parcel_frontage_candidate(parcel_spatial_id,version_no,frontage_candidate_id)
    ON DELETE RESTRICT
);

CREATE TABLE sw_geo.parcel_water_adjacency_candidate (
  parcel_spatial_id integer NOT NULL,
  version_no smallint NOT NULL,
  water_feature_id text NOT NULL CHECK (btrim(water_feature_id) <> ''),
  contact_length_m numeric(14,3) NOT NULL CHECK (contact_length_m >= 0),
  source_manifest_sha256 text NOT NULL CHECK (source_manifest_sha256 ~ '^[0-9a-f]{64}$'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  confidence_code text NOT NULL CHECK (btrim(confidence_code) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (parcel_spatial_id,version_no,water_feature_id),
  FOREIGN KEY (parcel_spatial_id,version_no)
    REFERENCES sw_geo.parcel_dossier(parcel_spatial_id,version_no) ON DELETE RESTRICT
);

CREATE TABLE sw_geo.parcel_adjacency_candidate (
  left_parcel_spatial_id integer NOT NULL,
  left_version_no smallint NOT NULL,
  right_parcel_spatial_id integer NOT NULL,
  right_version_no smallint NOT NULL,
  left_neighbourhood_spatial_id integer NOT NULL REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  right_neighbourhood_spatial_id integer NOT NULL REFERENCES sw_geo.entity(spatial_id) ON DELETE RESTRICT,
  relationship_code text NOT NULL CHECK (btrim(relationship_code) <> ''),
  shared_boundary_length_m numeric(14,3) NOT NULL CHECK (shared_boundary_length_m >= 0),
  source_manifest_sha256 text NOT NULL CHECK (source_manifest_sha256 ~ '^[0-9a-f]{64}$'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  confidence_code text NOT NULL CHECK (btrim(confidence_code) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (left_parcel_spatial_id,left_version_no,right_parcel_spatial_id,right_version_no),
  FOREIGN KEY (left_parcel_spatial_id,left_version_no)
    REFERENCES sw_geo.parcel_dossier(parcel_spatial_id,version_no) ON DELETE RESTRICT,
  FOREIGN KEY (right_parcel_spatial_id,right_version_no)
    REFERENCES sw_geo.parcel_dossier(parcel_spatial_id,version_no) ON DELETE RESTRICT,
  CHECK (
    left_parcel_spatial_id < right_parcel_spatial_id
    OR (left_parcel_spatial_id=right_parcel_spatial_id AND left_version_no < right_version_no)
  )
);

CREATE INDEX version_parent_idx ON sw_geo.version(parent_id);
CREATE INDEX version_effective_tick_idx ON sw_geo.version(spatial_id,effective_from_tick DESC);
CREATE INDEX network_segment_road_idx ON sw_geo.network_segment(road_entity_code);
CREATE INDEX network_segment_from_node_idx ON sw_geo.network_segment(from_node_id);
CREATE INDEX network_segment_to_node_idx ON sw_geo.network_segment(to_node_id);
CREATE INDEX network_route_node_node_idx ON sw_geo.network_route_node(node_id);
CREATE INDEX network_route_segment_segment_idx ON sw_geo.network_route_segment(segment_id);
CREATE INDEX terrain_zone_district_idx ON sw_geo.terrain_zone(district_entity_code);
CREATE INDEX physical_feature_neighbourhood_idx ON sw_geo.physical_feature(neighbourhood_entity_code);
CREATE INDEX bp02_parcel_spatial_idx ON sw_geo.bp02_parcel(spatial_id);
CREATE INDEX bp02_address_parcel_idx ON sw_geo.bp02_address(parcel_source_id);
CREATE INDEX parcel_profile_neighbourhood_idx ON sw_geo.parcel_profile(neighbourhood_spatial_id);
CREATE INDEX address_profile_parcel_idx ON sw_geo.address_profile(parcel_spatial_id);
CREATE INDEX address_profile_neighbourhood_idx ON sw_geo.address_profile(neighbourhood_spatial_id);
CREATE INDEX parcel_dossier_status_idx ON sw_geo.parcel_dossier(dossier_status);
CREATE INDEX parcel_frontage_road_idx ON sw_geo.parcel_frontage_candidate(road_id);
CREATE INDEX parcel_access_parcel_idx ON sw_geo.parcel_access_location_candidate(parcel_spatial_id,version_no);
CREATE INDEX parcel_water_feature_idx ON sw_geo.parcel_water_adjacency_candidate(water_feature_id);
CREATE INDEX parcel_adjacency_right_idx ON sw_geo.parcel_adjacency_candidate(right_parcel_spatial_id,right_version_no);

CREATE OR REPLACE FUNCTION sw_geo.reject_append_only_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_geo
AS $fn$
BEGIN
  RAISE EXCEPTION 'SW-GEO relation %.% is append-only; % is prohibited',
    TG_TABLE_SCHEMA,TG_TABLE_NAME,TG_OP
    USING ERRCODE='55000';
END
$fn$;

CREATE OR REPLACE FUNCTION sw_geo.guard_version_insert()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_geo
AS $fn$
DECLARE
  v_latest_version smallint;
  v_latest_tick bigint;
  v_cycle boolean := false;
BEGIN
  SELECT COALESCE(MAX(version_no),0),COALESCE(MAX(effective_from_tick),-1)
    INTO v_latest_version,v_latest_tick
  FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id;

  IF NEW.version_no <> v_latest_version+1 THEN
    RAISE EXCEPTION 'SW-GEO version sequence must be contiguous for spatial_id %',NEW.spatial_id
      USING ERRCODE='P0001';
  END IF;
  IF NEW.effective_from_tick < v_latest_tick THEN
    RAISE EXCEPTION 'SW-GEO effective tick cannot move backwards for spatial_id %',NEW.spatial_id
      USING ERRCODE='P0001';
  END IF;

  IF NEW.parent_id IS NOT NULL THEN
    IF NEW.parent_id=NEW.spatial_id THEN
      RAISE EXCEPTION 'SW-GEO entity cannot parent itself'
        USING ERRCODE='P0001';
    END IF;

    WITH RECURSIVE parent_chain(parent_id) AS (
      SELECT p.parent_id
      FROM (
        SELECT v.parent_id
        FROM sw_geo.version v
        WHERE v.spatial_id=NEW.parent_id
        ORDER BY v.version_no DESC
        LIMIT 1
      ) p
      UNION ALL
      SELECT latest.parent_id
      FROM parent_chain pc
      JOIN LATERAL (
        SELECT v.parent_id
        FROM sw_geo.version v
        WHERE v.spatial_id=pc.parent_id
        ORDER BY v.version_no DESC
        LIMIT 1
      ) latest ON true
      WHERE pc.parent_id IS NOT NULL
    )
    SELECT EXISTS(
      SELECT 1 FROM parent_chain WHERE parent_id=NEW.spatial_id
    ) INTO v_cycle;

    IF v_cycle THEN
      RAISE EXCEPTION 'SW-GEO parent assignment would create a hierarchy cycle'
        USING ERRCODE='P0001';
    END IF;
  END IF;

  RETURN NEW;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_geo.reserve_version_name()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_geo
AS $fn$
DECLARE
  v_actor_ref text;
  v_reason text;
  v_batch_text text;
  v_batch_id bigint;
BEGIN
  IF NEW.active THEN
    v_actor_ref := NULLIF(current_setting('sw_names.actor_ref',true),'');
    v_reason := NULLIF(current_setting('sw_names.reason',true),'');
    v_batch_text := NULLIF(current_setting('sw_names.generation_batch_id',true),'');
    IF v_batch_text IS NOT NULL THEN
      v_batch_id := v_batch_text::bigint;
    END IF;

    IF v_actor_ref IS NULL OR v_reason IS NULL THEN
      RAISE EXCEPTION 'active SW-GEO version requires SW-UNS actor_ref and reason transaction context'
        USING ERRCODE='22023';
    END IF;

    PERFORM sw_names.reserve_name(
      'GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,NEW.source_ref,
      v_actor_ref,v_reason,NEW.effective_from_tick,v_batch_id
    );
  END IF;
  RETURN NEW;
END
$fn$;

CREATE TRIGGER entity_append_only
BEFORE UPDATE OR DELETE ON sw_geo.entity
FOR EACH ROW EXECUTE FUNCTION sw_geo.reject_append_only_mutation();
CREATE TRIGGER entity_no_truncate
BEFORE TRUNCATE ON sw_geo.entity
FOR EACH STATEMENT EXECUTE FUNCTION sw_geo.reject_append_only_mutation();

CREATE TRIGGER version_insert_guard
BEFORE INSERT ON sw_geo.version
FOR EACH ROW EXECUTE FUNCTION sw_geo.guard_version_insert();
CREATE TRIGGER version_name_reservation
AFTER INSERT ON sw_geo.version
FOR EACH ROW EXECUTE FUNCTION sw_geo.reserve_version_name();
CREATE TRIGGER version_append_only
BEFORE UPDATE OR DELETE ON sw_geo.version
FOR EACH ROW EXECUTE FUNCTION sw_geo.reject_append_only_mutation();
CREATE TRIGGER version_no_truncate
BEFORE TRUNCATE ON sw_geo.version
FOR EACH STATEMENT EXECUTE FUNCTION sw_geo.reject_append_only_mutation();

DO $append_only$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'coordinate_reference','source_archive','road_profile','network_node',
    'network_segment','network_route','network_route_node','network_route_segment',
    'terrain_zone','physical_feature','bp02_parcel','bp02_address','parcel_profile',
    'address_profile','parcel_dossier','parcel_frontage_candidate',
    'parcel_access_location_candidate','parcel_water_adjacency_candidate',
    'parcel_adjacency_candidate'
  ]
  LOOP
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON sw_geo.%I FOR EACH ROW EXECUTE FUNCTION sw_geo.reject_append_only_mutation()',
      v_table||'_append_only',v_table
    );
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE TRUNCATE ON sw_geo.%I FOR EACH STATEMENT EXECUTE FUNCTION sw_geo.reject_append_only_mutation()',
      v_table||'_no_truncate',v_table
    );
  END LOOP;
END
$append_only$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_geo FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_geo FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_geo FROM PUBLIC;

GRANT USAGE ON SCHEMA sw_geo TO sw_game_command,sw_game_readonly,sw_schema_verifier,sw_names_owner;
GRANT SELECT ON ALL TABLES IN SCHEMA sw_geo TO sw_game_readonly,sw_schema_verifier;
GRANT SELECT(spatial_id,entity_code,kind) ON sw_geo.entity TO sw_names_owner;
GRANT UPDATE(name_lock_version) ON sw_geo.entity TO sw_names_owner;

ALTER DEFAULT PRIVILEGES FOR ROLE sw_geo_owner IN SCHEMA sw_geo
  REVOKE ALL ON TABLES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_geo_owner IN SCHEMA sw_geo
  GRANT SELECT ON TABLES TO sw_game_readonly,sw_schema_verifier;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_geo_owner IN SCHEMA sw_geo
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

RESET ROLE;
SET LOCAL ROLE sw_names_owner;
UPDATE sw_names.entity_type_contract
SET connected=true,disabled_reason=NULL,updated_at=clock_timestamp()
WHERE entity_type='GEOGRAPHY'
  AND owner_blueprint='BP02'
  AND owner_schema='sw_geo'
  AND owner_relation='entity'
  AND identity_column='spatial_id'
  AND identity_kind='numeric';
DO $contract$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_names.entity_type_contract
    WHERE entity_type='GEOGRAPHY' AND connected=true
      AND owner_schema='sw_geo' AND owner_relation='entity'
      AND identity_column='spatial_id' AND identity_kind='numeric'
  ) THEN
    RAISE EXCEPTION 'BP02 geography owner contract did not connect exactly';
  END IF;
END
$contract$;

RESET ROLE;
COMMIT;
