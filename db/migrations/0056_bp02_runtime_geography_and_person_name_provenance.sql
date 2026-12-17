-- Saltwater migration 0056: bridge BP02 operational geography to runtime identity
-- and preserve real actor provenance for canonical person names.
-- Runs after 0001-0055. Does not create or modify BP02 source records.
BEGIN;

DO $preflight$
DECLARE
  has_population_activity boolean:=false;
  existing_identity_count bigint:=0;
BEGIN
  IF to_regclass('sw_geo.bp02_district') IS NULL
     OR to_regclass('sw_geo.bp02_neighbourhood') IS NULL
     OR to_regclass('sw_geo.bp02_parcel') IS NULL
     OR to_regclass('sw_geo.bp02_address') IS NULL
     OR to_regclass('sw_geo.bp02_road') IS NULL
     OR to_regclass('sw_geo.bp02_node') IS NULL
     OR to_regclass('sw_geo.bp02_segment') IS NULL
     OR to_regclass('sw_geo.bp02_access_point') IS NULL
     OR to_regclass('sw_geo.bp02_release') IS NULL
     OR to_regclass('sw_geo.entity') IS NULL
     OR to_regclass('sw_geo.version') IS NULL
     OR to_regclass('sw_names.name_reservation') IS NULL
     OR to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_police.personnel') IS NULL THEN
    RAISE EXCEPTION '0056 requires BP02, runtime geography, SW-UNS, BP03 and BP04 police foundations';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_geo.bp02_release
    WHERE release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
      AND (current_database()<>'neondb' OR (
        production_seed_approved IS TRUE
        AND rtrim(package_sha256) ~ '^[0-9a-f]{64}$'))
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION '0056 requires the accepted BP02 operational geography production seed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION '0056 BP02 operational geography row counts differ from the accepted seed';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.state WHERE singleton=1)<>1
     OR EXISTS (SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND (world_tick<>0 OR state<>0)) THEN
    RAISE EXCEPTION '0056 requires exactly one stopped runtime singleton at world tick zero';
  END IF;
  -- BP03 routine/movement relations are optional in this minimal opening
  -- fixture. If present, they must be empty before provenance backfill.
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_routine)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person routines are recorded';
    END IF;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_movement_event)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person movement is recorded';
    END IF;
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_runtime.bp02_identity_map'
      INTO existing_identity_count;
    IF existing_identity_count<>4914 THEN
      RAISE EXCEPTION '0056 found an existing BP02 identity map with % rows; expected 4914',
        existing_identity_count;
    END IF;
  END IF;
END
$preflight$;

CREATE TABLE IF NOT EXISTS sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX IF NOT EXISTS bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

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
SELECT 'bp02_district',d.source_id,d.source_id,3,
       d.name,NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,
       n.name,'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,
       p.source_id,'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,
       r.name,NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,
       n.source_id,NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,
       s.source_id,'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,
       a.source_id,NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind
FROM bp02_identity_seed
ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION '0056 found an existing runtime identity with a conflicting BP02 entity kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id
ON CONFLICT (bp02_table,bp02_source_id) DO NOTHING;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION '0056 BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION '0056 BP02 identity hierarchy has an unresolved parent reference';
  END IF;
END
$map_check$;

-- Geography names use an explicit transaction-local actor/reason context.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

-- Parent hierarchy is resolved to the same runtime identity graph:
-- city -> district -> neighbourhood -> parcel -> address;
-- city -> road -> segment; access points and junctions are city children.
SELECT set_config('sw_names.actor_ref','migration:0056',true);
SELECT set_config('sw_names.reason','BP02 authoritative runtime identity bridge',true);
SELECT set_config('sw_names.source_ref','BP02:0056:identity-bridge',true);
-- Install the corrected name-sync rule before seeding version rows.
-- This prevents technical SWN/SWS identifiers being treated as proper names.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.name ~ '^SW[A-Z]-'
     OR NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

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
    RAISE EXCEPTION '0056 runtime geography version count mismatch: expected %, got %',v_expected,v_actual;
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
    RAISE EXCEPTION '0056 found a conflicting pre-existing canonical geography version';
  END IF;
END
$version_check$;

-- Every location used by person routines and movement now resolves to a
-- canonical BP02 source identity; no free-form or guessed location strings.
CREATE OR REPLACE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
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

CREATE FUNCTION sw_people.validate_person_routine_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $routine$
BEGIN
  PERFORM sw_runtime.resolve_bp02_location(NEW.location_ref);
  RETURN NEW;
END
$routine$;
DO $bp02_optional_person_location_triggers$
BEGIN
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_routine_bp02_location_guard ON sw_people.person_routine';
    EXECUTE 'CREATE TRIGGER person_routine_bp02_location_guard
      BEFORE INSERT OR UPDATE OF location_ref ON sw_people.person_routine
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_routine_location()';
  END IF;
END
$bp02_optional_person_location_triggers$;

CREATE FUNCTION sw_people.validate_person_movement_locations()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $movement$
BEGIN
  IF NEW.from_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.from_location_ref);
  END IF;
  IF NEW.to_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.to_location_ref);
  END IF;
  IF NEW.from_location_ref IS NULL AND NEW.to_location_ref IS NULL THEN
    RAISE EXCEPTION 'person movement requires at least one resolvable BP02 location';
  END IF;
  RETURN NEW;
END
$movement$;
DO $bp02_optional_movement_location_trigger$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_movement_bp02_location_guard ON sw_people.person_movement_event';
    EXECUTE 'CREATE TRIGGER person_movement_bp02_location_guard
      BEFORE INSERT OR UPDATE OF from_location_ref,to_location_ref ON sw_people.person_movement_event
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_movement_locations()';
  END IF;
END
$bp02_optional_movement_location_trigger$;

-- Name reservations created by a person insert must be attributed by the
-- controlled caller. create_person already calls reserve_name with its
-- explicit actor/source/reason; recruitment is handled by the personnel
-- appointment trigger below. Therefore the person insert trigger is removed.
DROP TRIGGER IF EXISTS person_name_registry_sync ON sw_people.person;

-- Completeness is a database invariant even when canonical name registration
-- is performed separately by the controlled, provenance-aware creation path.
CREATE FUNCTION sw_people.validate_person_name_completeness()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people AS $person_name_complete$
BEGIN
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  RETURN NEW;
END
$person_name_complete$;
CREATE TRIGGER person_name_completeness_guard
BEFORE INSERT OR UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_name_completeness();

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $person_name$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_actor text;
  v_source text;
  v_reason text;
  v_batch bigint;
BEGIN
  IF TG_OP<>'UPDATE' THEN
    RAISE EXCEPTION 'person-name synchronization is only valid for controlled profile updates';
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_source:=COALESCE(NULLIF(current_setting('sw_names.source_ref',true),''),NEW.source_ref);
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_batch:=NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint;
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'person name change requires authenticated actor and reason context';
  END IF;
  v_full_name:=concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)='' OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;
  v_prior:=concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',v_full_name,
    v_source,v_actor,v_reason,v_tick,v_batch);
  IF sw_names.normalize_name(v_prior)<>sw_names.normalize_name(v_full_name) THEN
    -- reserve_name handles canonical predecessor supersession atomically.
    NULL;
  END IF;
  RETURN NEW;
END
$person_name$;
CREATE TRIGGER person_name_registry_sync
AFTER UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_names.sync_person_name();

CREATE FUNCTION sw_police.sync_recruit_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_names,sw_core AS $recruit_name$
DECLARE v_actor text; v_source text; v_tick bigint; v_given text; v_middle text; v_family text;
BEGIN
  SELECT 'principal:'||(NEW.appointment_event_id::text),
         NEW.appointment_source,NEW.appointment_tick,
         p.given_name,p.middle_name,p.family_name
  INTO v_actor,v_source,v_tick,v_given,v_middle,v_family
  FROM sw_people.person p
  WHERE p.person_id=NEW.person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit appointment has no canonical BP03 person'; END IF;
  -- The event stores the actual authorising principal UUID. Prefer it over the
  -- event identifier when present; fail closed if provenance is absent.
  SELECT 'principal:'||(e.attributes->>'authorised_by_principal_id')
  INTO v_actor
  FROM sw_core.simulation_event e
  WHERE e.event_id=NEW.appointment_event_id
    AND NULLIF(e.attributes->>'authorised_by_principal_id','') IS NOT NULL;
  IF v_actor IS NULL THEN RAISE EXCEPTION 'recruit appointment event lacks authorising principal provenance'; END IF;
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',
    concat_ws(' ',NULLIF(btrim(v_given),''),NULLIF(btrim(v_middle),''),NULLIF(btrim(v_family),'')),
    v_source,v_actor,'police recruit appointment',v_tick,NULL);
  RETURN NEW;
