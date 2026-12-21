CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_core_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_runtime_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_core_owner,sw_runtime_owner TO postgres;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE SCHEMA sw_core AUTHORIZATION sw_core_owner;
SET ROLE sw_core_owner;
CREATE TABLE sw_core.event_type(
 event_type_id smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 event_code text NOT NULL UNIQUE,
 description text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE sw_core.simulation_event(
 event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 event_type_id smallint NOT NULL REFERENCES sw_core.event_type(event_type_id),
 occurred_at timestamptz NOT NULL,
 world_tick bigint NOT NULL,
 causation_event_id bigint,
 correlation_id uuid,
 idempotency_key text NOT NULL UNIQUE,
 subject_kind text,
 subject_id text,
 source_ref text NOT NULL,
 attributes jsonb NOT NULL
);
RESET ROLE;

CREATE SCHEMA sw_runtime AUTHORIZATION sw_runtime_owner;
SET ROLE sw_runtime_owner;
CREATE TABLE sw_runtime.state(
 singleton smallint PRIMARY KEY CHECK(singleton=1),
 state smallint NOT NULL,
 player_present boolean NOT NULL,
 bootstrap_open boolean NOT NULL,
 world_tick bigint NOT NULL,
 last_event_id bigint,
 updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO sw_runtime.state(singleton,state,player_present,bootstrap_open,world_tick,last_event_id)
VALUES(1,2,true,false,0,NULL);
RESET ROLE;
