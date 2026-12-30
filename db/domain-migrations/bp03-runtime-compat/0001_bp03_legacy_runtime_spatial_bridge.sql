-- BP03 runtime compatibility bridge for the pre-existing live-game schema.
-- Additive only: legacy routine/movement tables, rows, IDs and writer signatures remain intact.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_people.person_movement_event') IS NULL
     OR to_regclass('sw_people.person_routine') IS NULL
     OR to_regclass('sw_runtime.bp02_identity_map') IS NULL
     OR to_regprocedure('sw_runtime.resolve_bp02_location(text)') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL THEN
    RAISE EXCEPTION 'BP03 runtime compatibility requires the legacy BP03 tables, BP02 identity map/resolver and runtime state';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_people.resolve_bp03_runtime_location(p_location_ref text)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, sw_people, sw_runtime
AS $fn$
DECLARE v_ref text;
BEGIN
  IF p_location_ref IS NULL OR length(btrim(p_location_ref))=0 THEN
    RAISE EXCEPTION 'BP03 runtime location reference is required';
  END IF;
  IF left(p_location_ref,4)='SWN-' THEN
    v_ref := 'bp02:bp02_node:' || p_location_ref;
  ELSE
    v_ref := p_location_ref;
  END IF;
  RETURN sw_runtime.resolve_bp02_location(v_ref);
END
$fn$;
REVOKE ALL ON FUNCTION sw_people.resolve_bp03_runtime_location(text) FROM PUBLIC;

CREATE TABLE IF NOT EXISTS sw_people.person_movement_spatial_identity (
  movement_id bigint PRIMARY KEY
    REFERENCES sw_people.person_movement_event(movement_id) ON DELETE RESTRICT,
  from_spatial_id integer NOT NULL
    REFERENCES sw_runtime.bp02_identity_map(spatial_id) ON DELETE RESTRICT,
  to_spatial_id integer NOT NULL
    REFERENCES sw_runtime.bp02_identity_map(spatial_id) ON DELETE RESTRICT,
  resolved_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (from_spatial_id<>to_spatial_id)
);

CREATE TABLE IF NOT EXISTS sw_people.person_routine_spatial_identity (
  routine_id bigint PRIMARY KEY
    REFERENCES sw_people.person_routine(routine_id) ON DELETE RESTRICT,
  location_spatial_id integer NOT NULL
    REFERENCES sw_runtime.bp02_identity_map(spatial_id) ON DELETE RESTRICT,
  resolved_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

-- Backfill only the new sidecar tables. The 68 immutable movement rows are never updated.
INSERT INTO sw_people.person_movement_spatial_identity(movement_id,from_spatial_id,to_spatial_id)
SELECT m.movement_id,
       sw_people.resolve_bp03_runtime_location(m.from_location_ref),
       sw_people.resolve_bp03_runtime_location(m.to_location_ref)
FROM sw_people.person_movement_event m
ON CONFLICT (movement_id) DO NOTHING;

INSERT INTO sw_people.person_routine_spatial_identity(routine_id,location_spatial_id)
SELECT r.routine_id,sw_people.resolve_bp03_runtime_location(r.location_ref)
FROM sw_people.person_routine r
ON CONFLICT (routine_id) DO NOTHING;

DO $backfill_check$
DECLARE v_movement_count bigint; v_mapping_count bigint; v_tick bigint;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT count(*) INTO v_movement_count FROM sw_people.person_movement_event;
  SELECT count(*) INTO v_mapping_count FROM sw_people.person_movement_spatial_identity;
  IF v_movement_count<>v_mapping_count THEN
    RAISE EXCEPTION 'BP03 movement spatial backfill incomplete: % source rows, % mapped rows',
      v_movement_count,v_mapping_count;
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_people.person_routine r
    LEFT JOIN sw_people.person_routine_spatial_identity x USING(routine_id)
    WHERE x.routine_id IS NULL
  ) THEN
    RAISE EXCEPTION 'BP03 routine spatial backfill incomplete';
  END IF;
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>v_tick THEN
    RAISE EXCEPTION 'BP03 runtime compatibility changed the canonical world tick';
  END IF;