END
$recruit_name$;
CREATE TRIGGER recruit_person_name_registry_sync
AFTER INSERT ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.sync_recruit_person_name();



REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.validate_person_routine_location() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.validate_person_movement_locations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.sync_recruit_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_geography_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_game_command;

COMMIT;

      ))
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION '0056 requires the accepted BP02 operational geography production seed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION '0056 BP02 operational geography row counts differ from the accepted seed';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.state WHERE singleton=1)<>1
     OR EXISTS (SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND (world_tick<>0 OR state<>0)) THEN
    RAISE EXCEPTION '0056 requires exactly one stopped runtime singleton at world tick zero';
  END IF;
  -- BP03 routine/movement relations are optional in this minimal opening
  -- fixture. If present, they must be empty before provenance backfill.
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_routine)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person routines are recorded';
    END IF;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_movement_event)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person movement is recorded';
    END IF;
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_runtime.bp02_identity_map'
      INTO existing_identity_count;
    IF existing_identity_count<>4914 THEN
      RAISE EXCEPTION '0056 found an existing BP02 identity map with % rows; expected 4914',
        existing_identity_count;
    END IF;
  END IF;
END
$preflight$;

CREATE TABLE IF NOT EXISTS sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX IF NOT EXISTS bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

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
SELECT 'bp02_district',d.source_id,d.source_id,3,
       d.name,NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,
       n.name,'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,
       p.source_id,'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,
       r.name,NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,
       n.source_id,NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,
       s.source_id,'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,
       a.source_id,NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind
FROM bp02_identity_seed
ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION '0056 found an existing runtime identity with a conflicting BP02 entity kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id
ON CONFLICT (bp02_table,bp02_source_id) DO NOTHING;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION '0056 BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION '0056 BP02 identity hierarchy has an unresolved parent reference';
  END IF;
END
$map_check$;

-- Geography names use an explicit transaction-local actor/reason context.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

-- Parent hierarchy is resolved to the same runtime identity graph:
-- city -> district -> neighbourhood -> parcel -> address;
-- city -> road -> segment; access points and junctions are city children.
SELECT set_config('sw_names.actor_ref','migration:0056',true);
SELECT set_config('sw_names.reason','BP02 authoritative runtime identity bridge',true);
SELECT set_config('sw_names.source_ref','BP02:0056:identity-bridge',true);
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
    RAISE EXCEPTION '0056 runtime geography version count mismatch: expected %, got %',v_expected,v_actual;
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
    RAISE EXCEPTION '0056 found a conflicting pre-existing canonical geography version';
  END IF;
END
$version_check$;

-- Every location used by person routines and movement now resolves to a
-- canonical BP02 source identity; no free-form or guessed location strings.
CREATE OR REPLACE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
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

CREATE FUNCTION sw_people.validate_person_routine_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $routine$
BEGIN
  PERFORM sw_runtime.resolve_bp02_location(NEW.location_ref);
  RETURN NEW;
END
$routine$;
DO $bp02_optional_person_location_triggers$
BEGIN
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_routine_bp02_location_guard ON sw_people.person_routine';
    EXECUTE 'CREATE TRIGGER person_routine_bp02_location_guard
      BEFORE INSERT OR UPDATE OF location_ref ON sw_people.person_routine
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_routine_location()';
  END IF;
END
$bp02_optional_person_location_triggers$;

CREATE FUNCTION sw_people.validate_person_movement_locations()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $movement$
BEGIN
  IF NEW.from_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.from_location_ref);
  END IF;
  IF NEW.to_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.to_location_ref);
  END IF;
  IF NEW.from_location_ref IS NULL AND NEW.to_location_ref IS NULL THEN
    RAISE EXCEPTION 'person movement requires at least one resolvable BP02 location';
  END IF;
  RETURN NEW;
END
$movement$;
DO $bp02_optional_movement_location_trigger$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_movement_bp02_location_guard ON sw_people.person_movement_event';
    EXECUTE 'CREATE TRIGGER person_movement_bp02_location_guard
      BEFORE INSERT OR UPDATE OF from_location_ref,to_location_ref ON sw_people.person_movement_event
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_movement_locations()';
  END IF;
END
$bp02_optional_movement_location_trigger$;

-- Name reservations created by a person insert must be attributed by the
-- controlled caller. create_person already calls reserve_name with its
-- explicit actor/source/reason; recruitment is handled by the personnel
-- appointment trigger below. Therefore the person insert trigger is removed.
DROP TRIGGER IF EXISTS person_name_registry_sync ON sw_people.person;

-- Completeness is a database invariant even when canonical name registration
-- is performed separately by the controlled, provenance-aware creation path.
CREATE FUNCTION sw_people.validate_person_name_completeness()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people AS $person_name_complete$
BEGIN
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  RETURN NEW;
END
$person_name_complete$;
CREATE TRIGGER person_name_completeness_guard
BEFORE INSERT OR UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_name_completeness();

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $person_name$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_actor text;
  v_source text;
  v_reason text;
  v_batch bigint;
BEGIN
  IF TG_OP<>'UPDATE' THEN
    RAISE EXCEPTION 'person-name synchronization is only valid for controlled profile updates';
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_source:=COALESCE(NULLIF(current_setting('sw_names.source_ref',true),''),NEW.source_ref);
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_batch:=NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint;
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'person name change requires authenticated actor and reason context';
  END IF;
  v_full_name:=concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)='' OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;
  v_prior:=concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',v_full_name,
    v_source,v_actor,v_reason,v_tick,v_batch);
  IF sw_names.normalize_name(v_prior)<>sw_names.normalize_name(v_full_name) THEN
    -- reserve_name handles canonical predecessor supersession atomically.
    NULL;
  END IF;
  RETURN NEW;
END
$person_name$;
CREATE TRIGGER person_name_registry_sync
AFTER UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_names.sync_person_name();

CREATE FUNCTION sw_police.sync_recruit_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_names,sw_core AS $recruit_name$
DECLARE v_actor text; v_source text; v_tick bigint; v_given text; v_middle text; v_family text;
BEGIN
  SELECT 'principal:'||(NEW.appointment_event_id::text),
         NEW.appointment_source,NEW.appointment_tick,
         p.given_name,p.middle_name,p.family_name
  INTO v_actor,v_source,v_tick,v_given,v_middle,v_family
  FROM sw_people.person p
  WHERE p.person_id=NEW.person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit appointment has no canonical BP03 person'; END IF;
  -- The event stores the actual authorising principal UUID. Prefer it over the
  -- event identifier when present; fail closed if provenance is absent.
  SELECT 'principal:'||(e.attributes->>'authorised_by_principal_id')
  INTO v_actor
  FROM sw_core.simulation_event e
  WHERE e.event_id=NEW.appointment_event_id
    AND NULLIF(e.attributes->>'authorised_by_principal_id','') IS NOT NULL;
  IF v_actor IS NULL THEN RAISE EXCEPTION 'recruit appointment event lacks authorising principal provenance'; END IF;
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',
    concat_ws(' ',NULLIF(btrim(v_given),''),NULLIF(btrim(v_middle),''),NULLIF(btrim(v_family),'')),
    v_source,v_actor,'police recruit appointment',v_tick,NULL);
  RETURN NEW;
END
$recruit_name$;
CREATE TRIGGER recruit_person_name_registry_sync
AFTER INSERT ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.sync_recruit_person_name();



REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.validate_person_routine_location() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.validate_person_movement_locations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.sync_recruit_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_geography_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_game_command;

COMMIT;

      ))
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION '0056 requires the accepted BP02 operational geography production seed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION '0056 BP02 operational geography row counts differ from the accepted seed';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.state WHERE singleton=1)<>1
     OR EXISTS (SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND (world_tick<>0 OR state<>0)) THEN
    RAISE EXCEPTION '0056 requires exactly one stopped runtime singleton at world tick zero';
  END IF;
  -- BP03 routine/movement relations are optional in this minimal opening
  -- fixture. If present, they must be empty before provenance backfill.
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_routine)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person routines are recorded';
    END IF;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_movement_event)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person movement is recorded';
    END IF;
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_runtime.bp02_identity_map'
      INTO existing_identity_count;
    IF existing_identity_count<>4914 THEN
      RAISE EXCEPTION '0056 found an existing BP02 identity map with % rows; expected 4914',
        existing_identity_count;
    END IF;
  END IF;
