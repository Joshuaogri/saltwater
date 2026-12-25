-- Disposable BP09 fixture only. Never run against production or a game database.
CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_police_owner TO saltwater_test WITH INHERIT FALSE, SET TRUE;
CREATE SCHEMA sw_police AUTHORIZATION sw_police_owner;
SET ROLE sw_police_owner;
CREATE TABLE sw_police.unit_profile (unit_id text PRIMARY KEY);
-- This table is BP08-owned and must remain a table after BP09 is installed.
CREATE TABLE sw_police.unit_resource_readiness (
  resource_readiness_id uuid PRIMARY KEY,
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  resource_package_ref text NOT NULL,
  readiness_state text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
RESET ROLE;
