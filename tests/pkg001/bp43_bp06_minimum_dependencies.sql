-- Minimal disposable-only BP42/BP30 dependencies for BP06 migration acceptance.
-- Never used against production Neon.
\set ON_ERROR_STOP on
DO $roles$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY[
    'sw_police_owner','sw_auth_owner','sw_governance_owner','sw_police_career_owner',
    'sw_police_personnel_owner','sw_hr_owner','sw_training_owner','sw_game_command','sw_game_readonly'
  ] LOOP
    IF to_regrole(r) IS NULL THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS',r);
    END IF;
  END LOOP;
END
$roles$;
GRANT sw_police_owner,sw_people_owner,sw_runtime_owner,sw_core_owner,
      sw_auth_owner,sw_governance_owner,sw_police_career_owner,
      sw_police_personnel_owner,sw_hr_owner,sw_training_owner TO saltwater;

CREATE SCHEMA IF NOT EXISTS sw_police AUTHORIZATION sw_police_owner;
ALTER SCHEMA sw_police OWNER TO sw_police_owner;
-- BP07-owned career history is a dependency of BP06's initial-rank writer.
-- These minimal tables are disposable fixtures only; BP07 owns the real schema.
SET ROLE sw_police_owner;
CREATE TABLE IF NOT EXISTS sw_police.career_episode (
  career_episode_id uuid PRIMARY KEY,
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL,
  career_status text NOT NULL,
  career_stage text NOT NULL,
  player_id uuid
);
CREATE TABLE IF NOT EXISTS sw_police.career_rank_assignment (
  career_rank_assignment_id uuid PRIMARY KEY,
  rank_assignment_id uuid NOT NULL UNIQUE,
  career_episode_id uuid NOT NULL,
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL,
  rank_code text NOT NULL,
  assignment_type text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_event_id bigint,
  source_ref text NOT NULL,
  authority_ref text NOT NULL,
  decision_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_police.career_event (
  career_episode_id uuid NOT NULL,
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL,
  event_kind text NOT NULL,
  effective_tick bigint NOT NULL,
  event_id bigint,
  resulting_stage text NOT NULL,
  resulting_status text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL
);
GRANT SELECT,INSERT,UPDATE ON sw_police.career_episode,
  sw_police.career_rank_assignment,sw_police.career_event TO sw_police_personnel_owner;
RESET ROLE;
CREATE SCHEMA IF NOT EXISTS sw_auth AUTHORIZATION sw_auth_owner;
CREATE SCHEMA IF NOT EXISTS sw_governance AUTHORIZATION sw_governance_owner;

GRANT USAGE ON SCHEMA sw_people TO sw_auth_owner;
GRANT SELECT,REFERENCES ON TABLE sw_people.person TO sw_auth_owner;
SET ROLE sw_auth_owner;
CREATE TABLE IF NOT EXISTS sw_auth.principal (
  principal_id uuid PRIMARY KEY,
  issuer text NOT NULL,
  subject text NOT NULL,
  principal_kind text NOT NULL,
  status text NOT NULL,
  person_id integer REFERENCES sw_people.person(person_id),
  UNIQUE(issuer,subject)
);
CREATE TABLE IF NOT EXISTS sw_auth.principal_role (
  principal_id uuid NOT NULL REFERENCES sw_auth.principal(principal_id),
  role_code text NOT NULL,
  assigned_by uuid NOT NULL REFERENCES sw_auth.principal(principal_id),
  PRIMARY KEY(principal_id,role_code)
);
CREATE OR REPLACE FUNCTION sw_auth.is_player_person_bound(p_person_id integer)
RETURNS boolean LANGUAGE sql STABLE AS $fn$ SELECT false $fn$;
RESET ROLE;

SET ROLE sw_governance_owner;
CREATE OR REPLACE FUNCTION sw_governance.decision_authorises(
  text,text,text,text,text,bigint
) RETURNS boolean LANGUAGE sql STABLE AS $fn$ SELECT true $fn$;
RESET ROLE;
