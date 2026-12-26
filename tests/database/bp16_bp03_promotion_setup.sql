\set ON_ERROR_STOP on

-- Disposable-only BP03/BP42 owner contract fixture for BP16 person promotion.
CREATE ROLE sw_hr_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_people_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_runtime_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_auth_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_people_owner,sw_runtime_owner,sw_auth_owner TO saltwater;

CREATE SCHEMA sw_people AUTHORIZATION sw_people_owner;
SET ROLE sw_people_owner;
CREATE TABLE sw_people.person (
  person_id integer PRIMARY KEY CHECK(person_id>0)
);
INSERT INTO sw_people.person(person_id) VALUES (1),(2);
RESET ROLE;

CREATE SCHEMA sw_runtime AUTHORIZATION sw_runtime_owner;
SET ROLE sw_runtime_owner;
CREATE TABLE sw_runtime.state (
  singleton smallint PRIMARY KEY CHECK(singleton=1),
  state smallint NOT NULL CHECK(state BETWEEN 0 AND 5),
  player_present boolean NOT NULL DEFAULT false,
  bootstrap_open boolean NOT NULL DEFAULT true,
  world_tick bigint NOT NULL CHECK(world_tick>=0),
  last_event_id bigint,
  updated_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
INSERT INTO sw_runtime.state(singleton,state,player_present,bootstrap_open,world_tick)
VALUES (1,0,false,true,83003);
RESET ROLE;

SET ROLE sw_core_owner;
CREATE TABLE sw_core.simulation_event (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_type_id smallint NOT NULL REFERENCES sw_core.event_type(event_type_id) ON DELETE RESTRICT,
  occurred_at timestamptz NOT NULL,
  world_tick bigint NOT NULL CHECK(world_tick>=0),
  causation_event_id bigint,
  correlation_id uuid,
  idempotency_key text,
  subject_kind text,
  subject_id bigint,
  subject_ref text,
  source_ref text,
  attributes jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(attributes)='object')
);
CREATE UNIQUE INDEX simulation_event_idempotency_idx
  ON sw_core.simulation_event(idempotency_key)
  WHERE idempotency_key IS NOT NULL;
RESET ROLE;

CREATE SCHEMA sw_auth AUTHORIZATION sw_auth_owner;
SET ROLE sw_auth_owner;
CREATE TABLE sw_auth.principal (
  principal_id uuid PRIMARY KEY,
  principal_kind text NOT NULL,
  person_id integer NOT NULL
);
CREATE TABLE sw_auth.session (
  session_id uuid PRIMARY KEY
);
INSERT INTO sw_auth.principal(principal_id,principal_kind,person_id)
VALUES ('10000000-0000-0000-0000-000000000001','player',1),
       ('10000000-0000-0000-0000-000000000002','officer',2);
RESET ROLE;
GRANT USAGE ON SCHEMA sw_people TO sw_game_command,sw_game_readonly;
GRANT USAGE ON SCHEMA sw_auth TO sw_game_command,sw_game_readonly;

-- Install the actual BP03 and BP42 owner migrations, not copied test functions.
\i db/domain-migrations/bp03/0002_bp03_person_detail_promotion.sql
SET ROLE sw_auth_owner;
\i db/domain-migrations/bp42/0005_bp42_player_person_binding_reader.sql
RESET ROLE;