END
$backfill_check$;

CREATE OR REPLACE FUNCTION sw_people.capture_person_movement_spatial_identity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, sw_people, sw_runtime
AS $fn$
BEGIN
  INSERT INTO sw_people.person_movement_spatial_identity(
    movement_id,from_spatial_id,to_spatial_id
  ) VALUES (
    NEW.movement_id,
    sw_people.resolve_bp03_runtime_location(NEW.from_location_ref),
    sw_people.resolve_bp03_runtime_location(NEW.to_location_ref)
  );
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION sw_people.capture_person_movement_spatial_identity() FROM PUBLIC;

CREATE OR REPLACE FUNCTION sw_people.capture_person_routine_spatial_identity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, sw_people, sw_runtime
AS $fn$
BEGIN
  INSERT INTO sw_people.person_routine_spatial_identity(routine_id,location_spatial_id)
  VALUES (
    NEW.routine_id,
    sw_people.resolve_bp03_runtime_location(NEW.location_ref)
  );
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION sw_people.capture_person_routine_spatial_identity() FROM PUBLIC;

DROP TRIGGER IF EXISTS person_movement_spatial_identity_capture ON sw_people.person_movement_event;
CREATE TRIGGER person_movement_spatial_identity_capture
AFTER INSERT ON sw_people.person_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_people.capture_person_movement_spatial_identity();

DROP TRIGGER IF EXISTS person_routine_spatial_identity_capture ON sw_people.person_routine;
CREATE TRIGGER person_routine_spatial_identity_capture
AFTER INSERT ON sw_people.person_routine
FOR EACH ROW EXECUTE FUNCTION sw_people.capture_person_routine_spatial_identity();

CREATE OR REPLACE VIEW sw_people.person_movement_event_bp03_compat AS
SELECT m.movement_id,m.person_id,m.from_location_ref,x.from_spatial_id,
       m.to_location_ref,x.to_spatial_id,m.movement_kind,m.travel_mode,
       m.confidence,m.occurred_tick AS effective_tick,m.recorded_tick,
       m.source_ref,m.actor_ref,m.reason,m.event_id,m.recorded_at
FROM sw_people.person_movement_event m
JOIN sw_people.person_movement_spatial_identity x USING(movement_id);

CREATE OR REPLACE VIEW sw_people.person_routine_bp03_compat AS
SELECT r.routine_id,r.person_id,r.routine_code AS routine_kind,r.location_ref,
       x.location_spatial_id,r.schedule_spec AS schedule,
       r.valid_from_tick AS effective_tick,r.valid_to_tick AS end_tick,
       r.supersedes_routine_id,r.source_ref,r.actor_ref,r.reason,
       r.event_id,r.recorded_tick,r.recorded_at
FROM sw_people.person_routine r
JOIN sw_people.person_routine_spatial_identity x USING(routine_id);

GRANT SELECT ON sw_people.person_movement_event_bp03_compat,
                sw_people.person_routine_bp03_compat
TO sw_game_readonly, sw_game_command;

CREATE TABLE IF NOT EXISTS sw_people.bp03_runtime_compatibility_migration (
  migration_version integer PRIMARY KEY,
  migration_name text NOT NULL,
  installed_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
INSERT INTO sw_people.bp03_runtime_compatibility_migration(migration_version,migration_name)
VALUES (1,'additive legacy BP03 routine/movement spatial identity bridge')
ON CONFLICT (migration_version) DO NOTHING;

DO $final$
DECLARE v_tick bigint; v_movement_count bigint; v_mapping_count bigint;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT count(*) INTO v_movement_count FROM sw_people.person_movement_event;
  SELECT count(*) INTO v_mapping_count FROM sw_people.person_movement_spatial_identity;
  IF v_movement_count<>68 OR v_mapping_count<>68 THEN
    RAISE EXCEPTION 'live runtime preservation guard expected 68 movement rows; found % rows and % mappings',
      v_movement_count,v_mapping_count;
  END IF;
  IF v_tick<>68 THEN
    RAISE EXCEPTION 'live runtime preservation guard expected tick 68; found %',v_tick;
  END IF;
END
$final$;

COMMIT;
