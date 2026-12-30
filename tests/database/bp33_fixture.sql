-- BP33 disposable owner-contract fixture; all records are synthetic.
-- BP33 civilian HR production installation is gated on this fixture's complete owner acceptance.
CREATE ROLE sw_hr_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_people_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_property_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_core_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_runtime_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_personnel_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_career_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_auth_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_governance_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_hr_owner,sw_people_owner,sw_property_owner,sw_core_owner,sw_runtime_owner,sw_police_owner,sw_police_personnel_owner,sw_police_career_owner,sw_auth_owner,sw_governance_owner,sw_game_command,sw_game_readonly TO postgres;

CREATE SCHEMA sw_people AUTHORIZATION sw_people_owner;
SET ROLE sw_people_owner;
CREATE TABLE sw_people.person(
  person_id integer PRIMARY KEY,
  first_name text,
  last_name text,
  idempotency_key text UNIQUE,
  actor_ref text,
  reason text
);
CREATE FUNCTION sw_people.create_person(
  p_first_name text,p_last_name text,p_idempotency_key text,p_actor_ref text,p_reason text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people
AS $bp33_disposable_person$
DECLARE v_person_id integer;
BEGIN
  IF length(btrim(coalesce(p_first_name,'')))=0
     OR length(btrim(coalesce(p_last_name,'')))=0
     OR length(btrim(coalesce(p_idempotency_key,'')))<8
     OR length(btrim(coalesce(p_actor_ref,'')))=0
     OR length(btrim(coalesce(p_reason,'')))<10 THEN
    RAISE EXCEPTION 'invalid disposable BP03 person request';
  END IF;
  SELECT person_id INTO v_person_id FROM sw_people.person
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN RETURN v_person_id; END IF;
  SELECT COALESCE(MAX(person_id),1000)+1 INTO v_person_id FROM sw_people.person;
  INSERT INTO sw_people.person(person_id,first_name,last_name,idempotency_key,actor_ref,reason)
  VALUES(v_person_id,p_first_name,p_last_name,p_idempotency_key,p_actor_ref,p_reason);
  RETURN v_person_id;
END
$bp33_disposable_person$;
REVOKE ALL ON FUNCTION sw_people.create_person(text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_people.create_person(text,text,text,text,text) TO sw_hr_owner;
GRANT USAGE ON SCHEMA sw_people TO sw_police_owner;
GRANT REFERENCES ON TABLE sw_people.person TO sw_police_owner;
RESET ROLE;

CREATE SCHEMA sw_property AUTHORIZATION sw_property_owner;
SET ROLE sw_property_owner;
CREATE TABLE sw_property.business(
  business_id text PRIMARY KEY,
  display_name text,
  sector text,
  primary_activity text,
  status text,
  source_dataset text,
  primary_establishment_id text
);
CREATE TABLE sw_property.organisation(
  organisation_id text PRIMARY KEY,
  display_name text NOT NULL,
  organisation_type text NOT NULL,
  registered_city text NOT NULL,
  status text NOT NULL,
  source_dataset text NOT NULL,
  source_record jsonb NOT NULL
);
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

GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_personnel_owner;
GRANT USAGE ON SCHEMA sw_people TO sw_police_personnel_owner;
GRANT SELECT,REFERENCES ON sw_people.person TO sw_police_personnel_owner;
SET ROLE sw_police_owner;
CREATE TABLE sw_police.chief_term(term_id uuid PRIMARY KEY,personnel_id uuid NOT NULL,term_number integer NOT NULL,starts_at_tick bigint NOT NULL,ends_at_tick_exclusive bigint NOT NULL DEFAULT 2629440,renewal_of_term_id uuid,position_appointment_id uuid);
CREATE TABLE sw_police.chief_term_event(term_id uuid NOT NULL,event_kind text NOT NULL);
CREATE TABLE sw_police.position_definition(
  position_id text PRIMARY KEY,position_title text NOT NULL,position_type text NOT NULL,
  component_id text NOT NULL,minimum_rank_order smallint,maximum_rank_order smallint
);
CREATE TABLE sw_police.authorised_post(
  post_id text PRIMARY KEY,position_id text NOT NULL,component_id text NOT NULL,
  post_status text NOT NULL,authorised_tick bigint NOT NULL
);
RESET ROLE;
SET ROLE sw_police_personnel_owner;
CREATE TABLE sw_police.personnel(personnel_id uuid PRIMARY KEY,person_id integer NOT NULL UNIQUE REFERENCES sw_people.person(person_id),dossier_state text NOT NULL,identity_link_state text NOT NULL);
CREATE TABLE sw_police.personnel_service_engagement(appointment_id uuid PRIMARY KEY,personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),personnel_category text NOT NULL,service_state text NOT NULL,is_primary boolean NOT NULL,effective_from_tick bigint NOT NULL,effective_to_tick bigint);
CREATE TABLE sw_police.opening_personnel_cohort_member(
  cohort_code text NOT NULL,
  candidate_ref text NOT NULL UNIQUE,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  personnel_id uuid NOT NULL UNIQUE REFERENCES sw_police.personnel(personnel_id),
  personnel_category text NOT NULL,
  service_number text NOT NULL,
  academy_file_ref text,
  source_ref text NOT NULL,
  PRIMARY KEY(cohort_code,personnel_id)
);
GRANT SELECT ON sw_police.opening_personnel_cohort_member TO sw_hr_owner WITH GRANT OPTION;
RESET ROLE;

-- BP07 career-history interfaces consumed read-only by BP33 opening materialisers.
GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_career_owner;
SET ROLE sw_police_career_owner;
CREATE TABLE sw_police.career_episode(
  career_episode_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL,
  episode_status text NOT NULL
);
CREATE TABLE sw_police.career_post_appointment(
  appointment_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL,
  post_id text NOT NULL,
  effective_from_tick bigint NOT NULL
);
RESET ROLE;
GRANT SELECT ON sw_police.career_episode,sw_police.career_post_appointment TO sw_hr_owner;

CREATE SCHEMA sw_governance AUTHORIZATION sw_governance_owner;
SET ROLE sw_governance_owner;
CREATE FUNCTION sw_governance.decision_authorises(
  p_decision_ref text,
  p_actor_ref text,
  p_action text,
  p_scope_kind text,
  p_scope_ref text,
  p_tick bigint
)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30_fixture$
  SELECT p_decision_ref IS NOT NULL
     AND p_actor_ref IS NOT NULL
     AND p_action IS NOT NULL
     AND p_scope_kind IS NOT NULL
     AND p_scope_ref IS NOT NULL
     AND p_tick >= 0
$bp30_fixture$;
REVOKE ALL ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint) FROM PUBLIC;
RESET ROLE;

CREATE SCHEMA sw_auth AUTHORIZATION sw_auth_owner;
SET ROLE sw_auth_owner;
CREATE TABLE sw_auth.principal(principal_id uuid PRIMARY KEY,principal_kind text NOT NULL,person_id integer NOT NULL);
CREATE TABLE sw_auth.session(
  session_id uuid PRIMARY KEY,
  principal_id uuid NOT NULL REFERENCES sw_auth.principal(principal_id),
  credential_digest bytea NOT NULL UNIQUE,
  status text NOT NULL,
  issued_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  active_person_id integer,
  authentication_strength text NOT NULL,
  policy_version text NOT NULL
);
CREATE FUNCTION sw_auth.is_player_person_bound(p_person_id integer)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,sw_auth
AS $function$ SELECT EXISTS(SELECT 1 FROM sw_auth.principal WHERE person_id=p_person_id AND principal_kind='player') $function$;
REVOKE ALL ON FUNCTION sw_auth.is_player_person_bound(integer) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer) TO sw_game_command;
RESET ROLE;
