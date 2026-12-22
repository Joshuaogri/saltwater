-- BP35 runtime singleton and canonical event envelope.
-- BP02 geography and BP03 person records remain owned by their respective blueprints.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
CREATE ROLE sw_runtime_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_runtime_owner TO sw_migration_executor WITH INHERIT FALSE, SET TRUE;
RESET ROLE;

SET LOCAL ROLE sw_core_owner;
CREATE TABLE sw_core.event_type (
  event_type_id smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_code text NOT NULL UNIQUE CHECK(event_code ~ '^[A-Z][A-Z0-9_]{1,63}$'),
  description text NOT NULL CHECK(length(btrim(description)) BETWEEN 1 AND 240),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_core.simulation_event (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_type_id smallint NOT NULL REFERENCES sw_core.event_type(event_type_id) ON DELETE RESTRICT,
  occurred_at timestamptz NOT NULL,
  world_tick bigint NOT NULL CHECK(world_tick>=0),
  causation_event_id bigint REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  correlation_id uuid,
  idempotency_key text CHECK(idempotency_key IS NULL OR length(btrim(idempotency_key)) BETWEEN 1 AND 128),
  subject_kind text CHECK(subject_kind IS NULL OR length(btrim(subject_kind)) BETWEEN 1 AND 64),
  subject_id bigint,
  source_ref text CHECK(source_ref IS NULL OR length(btrim(source_ref)) BETWEEN 1 AND 200),
  attributes jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(attributes)='object')
);
CREATE UNIQUE INDEX simulation_event_idempotency_uq
  ON sw_core.simulation_event(idempotency_key) WHERE idempotency_key IS NOT NULL;
CREATE INDEX simulation_event_tick_idx ON sw_core.simulation_event(world_tick,event_id);
CREATE INDEX simulation_event_causation_idx
  ON sw_core.simulation_event(causation_event_id) WHERE causation_event_id IS NOT NULL;
CREATE TRIGGER event_type_append_only
BEFORE UPDATE OR DELETE ON sw_core.event_type
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER event_type_no_truncate
BEFORE TRUNCATE ON sw_core.event_type
FOR EACH STATEMENT EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER simulation_event_append_only
BEFORE UPDATE OR DELETE ON sw_core.simulation_event
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER simulation_event_no_truncate
BEFORE TRUNCATE ON sw_core.simulation_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_core.reject_append_only_mutation();
INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RUNTIME_READY','Simulation runtime ready for initialisation'),
 ('RUNTIME_START','Simulation runtime started'),
 ('RUNTIME_PAUSE','Simulation paused'),
 ('RUNTIME_RESUME','Simulation resumed'),
 ('RUNTIME_STOP','Simulation stopped'),
 ('RUNTIME_RECOVERY','Simulation recovery transition'),
 ('CLOCK_ADVANCE','One committed in-world clock tick'),
 ('GEO_CREATED','Canonical geographic identity created'),
 ('GEO_VERSIONED','Geographic version recorded'),
 ('PERSON_CREATED','Canonical person identity created'),
 ('PERSON_PROFILE_CHANGED','Canonical person profile corrected or changed'),
 ('POPULATION_STATE_CHANGED','Person population/life state changed'),
 ('RESIDENCE_CHANGED','Person residence link changed'),
 ('INCIDENT_CREATED','A fictional incident was recorded'),
 ('CASE_OPENED','A fictional case was opened'),
 ('PLAYER_ROAD_JOURNEY_STATE_CHANGED','Player road journey state changed')
ON CONFLICT(event_code) DO NOTHING;
GRANT USAGE ON SCHEMA sw_core TO sw_runtime_owner;
GRANT SELECT ON sw_core.event_type TO sw_runtime_owner;
GRANT REFERENCES ON sw_core.simulation_event TO sw_runtime_owner;
GRANT SELECT ON sw_core.event_type,sw_core.simulation_event TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT INSERT ON sw_core.simulation_event TO sw_game_command;
GRANT USAGE,SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_game_command;
RESET ROLE;

CREATE SCHEMA sw_runtime AUTHORIZATION sw_runtime_owner;
SET LOCAL ROLE sw_runtime_owner;
CREATE TABLE sw_runtime.state (
  singleton smallint PRIMARY KEY CHECK(singleton=1),
  state smallint NOT NULL CHECK(state BETWEEN 0 AND 5),
  player_present boolean NOT NULL DEFAULT false,
  bootstrap_open boolean NOT NULL DEFAULT true,
  world_tick bigint NOT NULL DEFAULT 0 CHECK(world_tick>=0),
  calendar_day integer NOT NULL DEFAULT 0 CHECK(calendar_day>=0),
  minute_of_day smallint NOT NULL DEFAULT 0 CHECK(minute_of_day BETWEEN 0 AND 1439),
  last_event_id bigint REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  updated_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(state<>2 OR (player_present AND NOT bootstrap_open)),
  CHECK(state<>0 OR NOT player_present)
);
CREATE FUNCTION sw_runtime.reject_state_delete() RETURNS trigger
LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'runtime singleton cannot be deleted or truncated'; END
$guard$;
CREATE TRIGGER runtime_state_no_delete BEFORE DELETE ON sw_runtime.state
FOR EACH ROW EXECUTE FUNCTION sw_runtime.reject_state_delete();
CREATE TRIGGER runtime_state_no_truncate BEFORE TRUNCATE ON sw_runtime.state
FOR EACH STATEMENT EXECUTE FUNCTION sw_runtime.reject_state_delete();