END
$preflight$;

CREATE TABLE IF NOT EXISTS sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX IF NOT EXISTS bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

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
SELECT 'bp02_district',d.source_id,d.source_id,3,
       d.name,NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,
       n.name,'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,
       p.source_id,'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,
       r.name,NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,
       n.source_id,NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,
       s.source_id,'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,
       a.source_id,NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind
FROM bp02_identity_seed
ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION '0056 found an existing runtime identity with a conflicting BP02 entity kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id
ON CONFLICT (bp02_table,bp02_source_id) DO NOTHING;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION '0056 BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION '0056 BP02 identity hierarchy has an unresolved parent reference';
  END IF;
END
$map_check$;

-- Geography names use an explicit transaction-local actor/reason context.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

-- Parent hierarchy is resolved to the same runtime identity graph:
-- city -> district -> neighbourhood -> parcel -> address;
-- city -> road -> segment; access points and junctions are city children.
SELECT set_config('sw_names.actor_ref','migration:0056',true);
SELECT set_config('sw_names.reason','BP02 authoritative runtime identity bridge',true);
SELECT set_config('sw_names.source_ref','BP02:0056:identity-bridge',true);
-- Install the corrected name-sync rule before seeding version rows.
-- This prevents technical SWN/SWS identifiers being treated as proper names.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.name ~ '^SW[A-Z]-'
     OR NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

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
    RAISE EXCEPTION '0056 runtime geography version count mismatch: expected %, got %',v_expected,v_actual;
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
    RAISE EXCEPTION '0056 found a conflicting pre-existing canonical geography version';
  END IF;
END
$version_check$;

-- Every location used by person routines and movement now resolves to a
-- canonical BP02 source identity; no free-form or guessed location strings.
CREATE OR REPLACE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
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

CREATE FUNCTION sw_people.validate_person_routine_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $routine$
BEGIN
  PERFORM sw_runtime.resolve_bp02_location(NEW.location_ref);
  RETURN NEW;
END
$routine$;
DO $bp02_optional_person_location_triggers$
BEGIN
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_routine_bp02_location_guard ON sw_people.person_routine';
    EXECUTE 'CREATE TRIGGER person_routine_bp02_location_guard
      BEFORE INSERT OR UPDATE OF location_ref ON sw_people.person_routine
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_routine_location()';
  END IF;
END
$bp02_optional_person_location_triggers$;

CREATE FUNCTION sw_people.validate_person_movement_locations()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $movement$
BEGIN
  IF NEW.from_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.from_location_ref);
  END IF;
  IF NEW.to_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.to_location_ref);
  END IF;
  IF NEW.from_location_ref IS NULL AND NEW.to_location_ref IS NULL THEN
    RAISE EXCEPTION 'person movement requires at least one resolvable BP02 location';
  END IF;
  RETURN NEW;
END
$movement$;
DO $bp02_optional_movement_location_trigger$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_movement_bp02_location_guard ON sw_people.person_movement_event';
    EXECUTE 'CREATE TRIGGER person_movement_bp02_location_guard
      BEFORE INSERT OR UPDATE OF from_location_ref,to_location_ref ON sw_people.person_movement_event
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_movement_locations()';
  END IF;
END
$bp02_optional_movement_location_trigger$;

-- Name reservations created by a person insert must be attributed by the
-- controlled caller. create_person already calls reserve_name with its
-- explicit actor/source/reason; recruitment is handled by the personnel
-- appointment trigger below. Therefore the person insert trigger is removed.
DROP TRIGGER IF EXISTS person_name_registry_sync ON sw_people.person;

-- Completeness is a database invariant even when canonical name registration
-- is performed separately by the controlled, provenance-aware creation path.
CREATE FUNCTION sw_people.validate_person_name_completeness()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people AS $person_name_complete$
BEGIN
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  RETURN NEW;
END
$person_name_complete$;
CREATE TRIGGER person_name_completeness_guard
BEFORE INSERT OR UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_name_completeness();

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $person_name$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_actor text;
  v_source text;
  v_reason text;
  v_batch bigint;
BEGIN
  IF TG_OP<>'UPDATE' THEN
    RAISE EXCEPTION 'person-name synchronization is only valid for controlled profile updates';
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_source:=COALESCE(NULLIF(current_setting('sw_names.source_ref',true),''),NEW.source_ref);
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_batch:=NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint;
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'person name change requires authenticated actor and reason context';
  END IF;
  v_full_name:=concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)='' OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;
  v_prior:=concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',v_full_name,
    v_source,v_actor,v_reason,v_tick,v_batch);
  IF sw_names.normalize_name(v_prior)<>sw_names.normalize_name(v_full_name) THEN
    -- reserve_name handles canonical predecessor supersession atomically.
    NULL;
  END IF;
  RETURN NEW;
END
$person_name$;
CREATE TRIGGER person_name_registry_sync
AFTER UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_names.sync_person_name();

CREATE FUNCTION sw_police.sync_recruit_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_names,sw_core AS $recruit_name$
DECLARE v_actor text; v_source text; v_tick bigint; v_given text; v_middle text; v_family text;
BEGIN
  SELECT 'principal:'||(NEW.appointment_event_id::text),
         NEW.appointment_source,NEW.appointment_tick,
         p.given_name,p.middle_name,p.family_name
  INTO v_actor,v_source,v_tick,v_given,v_middle,v_family
  FROM sw_people.person p
  WHERE p.person_id=NEW.person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit appointment has no canonical BP03 person'; END IF;
  -- The event stores the actual authorising principal UUID. Prefer it over the
  -- event identifier when present; fail closed if provenance is absent.
  SELECT 'principal:'||(e.attributes->>'authorised_by_principal_id')
  INTO v_actor
  FROM sw_core.simulation_event e
  WHERE e.event_id=NEW.appointment_event_id
    AND NULLIF(e.attributes->>'authorised_by_principal_id','') IS NOT NULL;
  IF v_actor IS NULL THEN RAISE EXCEPTION 'recruit appointment event lacks authorising principal provenance'; END IF;
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',
    concat_ws(' ',NULLIF(btrim(v_given),''),NULLIF(btrim(v_middle),''),NULLIF(btrim(v_family),'')),
    v_source,v_actor,'police recruit appointment',v_tick,NULL);
  RETURN NEW;
END
$recruit_name$;
CREATE TRIGGER recruit_person_name_registry_sync
AFTER INSERT ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.sync_recruit_person_name();



REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.validate_person_routine_location() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.validate_person_movement_locations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.sync_recruit_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_geography_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_game_command;

COMMIT;

      ))
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION '0056 requires the accepted BP02 operational geography production seed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION '0056 BP02 operational geography row counts differ from the accepted seed';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.state WHERE singleton=1)<>1
     OR EXISTS (SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND (world_tick<>0 OR state<>0)) THEN
    RAISE EXCEPTION '0056 requires exactly one stopped runtime singleton at world tick zero';
  END IF;
  -- BP03 routine/movement relations are optional in this minimal opening
  -- fixture. If present, they must be empty before provenance backfill.
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_routine)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person routines are recorded';
    END IF;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_movement_event)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person movement is recorded';
    END IF;
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_runtime.bp02_identity_map'
      INTO existing_identity_count;
    IF existing_identity_count<>4914 THEN
      RAISE EXCEPTION '0056 found an existing BP02 identity map with % rows; expected 4914',
        existing_identity_count;
    END IF;
  END IF;
END
$preflight$;

CREATE TABLE IF NOT EXISTS sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX IF NOT EXISTS bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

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
SELECT 'bp02_district',d.source_id,d.source_id,3,
       d.name,NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,
       n.name,'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,
       p.source_id,'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,
       r.name,NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,
       n.source_id,NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,
       s.source_id,'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,
       a.source_id,NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind
FROM bp02_identity_seed
ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION '0056 found an existing runtime identity with a conflicting BP02 entity kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id
ON CONFLICT (bp02_table,bp02_source_id) DO NOTHING;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION '0056 BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION '0056 BP02 identity hierarchy has an unresolved parent reference';
  END IF;
END
$map_check$;

-- Geography names use an explicit transaction-local actor/reason context.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

-- Parent hierarchy is resolved to the same runtime identity graph:
-- city -> district -> neighbourhood -> parcel -> address;
-- city -> road -> segment; access points and junctions are city children.
SELECT set_config('sw_names.actor_ref','migration:0056',true);
SELECT set_config('sw_names.reason','BP02 authoritative runtime identity bridge',true);
SELECT set_config('sw_names.source_ref','BP02:0056:identity-bridge',true);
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
    RAISE EXCEPTION '0056 runtime geography version count mismatch: expected %, got %',v_expected,v_actual;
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
    RAISE EXCEPTION '0056 found a conflicting pre-existing canonical geography version';
  END IF;
