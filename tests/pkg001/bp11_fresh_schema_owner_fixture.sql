-- Disposable fresh-schema owner contracts for BP11 cross-blueprint acceptance.
-- No operational data is seeded.
CREATE EXTENSION IF NOT EXISTS pgcrypto;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN
    EXECUTE 'CREATE ROLE sw_game_command NOLOGIN';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN
    EXECUTE 'CREATE ROLE sw_game_readonly NOLOGIN';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_police_owner') THEN
    EXECUTE 'CREATE ROLE sw_police_owner NOLOGIN NOINHERIT';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_property_owner') THEN
    EXECUTE 'CREATE ROLE sw_property_owner NOLOGIN NOINHERIT';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_people_owner') THEN
    EXECUTE 'CREATE ROLE sw_people_owner NOLOGIN NOINHERIT';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_runtime_owner') THEN
    EXECUTE 'CREATE ROLE sw_runtime_owner NOLOGIN NOINHERIT';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_core_owner') THEN
    EXECUTE 'CREATE ROLE sw_core_owner NOLOGIN NOINHERIT';
  END IF;
END
$roles$;

GRANT sw_police_owner,sw_property_owner,sw_people_owner,sw_runtime_owner,sw_core_owner TO postgres;
GRANT sw_game_command,sw_game_readonly TO postgres;

CREATE SCHEMA sw_police AUTHORIZATION sw_police_owner;
CREATE SCHEMA sw_property AUTHORIZATION sw_property_owner;
CREATE SCHEMA sw_people AUTHORIZATION sw_people_owner;
CREATE SCHEMA sw_runtime AUTHORIZATION sw_runtime_owner;
CREATE SCHEMA sw_core AUTHORIZATION sw_core_owner;

SET ROLE sw_police_owner;
CREATE TABLE sw_police.resource_asset(
  asset_id text PRIMARY KEY,
  lifecycle_state text NOT NULL,
  serviceability_state text NOT NULL
);
CREATE TABLE sw_police.digital_resource_catalog(resource_code text PRIMARY KEY);
CREATE TABLE sw_police.duty_roster_assignment(
  shift_instance_id bigint NOT NULL,coverage_slot_id bigint NOT NULL,
  personnel_id uuid NOT NULL,assignment_state text NOT NULL,
  assigned_tick bigint,released_tick bigint
);
CREATE TABLE sw_police.duty_shift_instance(
  shift_instance_id bigint PRIMARY KEY,start_tick bigint NOT NULL,end_tick bigint NOT NULL
);
CREATE TABLE sw_police.personnel_service_current(
  personnel_id uuid PRIMARY KEY,person_id integer NOT NULL,
  service_state text NOT NULL DEFAULT 'active'
);
CREATE TABLE sw_police.unit_profile(
  unit_id text PRIMARY KEY,capability_codes text[] NOT NULL,
  lifecycle_state text NOT NULL DEFAULT 'active'
);
CREATE TABLE sw_police.unit_membership(
  membership_id uuid PRIMARY KEY,personnel_id uuid NOT NULL,unit_id text NOT NULL,
  effective_from_tick bigint NOT NULL DEFAULT 0,actual_end_tick bigint
);
CREATE TABLE sw_police.career_episode(
  career_id uuid PRIMARY KEY,personnel_id uuid NOT NULL,career_status text NOT NULL
);
CREATE TABLE sw_police.career_rank_assignment(
  career_id uuid NOT NULL,personnel_id uuid NOT NULL,rank_code text NOT NULL,
  effective_from_tick bigint NOT NULL,effective_to_tick bigint
);
CREATE TABLE sw_police.rank_definition(
  rank_code text PRIMARY KEY,rank_order integer NOT NULL,rank_group text NOT NULL
);
CREATE TABLE sw_police.unit_deployment_member(
  deployment_id uuid NOT NULL,membership_id uuid NOT NULL,
  assigned_tick bigint NOT NULL,released_tick bigint
);
CREATE TABLE sw_police.unit_deployment(
  deployment_id uuid PRIMARY KEY,unit_id text,deployment_type text NOT NULL,
  status text NOT NULL,start_tick bigint NOT NULL DEFAULT 0,
  source_ref text NOT NULL DEFAULT 'fixture',task_ref text NOT NULL DEFAULT 'fixture'
);
CREATE TABLE sw_police.field_activity(
  field_activity_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  deployment_id uuid NOT NULL,status text NOT NULL
);
CREATE FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint)
RETURNS TABLE(
  shift_instance_id bigint,coverage_slot_id bigint,personnel_id uuid,
  eligibility_state text,qualification_state text
)
LANGUAGE sql STABLE AS $fn$
  SELECT NULL::bigint,NULL::bigint,NULL::uuid,NULL::text,NULL::text WHERE false
$fn$;
CREATE FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint)
RETURNS boolean LANGUAGE sql STABLE AS $fn$ SELECT false $fn$;
RESET ROLE;

SET ROLE sw_property_owner;
CREATE TABLE sw_property.business(business_id text PRIMARY KEY);
RESET ROLE;

SET ROLE sw_people_owner;
CREATE TABLE sw_people.person(person_id integer PRIMARY KEY);
RESET ROLE;

SET ROLE sw_runtime_owner;
CREATE TABLE sw_runtime.state(
  singleton integer PRIMARY KEY CHECK(singleton=1),
  state smallint NOT NULL,
  player_present boolean NOT NULL,
  world_tick bigint NOT NULL
);
RESET ROLE;
