-- BP37 disposable fixture: owner-separated runtime, core event and governance contracts.
CREATE ROLE sw_core_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_comms_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_runtime_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_career_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_hr_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_training_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_core_owner,sw_runtime_owner,sw_game_command,sw_game_readonly,sw_police_owner,sw_hr_owner,sw_training_owner,sw_comms_owner TO postgres;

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
 idempotency_key text UNIQUE,
 subject_kind text,
 subject_id text,
 source_ref text,
 attributes jsonb NOT NULL DEFAULT '{}'::jsonb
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
 calendar_day integer NOT NULL DEFAULT 0,
 minute_of_day integer NOT NULL DEFAULT 0,
 last_event_id bigint,
 updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO sw_runtime.state(singleton,state,player_present,bootstrap_open,world_tick,calendar_day,minute_of_day)
VALUES(1,2,true,false,0,0,0);
RESET ROLE;

CREATE EXTENSION IF NOT EXISTS pgcrypto;