END
$version_check$;

-- Every location used by person routines and movement now resolves to a
-- canonical BP02 source identity; no free-form or guessed location strings.
CREATE OR REPLACE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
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

CREATE FUNCTION sw_people.validate_person_routine_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $routine$
BEGIN
  PERFORM sw_runtime.resolve_bp02_location(NEW.location_ref);
  RETURN NEW;
END
$routine$;
DO $bp02_optional_person_location_triggers$
BEGIN
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_routine_bp02_location_guard ON sw_people.person_routine';
    EXECUTE 'CREATE TRIGGER person_routine_bp02_location_guard
      BEFORE INSERT OR UPDATE OF location_ref ON sw_people.person_routine
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_routine_location()';
  END IF;
END
$bp02_optional_person_location_triggers$;

CREATE FUNCTION sw_people.validate_person_movement_locations()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $movement$
BEGIN
  IF NEW.from_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.from_location_ref);
  END IF;
  IF NEW.to_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.to_location_ref);
  END IF;
  IF NEW.from_location_ref IS NULL AND NEW.to_location_ref IS NULL THEN
    RAISE EXCEPTION 'person movement requires at least one resolvable BP02 location';
  END IF;
  RETURN NEW;
END
$movement$;
DO $bp02_optional_movement_location_trigger$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_movement_bp02_location_guard ON sw_people.person_movement_event';
    EXECUTE 'CREATE TRIGGER person_movement_bp02_location_guard
      BEFORE INSERT OR UPDATE OF from_location_ref,to_location_ref ON sw_people.person_movement_event
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_movement_locations()';
  END IF;
END
$bp02_optional_movement_location_trigger$;

-- Name reservations created by a person insert must be attributed by the
-- controlled caller. create_person already calls reserve_name with its
-- explicit actor/source/reason; recruitment is handled by the personnel
-- appointment trigger below. Therefore the person insert trigger is removed.
DROP TRIGGER IF EXISTS person_name_registry_sync ON sw_people.person;

-- Completeness is a database invariant even when canonical name registration
-- is performed separately by the controlled, provenance-aware creation path.
CREATE FUNCTION sw_people.validate_person_name_completeness()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people AS $person_name_complete$
BEGIN
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  RETURN NEW;
END
$person_name_complete$;
CREATE TRIGGER person_name_completeness_guard
BEFORE INSERT OR UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_name_completeness();

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $person_name$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_actor text;
  v_source text;
  v_reason text;
  v_batch bigint;
BEGIN
  IF TG_OP<>'UPDATE' THEN
    RAISE EXCEPTION 'person-name synchronization is only valid for controlled profile updates';
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_source:=COALESCE(NULLIF(current_setting('sw_names.source_ref',true),''),NEW.source_ref);
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_batch:=NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint;
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'person name change requires authenticated actor and reason context';
  END IF;
  v_full_name:=concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)='' OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;
  v_prior:=concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',v_full_name,
    v_source,v_actor,v_reason,v_tick,v_batch);
  IF sw_names.normalize_name(v_prior)<>sw_names.normalize_name(v_full_name) THEN
    -- reserve_name handles canonical predecessor supersession atomically.
    NULL;
  END IF;
  RETURN NEW;
END
$person_name$;
CREATE TRIGGER person_name_registry_sync
AFTER UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_names.sync_person_name();

CREATE FUNCTION sw_police.sync_recruit_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_names,sw_core AS $recruit_name$
DECLARE v_actor text; v_source text; v_tick bigint; v_given text; v_middle text; v_family text;
BEGIN
  SELECT 'principal:'||(NEW.appointment_event_id::text),
         NEW.appointment_source,NEW.appointment_tick,
         p.given_name,p.middle_name,p.family_name
  INTO v_actor,v_source,v_tick,v_given,v_middle,v_family
  FROM sw_people.person p
  WHERE p.person_id=NEW.person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit appointment has no canonical BP03 person'; END IF;
  -- The event stores the actual authorising principal UUID. Prefer it over the
  -- event identifier when present; fail closed if provenance is absent.
  SELECT 'principal:'||(e.attributes->>'authorised_by_principal_id')
  INTO v_actor
  FROM sw_core.simulation_event e
  WHERE e.event_id=NEW.appointment_event_id
    AND NULLIF(e.attributes->>'authorised_by_principal_id','') IS NOT NULL;
  IF v_actor IS NULL THEN RAISE EXCEPTION 'recruit appointment event lacks authorising principal provenance'; END IF;
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',
    concat_ws(' ',NULLIF(btrim(v_given),''),NULLIF(btrim(v_middle),''),NULLIF(btrim(v_family),'')),
    v_source,v_actor,'police recruit appointment',v_tick,NULL);
  RETURN NEW;
END
$recruit_name$;
CREATE TRIGGER recruit_person_name_registry_sync
AFTER INSERT ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.sync_recruit_person_name();



REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.validate_person_routine_location() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.validate_person_movement_locations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.sync_recruit_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_geography_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_game_command;

COMMIT;
))
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION '0056 requires the accepted BP02 operational geography production seed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION '0056 BP02 operational geography row counts differ from the accepted seed';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.state WHERE singleton=1)<>1
     OR EXISTS (SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND (world_tick<>0 OR state<>0)) THEN
    RAISE EXCEPTION '0056 requires exactly one stopped runtime singleton at world tick zero';
  END IF;
  -- BP03 routine/movement relations are optional in this minimal opening
  -- fixture. If present, they must be empty before provenance backfill.
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_routine)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person routines are recorded';
    END IF;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_movement_event)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person movement is recorded';
    END IF;
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_runtime.bp02_identity_map'
      INTO existing_identity_count;
    IF existing_identity_count<>4914 THEN
      RAISE EXCEPTION '0056 found an existing BP02 identity map with % rows; expected 4914',
        existing_identity_count;
    END IF;
  END IF;
END
$preflight$;

CREATE TABLE IF NOT EXISTS sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX IF NOT EXISTS bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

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
SELECT 'bp02_district',d.source_id,d.source_id,3,
       d.name,NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,
       n.name,'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,
       p.source_id,'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,
       r.name,NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,
       n.source_id,NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,
       s.source_id,'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,
       a.source_id,NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind
FROM bp02_identity_seed
ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION '0056 found an existing runtime identity with a conflicting BP02 entity kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id
ON CONFLICT (bp02_table,bp02_source_id) DO NOTHING;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION '0056 BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION '0056 BP02 identity hierarchy has an unresolved parent reference';
  END IF;
END
$map_check$;

-- Geography names use an explicit transaction-local actor/reason context.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

-- Parent hierarchy is resolved to the same runtime identity graph:
-- city -> district -> neighbourhood -> parcel -> address;
-- city -> road -> segment; access points and junctions are city children.
SELECT set_config('sw_names.actor_ref','migration:0056',true);
SELECT set_config('sw_names.reason','BP02 authoritative runtime identity bridge',true);
SELECT set_config('sw_names.source_ref','BP02:0056:identity-bridge',true);
-- Install the corrected name-sync rule before seeding version rows.
-- This prevents technical SWN/SWS identifiers being treated as proper names.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.name ~ '^SW[A-Z]-'
     OR NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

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
    RAISE EXCEPTION '0056 runtime geography version count mismatch: expected %, got %',v_expected,v_actual;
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
    RAISE EXCEPTION '0056 found a conflicting pre-existing canonical geography version';
  END IF;
END
$version_check$;

-- Every location used by person routines and movement now resolves to a
-- canonical BP02 source identity; no free-form or guessed location strings.
CREATE OR REPLACE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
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

CREATE FUNCTION sw_people.validate_person_routine_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $routine$
BEGIN
  PERFORM sw_runtime.resolve_bp02_location(NEW.location_ref);
  RETURN NEW;
END
$routine$;
DO $bp02_optional_person_location_triggers$
BEGIN
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_routine_bp02_location_guard ON sw_people.person_routine';
    EXECUTE 'CREATE TRIGGER person_routine_bp02_location_guard
      BEFORE INSERT OR UPDATE OF location_ref ON sw_people.person_routine
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_routine_location()';
  END IF;
END
$bp02_optional_person_location_triggers$;