CREATE FUNCTION sw_runtime.guard_state_update() RETURNS trigger
LANGUAGE plpgsql AS $guard$
BEGIN
  IF OLD.bootstrap_open=false AND NEW.bootstrap_open=true THEN
    RAISE EXCEPTION 'bootstrap cannot be reopened after closure';
  END IF;
  IF OLD.bootstrap_open=true AND NEW.bootstrap_open=false
     AND NOT (OLD.state=1 AND OLD.world_tick=0) THEN
    RAISE EXCEPTION 'bootstrap can close only in ready state at world tick zero';
  END IF;
  IF (NEW.calendar_day,NEW.minute_of_day) IS DISTINCT FROM (OLD.calendar_day,OLD.minute_of_day) THEN
    RAISE EXCEPTION 'fictional calendar semantics are not yet approved';
  END IF;
  IF NEW.state=2 AND NEW.bootstrap_open THEN
    RAISE EXCEPTION 'bootstrap must be closed before runtime start';
  END IF;
  IF NEW.state<>OLD.state AND NOT (
       (OLD.state=0 AND NEW.state=1)
    OR (OLD.state=1 AND NEW.state IN (0,2,4))
    OR (OLD.state=2 AND NEW.state IN (0,3,4))
    OR (OLD.state=3 AND NEW.state IN (0,2,4))
    OR (OLD.state=4 AND NEW.state IN (1,5))
    OR (OLD.state=5 AND NEW.state=4)
  ) THEN RAISE EXCEPTION 'invalid runtime state transition'; END IF;
  IF NEW.world_tick<OLD.world_tick THEN RAISE EXCEPTION 'world_tick cannot move backwards'; END IF;
  IF NEW.world_tick>OLD.world_tick AND NOT (OLD.state=2 AND OLD.player_present) THEN
    RAISE EXCEPTION 'world time cannot advance unless simulation is running and player is present';
  END IF;
  IF NEW.world_tick>OLD.world_tick+1 THEN RAISE EXCEPTION 'world_tick must advance one tick at a time'; END IF;
  NEW.updated_at:=transaction_timestamp();
  RETURN NEW;
END
$guard$;
CREATE TRIGGER state_update_guard BEFORE UPDATE ON sw_runtime.state
FOR EACH ROW EXECUTE FUNCTION sw_runtime.guard_state_update();

CREATE FUNCTION sw_runtime.guard_event_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_core
AS $guard$
DECLARE runtime_state smallint; present boolean; current_tick bigint; event_code text; bootstrap boolean;
BEGIN
  SELECT state,player_present,world_tick,bootstrap_open
  INTO runtime_state,present,current_tick,bootstrap
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'runtime state singleton is missing'; END IF;
  SELECT et.event_code INTO event_code FROM sw_core.event_type et WHERE et.event_type_id=NEW.event_type_id;
  IF event_code IS NULL THEN RAISE EXCEPTION 'unknown event type'; END IF;
  IF NEW.world_tick<>current_tick THEN RAISE EXCEPTION 'event world_tick must equal committed runtime tick'; END IF;
  IF event_code IN ('RUNTIME_READY','RUNTIME_START','RUNTIME_PAUSE','RUNTIME_RESUME','RUNTIME_STOP','RUNTIME_RECOVERY') THEN
    RETURN NEW;
  END IF;
  IF runtime_state IN (0,1) AND current_tick=0 AND bootstrap
     AND event_code IN ('GEO_CREATED','GEO_VERSIONED','PERSON_CREATED','POPULATION_STATE_CHANGED','RESIDENCE_CHANGED') THEN
    RETURN NEW;
  END IF;
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$guard$;
GRANT USAGE ON SCHEMA sw_runtime TO sw_core_owner,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_runtime.guard_event_insert() TO sw_core_owner;
RESET ROLE;
SET LOCAL ROLE sw_core_owner;
CREATE TRIGGER simulation_event_runtime_guard
BEFORE INSERT ON sw_core.simulation_event
FOR EACH ROW EXECUTE FUNCTION sw_runtime.guard_event_insert();
RESET ROLE;
SET LOCAL ROLE sw_runtime_owner;

INSERT INTO sw_runtime.state(singleton,state,player_present,bootstrap_open,world_tick)
VALUES(1,0,false,true,0);
GRANT USAGE ON SCHEMA sw_runtime TO sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_runtime.state TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT UPDATE ON sw_runtime.state TO sw_game_command;
COMMENT ON TABLE sw_runtime.state IS 'BP35 authoritative single-player runtime lifecycle and world-tick singleton; no offline progression.';
RESET ROLE;
COMMIT;
