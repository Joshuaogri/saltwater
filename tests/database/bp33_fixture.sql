-- BP33 disposable owner-contract fixture; all records are synthetic.
CREATE ROLE sw_hr_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_people_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_property_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_core_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_runtime_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_hr_owner,sw_people_owner,sw_property_owner,sw_core_owner,sw_runtime_owner,sw_police_owner,sw_game_command,sw_game_readonly TO postgres;

CREATE SCHEMA sw_people AUTHORIZATION sw_people_owner;
SET ROLE sw_people_owner;
CREATE TABLE sw_people.person(person_id integer PRIMARY KEY);
RESET ROLE;

CREATE SCHEMA sw_property AUTHORIZATION sw_property_owner;
SET ROLE sw_property_owner;
CREATE TABLE sw_property.business(business_id text PRIMARY KEY);
CREATE TABLE sw_property.organisation(organisation_id text PRIMARY KEY);
CREATE TABLE sw_property.establishment(
  establishment_id text PRIMARY KEY,
  business_id text NOT NULL REFERENCES sw_property.business(business_id)
);
RESET ROLE;

CREATE SCHEMA sw_core AUTHORIZATION sw_core_owner;
SET ROLE sw_core_owner;
CREATE TABLE sw_core.event_type(
  event_type_id smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_code text NOT NULL UNIQUE,
  description text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_core.simulation_event(
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_type_id smallint NOT NULL REFERENCES sw_core.event_type(event_type_id),
  occurred_at timestamptz NOT NULL,
  world_tick bigint NOT NULL CHECK(world_tick>=0),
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
  world_tick bigint NOT NULL CHECK(world_tick>=0),
  last_event_id bigint,
  updated_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
INSERT INTO sw_runtime.state(singleton,state,player_present,bootstrap_open,world_tick,last_event_id)
VALUES(1,2,true,false,0,0);
RESET ROLE;

CREATE SCHEMA sw_police AUTHORIZATION sw_police_owner;