CREATE FUNCTION sw_people.validate_person_movement_locations()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $movement$
BEGIN
  IF NEW.from_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.from_location_ref);
  END IF;
  IF NEW.to_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.to_location_ref);
  END IF;
  IF NEW.from_location_ref IS NULL AND NEW.to_location_ref IS NULL THEN
    RAISE EXCEPTION 'person movement requires at least one resolvable BP02 location';
  END IF;
  RETURN NEW;
END
$movement$;
DO $bp02_optional_movement_location_trigger$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_movement_bp02_location_guard ON sw_people.person_movement_event';
    EXECUTE 'CREATE TRIGGER person_movement_bp02_location_guard
      BEFORE INSERT OR UPDATE OF from_location_ref,to_location_ref ON sw_people.person_movement_event
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_movement_locations()';
  END IF;
END
$bp02_optional_movement_location_trigger$;

-- Name reservations created by a person insert must be attributed by the
-- controlled caller. create_person already calls reserve_name with its
-- explicit actor/source/reason; recruitment is handled by the personnel
-- appointment trigger below. Therefore the person insert trigger is removed.
DROP TRIGGER IF EXISTS person_name_registry_sync ON sw_people.person;

-- Completeness is a database invariant even when canonical name registration
-- is performed separately by the controlled, provenance-aware creation path.
CREATE FUNCTION sw_people.validate_person_name_completeness()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people AS $person_name_complete$
BEGIN
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  RETURN NEW;
END
$person_name_complete$;
CREATE TRIGGER person_name_completeness_guard
BEFORE INSERT OR UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_name_completeness();

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $person_name$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_actor text;
  v_source text;
  v_reason text;
  v_batch bigint;
BEGIN
  IF TG_OP<>'UPDATE' THEN
    RAISE EXCEPTION 'person-name synchronization is only valid for controlled profile updates';
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_source:=COALESCE(NULLIF(current_setting('sw_names.source_ref',true),''),NEW.source_ref);
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_batch:=NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint;
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'person name change requires authenticated actor and reason context';
  END IF;
  v_full_name:=concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)='' OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;
  v_prior:=concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',v_full_name,
    v_source,v_actor,v_reason,v_tick,v_batch);
  IF sw_names.normalize_name(v_prior)<>sw_names.normalize_name(v_full_name) THEN
    -- reserve_name handles canonical predecessor supersession atomically.
    NULL;
  END IF;
  RETURN NEW;
END
$person_name$;
CREATE TRIGGER person_name_registry_sync
AFTER UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_names.sync_person_name();

CREATE FUNCTION sw_police.sync_recruit_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_names,sw_core AS $recruit_name$
DECLARE v_actor text; v_source text; v_tick bigint; v_given text; v_middle text; v_family text;
BEGIN
  SELECT 'principal:'||(NEW.appointment_event_id::text),
         NEW.appointment_source,NEW.appointment_tick,
         p.given_name,p.middle_name,p.family_name
  INTO v_actor,v_source,v_tick,v_given,v_middle,v_family
  FROM sw_people.person p
  WHERE p.person_id=NEW.person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit appointment has no canonical BP03 person'; END IF;
  -- The event stores the actual authorising principal UUID. Prefer it over the
  -- event identifier when present; fail closed if provenance is absent.
  SELECT 'principal:'||(e.attributes->>'authorised_by_principal_id')
  INTO v_actor
  FROM sw_core.simulation_event e
  WHERE e.event_id=NEW.appointment_event_id
    AND NULLIF(e.attributes->>'authorised_by_principal_id','') IS NOT NULL;
  IF v_actor IS NULL THEN RAISE EXCEPTION 'recruit appointment event lacks authorising principal provenance'; END IF;
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',
    concat_ws(' ',NULLIF(btrim(v_given),''),NULLIF(btrim(v_middle),''),NULLIF(btrim(v_family),'')),
    v_source,v_actor,'police recruit appointment',v_tick,NULL);
  RETURN NEW;
END
$recruit_name$;
CREATE TRIGGER recruit_person_name_registry_sync
AFTER INSERT ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.sync_recruit_person_name();



REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.validate_person_routine_location() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.validate_person_movement_locations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.sync_recruit_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_geography_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_game_command;

COMMIT;

      ))
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION '0056 requires the accepted BP02 operational geography production seed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION '0056 BP02 operational geography row counts differ from the accepted seed';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.state WHERE singleton=1)<>1
     OR EXISTS (SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND (world_tick<>0 OR state<>0)) THEN
    RAISE EXCEPTION '0056 requires exactly one stopped runtime singleton at world tick zero';
  END IF;
  -- BP03 routine/movement relations are optional in this minimal opening
  -- fixture. If present, they must be empty before provenance backfill.
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_routine)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person routines are recorded';
    END IF;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_movement_event)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person movement is recorded';
    END IF;
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_runtime.bp02_identity_map'
      INTO existing_identity_count;
    IF existing_identity_count<>4914 THEN
      RAISE EXCEPTION '0056 found an existing BP02 identity map with % rows; expected 4914',
        existing_identity_count;
    END IF;
  END IF;
END
$preflight$;

CREATE TABLE IF NOT EXISTS sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX IF NOT EXISTS bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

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
SELECT 'bp02_district',d.source_id,d.source_id,3,
       d.name,NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,
       n.name,'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,
       p.source_id,'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,
       r.name,NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,
       n.source_id,NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,
       s.source_id,'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,
       a.source_id,NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind
FROM bp02_identity_seed
ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION '0056 found an existing runtime identity with a conflicting BP02 entity kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id
ON CONFLICT (bp02_table,bp02_source_id) DO NOTHING;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION '0056 BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION '0056 BP02 identity hierarchy has an unresolved parent reference';
  END IF;
END
$map_check$;

-- Geography names use an explicit transaction-local actor/reason context.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

-- Parent hierarchy is resolved to the same runtime identity graph:
-- city -> district -> neighbourhood -> parcel -> address;
-- city -> road -> segment; access points and junctions are city children.
SELECT set_config('sw_names.actor_ref','migration:0056',true);
SELECT set_config('sw_names.reason','BP02 authoritative runtime identity bridge',true);
SELECT set_config('sw_names.source_ref','BP02:0056:identity-bridge',true);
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
    RAISE EXCEPTION '0056 runtime geography version count mismatch: expected %, got %',v_expected,v_actual;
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
    RAISE EXCEPTION '0056 found a conflicting pre-existing canonical geography version';
  END IF;
END
$version_check$;

-- Every location used by person routines and movement now resolves to a
-- canonical BP02 source identity; no free-form or guessed location strings.
CREATE OR REPLACE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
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

CREATE FUNCTION sw_people.validate_person_routine_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $routine$
BEGIN
  PERFORM sw_runtime.resolve_bp02_location(NEW.location_ref);
  RETURN NEW;
END
$routine$;
DO $bp02_optional_person_location_triggers$
BEGIN
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_routine_bp02_location_guard ON sw_people.person_routine';
    EXECUTE 'CREATE TRIGGER person_routine_bp02_location_guard
      BEFORE INSERT OR UPDATE OF location_ref ON sw_people.person_routine
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_routine_location()';
  END IF;
END
$bp02_optional_person_location_triggers$;

CREATE FUNCTION sw_people.validate_person_movement_locations()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $movement$
BEGIN
  IF NEW.from_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.from_location_ref);
  END IF;
  IF NEW.to_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.to_location_ref);
  END IF;
  IF NEW.from_location_ref IS NULL AND NEW.to_location_ref IS NULL THEN
    RAISE EXCEPTION 'person movement requires at least one resolvable BP02 location';
  END IF;
  RETURN NEW;
END
$movement$;
DO $bp02_optional_movement_location_trigger$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_movement_bp02_location_guard ON sw_people.person_movement_event';
    EXECUTE 'CREATE TRIGGER person_movement_bp02_location_guard
      BEFORE INSERT OR UPDATE OF from_location_ref,to_location_ref ON sw_people.person_movement_event
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_movement_locations()';
  END IF;
END
$bp02_optional_movement_location_trigger$;

-- Name reservations created by a person insert must be attributed by the
-- controlled caller. create_person already calls reserve_name with its
-- explicit actor/source/reason; recruitment is handled by the personnel
-- appointment trigger below. Therefore the person insert trigger is removed.
DROP TRIGGER IF EXISTS person_name_registry_sync ON sw_people.person;

-- Completeness is a database invariant even when canonical name registration
-- is performed separately by the controlled, provenance-aware creation path.
CREATE FUNCTION sw_people.validate_person_name_completeness()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people AS $person_name_complete$
BEGIN
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  RETURN NEW;
END
$person_name_complete$;
CREATE TRIGGER person_name_completeness_guard
BEFORE INSERT OR UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_name_completeness();

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $person_name$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_actor text;
  v_source text;
  v_reason text;
  v_batch bigint;
BEGIN
  IF TG_OP<>'UPDATE' THEN
    RAISE EXCEPTION 'person-name synchronization is only valid for controlled profile updates';
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_source:=COALESCE(NULLIF(current_setting('sw_names.source_ref',true),''),NEW.source_ref);
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_batch:=NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint;
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'person name change requires authenticated actor and reason context';
  END IF;
  v_full_name:=concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)='' OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;
  v_prior:=concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',v_full_name,
    v_source,v_actor,v_reason,v_tick,v_batch);
  IF sw_names.normalize_name(v_prior)<>sw_names.normalize_name(v_full_name) THEN
    -- reserve_name handles canonical predecessor supersession atomically.
    NULL;
  END IF;
  RETURN NEW;
END
$person_name$;
CREATE TRIGGER person_name_registry_sync
AFTER UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_names.sync_person_name();

CREATE FUNCTION sw_police.sync_recruit_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_names,sw_core AS $recruit_name$
DECLARE v_actor text; v_source text; v_tick bigint; v_given text; v_middle text; v_family text;
BEGIN
  SELECT 'principal:'||(NEW.appointment_event_id::text),
         NEW.appointment_source,NEW.appointment_tick,
         p.given_name,p.middle_name,p.family_name
  INTO v_actor,v_source,v_tick,v_given,v_middle,v_family
  FROM sw_people.person p
  WHERE p.person_id=NEW.person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit appointment has no canonical BP03 person'; END IF;
  -- The event stores the actual authorising principal UUID. Prefer it over the
  -- event identifier when present; fail closed if provenance is absent.
  SELECT 'principal:'||(e.attributes->>'authorised_by_principal_id')
  INTO v_actor
  FROM sw_core.simulation_event e
  WHERE e.event_id=NEW.appointment_event_id
    AND NULLIF(e.attributes->>'authorised_by_principal_id','') IS NOT NULL;
  IF v_actor IS NULL THEN RAISE EXCEPTION 'recruit appointment event lacks authorising principal provenance'; END IF;
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',
    concat_ws(' ',NULLIF(btrim(v_given),''),NULLIF(btrim(v_middle),''),NULLIF(btrim(v_family),'')),
    v_source,v_actor,'police recruit appointment',v_tick,NULL);
  RETURN NEW;
END
$recruit_name$;
CREATE TRIGGER recruit_person_name_registry_sync
AFTER INSERT ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.sync_recruit_person_name();



REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.validate_person_routine_location() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.validate_person_movement_locations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.sync_recruit_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_geography_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_game_command;

COMMIT;

      ))
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION '0056 requires the accepted BP02 operational geography production seed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION '0056 BP02 operational geography row counts differ from the accepted seed';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.state WHERE singleton=1)<>1
     OR EXISTS (SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND (world_tick<>0 OR state<>0)) THEN
    RAISE EXCEPTION '0056 requires exactly one stopped runtime singleton at world tick zero';
  END IF;
  -- BP03 routine/movement relations are optional in this minimal opening
  -- fixture. If present, they must be empty before provenance backfill.
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_routine)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person routines are recorded';
    END IF;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_movement_event)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person movement is recorded';
    END IF;
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_runtime.bp02_identity_map'
      INTO existing_identity_count;
    IF existing_identity_count<>4914 THEN
      RAISE EXCEPTION '0056 found an existing BP02 identity map with % rows; expected 4914',
        existing_identity_count;
    END IF;
  END IF;
END
$preflight$;

CREATE TABLE IF NOT EXISTS sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX IF NOT EXISTS bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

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
SELECT 'bp02_district',d.source_id,d.source_id,3,
       d.name,NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,
       n.name,'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,
       p.source_id,'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,
       r.name,NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,
       n.source_id,NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,
       s.source_id,'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,
       a.source_id,NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind
FROM bp02_identity_seed
ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION '0056 found an existing runtime identity with a conflicting BP02 entity kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id
ON CONFLICT (bp02_table,bp02_source_id) DO NOTHING;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION '0056 BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION '0056 BP02 identity hierarchy has an unresolved parent reference';
  END IF;
END
$map_check$;

-- Geography names use an explicit transaction-local actor/reason context.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

-- Parent hierarchy is resolved to the same runtime identity graph:
-- city -> district -> neighbourhood -> parcel -> address;
-- city -> road -> segment; access points and junctions are city children.
SELECT set_config('sw_names.actor_ref','migration:0056',true);
SELECT set_config('sw_names.reason','BP02 authoritative runtime identity bridge',true);
SELECT set_config('sw_names.source_ref','BP02:0056:identity-bridge',true);
-- Install the corrected name-sync rule before seeding version rows.
-- This prevents technical SWN/SWS identifiers being treated as proper names.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.name ~ '^SW[A-Z]-'
     OR NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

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
    RAISE EXCEPTION '0056 runtime geography version count mismatch: expected %, got %',v_expected,v_actual;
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
    RAISE EXCEPTION '0056 found a conflicting pre-existing canonical geography version';
  END IF;
END
$version_check$;

-- Every location used by person routines and movement now resolves to a
-- canonical BP02 source identity; no free-form or guessed location strings.
CREATE OR REPLACE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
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

CREATE FUNCTION sw_people.validate_person_routine_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $routine$
BEGIN
  PERFORM sw_runtime.resolve_bp02_location(NEW.location_ref);
  RETURN NEW;
END
$routine$;
DO $bp02_optional_person_location_triggers$
BEGIN
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_routine_bp02_location_guard ON sw_people.person_routine';
    EXECUTE 'CREATE TRIGGER person_routine_bp02_location_guard
      BEFORE INSERT OR UPDATE OF location_ref ON sw_people.person_routine
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_routine_location()';
  END IF;
END
$bp02_optional_person_location_triggers$;

CREATE FUNCTION sw_people.validate_person_movement_locations()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $movement$
BEGIN
  IF NEW.from_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.from_location_ref);
  END IF;
  IF NEW.to_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.to_location_ref);
  END IF;
  IF NEW.from_location_ref IS NULL AND NEW.to_location_ref IS NULL THEN
    RAISE EXCEPTION 'person movement requires at least one resolvable BP02 location';
  END IF;
  RETURN NEW;
END
$movement$;
DO $bp02_optional_movement_location_trigger$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_movement_bp02_location_guard ON sw_people.person_movement_event';
    EXECUTE 'CREATE TRIGGER person_movement_bp02_location_guard
      BEFORE INSERT OR UPDATE OF from_location_ref,to_location_ref ON sw_people.person_movement_event
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_movement_locations()';
  END IF;
END
$bp02_optional_movement_location_trigger$;

-- Name reservations created by a person insert must be attributed by the
-- controlled caller. create_person already calls reserve_name with its
-- explicit actor/source/reason; recruitment is handled by the personnel
-- appointment trigger below. Therefore the person insert trigger is removed.
DROP TRIGGER IF EXISTS person_name_registry_sync ON sw_people.person;

-- Completeness is a database invariant even when canonical name registration
-- is performed separately by the controlled, provenance-aware creation path.
CREATE FUNCTION sw_people.validate_person_name_completeness()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people AS $person_name_complete$
BEGIN
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  RETURN NEW;
END
$person_name_complete$;
CREATE TRIGGER person_name_completeness_guard
BEFORE INSERT OR UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_name_completeness();

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $person_name$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_actor text;
  v_source text;
  v_reason text;
  v_batch bigint;
BEGIN
  IF TG_OP<>'UPDATE' THEN
    RAISE EXCEPTION 'person-name synchronization is only valid for controlled profile updates';
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_source:=COALESCE(NULLIF(current_setting('sw_names.source_ref',true),''),NEW.source_ref);
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_batch:=NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint;
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'person name change requires authenticated actor and reason context';
  END IF;
  v_full_name:=concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)='' OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;
  v_prior:=concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',v_full_name,
    v_source,v_actor,v_reason,v_tick,v_batch);
  IF sw_names.normalize_name(v_prior)<>sw_names.normalize_name(v_full_name) THEN
    -- reserve_name handles canonical predecessor supersession atomically.
    NULL;
  END IF;
  RETURN NEW;
END
$person_name$;
CREATE TRIGGER person_name_registry_sync
AFTER UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_names.sync_person_name();

CREATE FUNCTION sw_police.sync_recruit_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_names,sw_core AS $recruit_name$
DECLARE v_actor text; v_source text; v_tick bigint; v_given text; v_middle text; v_family text;
BEGIN
  SELECT 'principal:'||(NEW.appointment_event_id::text),
         NEW.appointment_source,NEW.appointment_tick,
         p.given_name,p.middle_name,p.family_name
  INTO v_actor,v_source,v_tick,v_given,v_middle,v_family
  FROM sw_people.person p
  WHERE p.person_id=NEW.person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit appointment has no canonical BP03 person'; END IF;
  -- The event stores the actual authorising principal UUID. Prefer it over the
  -- event identifier when present; fail closed if provenance is absent.
  SELECT 'principal:'||(e.attributes->>'authorised_by_principal_id')
  INTO v_actor
  FROM sw_core.simulation_event e
  WHERE e.event_id=NEW.appointment_event_id
    AND NULLIF(e.attributes->>'authorised_by_principal_id','') IS NOT NULL;
  IF v_actor IS NULL THEN RAISE EXCEPTION 'recruit appointment event lacks authorising principal provenance'; END IF;
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',
    concat_ws(' ',NULLIF(btrim(v_given),''),NULLIF(btrim(v_middle),''),NULLIF(btrim(v_family),'')),
    v_source,v_actor,'police recruit appointment',v_tick,NULL);
  RETURN NEW;
END
$recruit_name$;
CREATE TRIGGER recruit_person_name_registry_sync
AFTER INSERT ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.sync_recruit_person_name();



REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.validate_person_routine_location() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.validate_person_movement_locations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.sync_recruit_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_geography_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_game_command;

COMMIT;

      ))
      AND record_counts->>'districts'='8'
      AND record_counts->>'neighbourhoods'='24'
      AND record_counts->>'parcels'='420'
      AND record_counts->>'roads'='42'
      AND record_counts->>'network_nodes'='367'
      AND record_counts->>'road_segments'='685'
      AND record_counts->>'addresses'='420'
      AND record_counts->>'access_points'='2948'
  ) THEN
    RAISE EXCEPTION '0056 requires the accepted BP02 operational geography production seed';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_district)<>8
     OR (SELECT count(*) FROM sw_geo.bp02_neighbourhood)<>24
     OR (SELECT count(*) FROM sw_geo.bp02_parcel)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_road)<>42
     OR (SELECT count(*) FROM sw_geo.bp02_node)<>367
     OR (SELECT count(*) FROM sw_geo.bp02_segment)<>685
     OR (SELECT count(*) FROM sw_geo.bp02_address)<>420
     OR (SELECT count(*) FROM sw_geo.bp02_access_point)<>2948 THEN
    RAISE EXCEPTION '0056 BP02 operational geography row counts differ from the accepted seed';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.state WHERE singleton=1)<>1
     OR EXISTS (SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND (world_tick<>0 OR state<>0)) THEN
    RAISE EXCEPTION '0056 requires exactly one stopped runtime singleton at world tick zero';
  END IF;
  -- BP03 routine/movement relations are optional in this minimal opening
  -- fixture. If present, they must be empty before provenance backfill.
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_routine)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person routines are recorded';
    END IF;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person_movement_event)'
      INTO has_population_activity;
    IF has_population_activity THEN
      RAISE EXCEPTION '0056 must be installed before person movement is recorded';
    END IF;
  END IF;
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_runtime.bp02_identity_map'
      INTO existing_identity_count;
    IF existing_identity_count<>4914 THEN
      RAISE EXCEPTION '0056 found an existing BP02 identity map with % rows; expected 4914',
        existing_identity_count;
    END IF;
  END IF;
END
$preflight$;

CREATE TABLE IF NOT EXISTS sw_runtime.bp02_identity_map (
  bp02_table text NOT NULL CHECK (bp02_table IN (
    'bp02_district','bp02_neighbourhood','bp02_parcel','bp02_road',
    'bp02_node','bp02_segment','bp02_address','bp02_access_point'
  )),
  bp02_source_id text NOT NULL CHECK (length(btrim(bp02_source_id)) BETWEEN 1 AND 200),
  spatial_id integer NOT NULL UNIQUE REFERENCES sw_geo.entity(spatial_id),
  mapped_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY (bp02_table,bp02_source_id)
);
CREATE INDEX IF NOT EXISTS bp02_identity_map_spatial_idx ON sw_runtime.bp02_identity_map(spatial_id);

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
SELECT 'bp02_district',d.source_id,d.source_id,3,
       d.name,NULL,NULL,'SW-GEO-V1:district:'||d.source_id
FROM sw_geo.bp02_district d
UNION ALL
SELECT 'bp02_neighbourhood',n.source_id,n.source_id,4,
       n.name,'bp02_district',n.district_source_id,'SW-GEO-V1:neighbourhood:'||n.source_id
FROM sw_geo.bp02_neighbourhood n
UNION ALL
SELECT 'bp02_parcel',p.source_id,'bp02:bp02_parcel:'||p.source_id,6,
       p.source_id,'bp02_neighbourhood',p.record->>'neighbourhood_id','BP02:bp02_parcel:'||p.source_id
FROM sw_geo.bp02_parcel p
UNION ALL
SELECT 'bp02_road',r.source_id,r.source_id,7,
       r.name,NULL,NULL,'SW-GEO-V1:road:'||r.source_id
FROM sw_geo.bp02_road r
UNION ALL
SELECT 'bp02_node',n.source_id,'bp02:bp02_node:'||n.source_id,8,
       n.source_id,NULL,NULL,'BP02:bp02_node:'||n.source_id
FROM sw_geo.bp02_node n
UNION ALL
SELECT 'bp02_segment',s.source_id,'bp02:bp02_segment:'||s.source_id,9,
       s.source_id,'bp02_road',s.road_source_id,'BP02:bp02_segment:'||s.source_id
FROM sw_geo.bp02_segment s
UNION ALL
SELECT 'bp02_address',a.source_id,'bp02:bp02_address:'||a.source_id,11,
       COALESCE(a.record #>> '{source_address_attributes,address_label}',a.source_id),'bp02_parcel',a.parcel_source_id,'BP02:bp02_address:'||a.source_id
FROM sw_geo.bp02_address a
UNION ALL
SELECT 'bp02_access_point',a.source_id,'bp02:bp02_access_point:'||a.source_id,10,
       a.source_id,NULL,NULL,'BP02:bp02_access_point:'||a.source_id
FROM sw_geo.bp02_access_point a;

INSERT INTO sw_geo.entity(entity_code,kind)
SELECT entity_code,entity_kind
FROM bp02_identity_seed
ORDER BY entity_code
ON CONFLICT (entity_code) DO NOTHING;

DO $identity_check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    JOIN sw_geo.entity e ON e.entity_code=s.entity_code
    WHERE e.kind<>s.entity_kind
  ) THEN
    RAISE EXCEPTION '0056 found an existing runtime identity with a conflicting BP02 entity kind';
  END IF;
END
$identity_check$;

INSERT INTO sw_runtime.bp02_identity_map(bp02_table,bp02_source_id,spatial_id)
SELECT s.bp02_table,s.bp02_source_id,e.spatial_id
FROM bp02_identity_seed s
JOIN sw_geo.entity e ON e.entity_code=s.entity_code
ORDER BY s.bp02_table,s.bp02_source_id
ON CONFLICT (bp02_table,bp02_source_id) DO NOTHING;

DO $map_check$
DECLARE v_expected bigint; v_actual bigint;
BEGIN
  SELECT count(*) INTO v_expected FROM bp02_identity_seed;
  SELECT count(*) INTO v_actual FROM sw_runtime.bp02_identity_map;
  IF v_expected<>v_actual THEN
    RAISE EXCEPTION '0056 BP02 identity map count mismatch: expected %, got %',v_expected,v_actual;
  END IF;
  IF EXISTS (
    SELECT 1 FROM bp02_identity_seed s
    LEFT JOIN sw_runtime.bp02_identity_map p
      ON p.bp02_table=s.parent_table AND p.bp02_source_id=s.parent_source_id
    WHERE s.parent_table IS NOT NULL AND p.spatial_id IS NULL
  ) THEN
    RAISE EXCEPTION '0056 BP02 identity hierarchy has an unresolved parent reference';
  END IF;
END
$map_check$;

-- Geography names use an explicit transaction-local actor/reason context.
CREATE OR REPLACE FUNCTION sw_names.sync_geography_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $geo_name$
DECLARE
  v_prior sw_geo.version%ROWTYPE;
  v_actor text;
  v_reason text;
  v_source text;
  v_old_id bigint;
  v_conflict text;
BEGIN
  -- Structured addresses and technical parcel/node/segment/access-point IDs are
  -- stable identities or address labels, not globally reserved proper names.
  -- SW-UNS reservations apply to named districts, neighbourhoods and roads.
  IF NEW.source_ref LIKE 'BP02:bp02_parcel:%'
     OR NEW.source_ref LIKE 'BP02:bp02_node:%'
     OR NEW.source_ref LIKE 'BP02:bp02_segment:%'
     OR NEW.source_ref LIKE 'BP02:bp02_access_point:%'
     OR NEW.source_ref LIKE 'BP02:bp02_address:%' THEN
    RETURN NEW;
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_source:=COALESCE(NEW.source_ref,NULLIF(current_setting('sw_names.source_ref',true),''),
    'geography-version:'||NEW.spatial_id::text);
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'geography name synchronization requires actor and reason context';
  END IF;
  SELECT * INTO v_prior FROM sw_geo.version
  WHERE spatial_id=NEW.spatial_id AND version_no<NEW.version_no
  ORDER BY version_no DESC LIMIT 1;
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
  SELECT r.display_name INTO v_conflict
  FROM sw_names.name_reservation r
  WHERE r.normalized_key<>sw_names.normalize_name(NEW.name)
    AND r.normalized_key % sw_names.normalize_name(NEW.name)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'BP02 named geography % (source %) is a near-duplicate of registered name %; review required',
      NEW.name,NEW.source_ref,v_conflict;
  END IF;
  PERFORM sw_names.reserve_name('GEOGRAPHY',NEW.spatial_id,'canonical',NEW.name,
    v_source,v_actor,v_reason,NEW.effective_from_tick,NULL);
  IF v_prior.spatial_id IS NOT NULL
     AND sw_names.normalize_name(v_prior.name)<>sw_names.normalize_name(NEW.name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
    WHERE entity_type='GEOGRAPHY' AND entity_id=NEW.spatial_id
      AND normalized_key=sw_names.normalize_name(v_prior.name)
      AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',NEW.effective_from_tick,
        v_source,v_actor,v_reason);
    END IF;
  END IF;
  RETURN NEW;
END
$geo_name$;

-- Parent hierarchy is resolved to the same runtime identity graph:
-- city -> district -> neighbourhood -> parcel -> address;
-- city -> road -> segment; access points and junctions are city children.
SELECT set_config('sw_names.actor_ref','migration:0056',true);
SELECT set_config('sw_names.reason','BP02 authoritative runtime identity bridge',true);
SELECT set_config('sw_names.source_ref','BP02:0056:identity-bridge',true);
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
    RAISE EXCEPTION '0056 runtime geography version count mismatch: expected %, got %',v_expected,v_actual;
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
    RAISE EXCEPTION '0056 found a conflicting pre-existing canonical geography version';
  END IF;
END
$version_check$;

-- Every location used by person routines and movement now resolves to a
-- canonical BP02 source identity; no free-form or guessed location strings.
CREATE OR REPLACE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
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

CREATE FUNCTION sw_people.validate_person_routine_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $routine$
BEGIN
  PERFORM sw_runtime.resolve_bp02_location(NEW.location_ref);
  RETURN NEW;
END
$routine$;
DO $bp02_optional_person_location_triggers$
BEGIN
  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_routine_bp02_location_guard ON sw_people.person_routine';
    EXECUTE 'CREATE TRIGGER person_routine_bp02_location_guard
      BEFORE INSERT OR UPDATE OF location_ref ON sw_people.person_routine
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_routine_location()';
  END IF;
END
$bp02_optional_person_location_triggers$;

CREATE FUNCTION sw_people.validate_person_movement_locations()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_geo AS $movement$
BEGIN
  IF NEW.from_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.from_location_ref);
  END IF;
  IF NEW.to_location_ref IS NOT NULL THEN
    PERFORM sw_runtime.resolve_bp02_location(NEW.to_location_ref);
  END IF;
  IF NEW.from_location_ref IS NULL AND NEW.to_location_ref IS NULL THEN
    RAISE EXCEPTION 'person movement requires at least one resolvable BP02 location';
  END IF;
  RETURN NEW;
END
$movement$;
DO $bp02_optional_movement_location_trigger$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS person_movement_bp02_location_guard ON sw_people.person_movement_event';
    EXECUTE 'CREATE TRIGGER person_movement_bp02_location_guard
      BEFORE INSERT OR UPDATE OF from_location_ref,to_location_ref ON sw_people.person_movement_event
      FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_movement_locations()';
  END IF;
END
$bp02_optional_movement_location_trigger$;

-- Name reservations created by a person insert must be attributed by the
-- controlled caller. create_person already calls reserve_name with its
-- explicit actor/source/reason; recruitment is handled by the personnel
-- appointment trigger below. Therefore the person insert trigger is removed.
DROP TRIGGER IF EXISTS person_name_registry_sync ON sw_people.person;

-- Completeness is a database invariant even when canonical name registration
-- is performed separately by the controlled, provenance-aware creation path.
CREATE FUNCTION sw_people.validate_person_name_completeness()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people AS $person_name_complete$
BEGIN
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  RETURN NEW;
END
$person_name_complete$;
CREATE TRIGGER person_name_completeness_guard
BEFORE INSERT OR UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.validate_person_name_completeness();

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_core AS $person_name$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_actor text;
  v_source text;
  v_reason text;
  v_batch bigint;
BEGIN
  IF TG_OP<>'UPDATE' THEN
    RAISE EXCEPTION 'person-name synchronization is only valid for controlled profile updates';
  END IF;
  v_actor:=NULLIF(current_setting('sw_names.actor_ref',true),'');
  v_source:=COALESCE(NULLIF(current_setting('sw_names.source_ref',true),''),NEW.source_ref);
  v_reason:=NULLIF(current_setting('sw_names.reason',true),'');
  v_batch:=NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint;
  IF v_actor IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'person name change requires authenticated actor and reason context';
  END IF;
  v_full_name:=concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)='' OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;
  v_prior:=concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',v_full_name,
    v_source,v_actor,v_reason,v_tick,v_batch);
  IF sw_names.normalize_name(v_prior)<>sw_names.normalize_name(v_full_name) THEN
    -- reserve_name handles canonical predecessor supersession atomically.
    NULL;
  END IF;
  RETURN NEW;
END
$person_name$;
CREATE TRIGGER person_name_registry_sync
AFTER UPDATE OF given_name,middle_name,family_name ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_names.sync_person_name();

CREATE FUNCTION sw_police.sync_recruit_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_names,sw_core AS $recruit_name$
DECLARE v_actor text; v_source text; v_tick bigint; v_given text; v_middle text; v_family text;
BEGIN
  SELECT 'principal:'||(NEW.appointment_event_id::text),
         NEW.appointment_source,NEW.appointment_tick,
         p.given_name,p.middle_name,p.family_name
  INTO v_actor,v_source,v_tick,v_given,v_middle,v_family
  FROM sw_people.person p
  WHERE p.person_id=NEW.person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit appointment has no canonical BP03 person'; END IF;
  -- The event stores the actual authorising principal UUID. Prefer it over the
  -- event identifier when present; fail closed if provenance is absent.
  SELECT 'principal:'||(e.attributes->>'authorised_by_principal_id')
  INTO v_actor
  FROM sw_core.simulation_event e
  WHERE e.event_id=NEW.appointment_event_id
    AND NULLIF(e.attributes->>'authorised_by_principal_id','') IS NOT NULL;
  IF v_actor IS NULL THEN RAISE EXCEPTION 'recruit appointment event lacks authorising principal provenance'; END IF;
  PERFORM sw_names.reserve_name('PERSON',NEW.person_id,'canonical',
    concat_ws(' ',NULLIF(btrim(v_given),''),NULLIF(btrim(v_middle),''),NULLIF(btrim(v_family),'')),
    v_source,v_actor,'police recruit appointment',v_tick,NULL);
  RETURN NEW;
END
$recruit_name$;
CREATE TRIGGER recruit_person_name_registry_sync
AFTER INSERT ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.sync_recruit_person_name();



REVOKE ALL ON sw_runtime.bp02_identity_map FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.bp02_identity_map TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_bp02_location(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.resolve_bp02_location(text) TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.validate_person_routine_location() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.validate_person_movement_locations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.sync_recruit_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_person_name() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.sync_geography_name() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_game_command;

COMMIT;
