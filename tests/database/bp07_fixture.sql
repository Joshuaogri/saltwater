CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_career_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_hr_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_training_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_property_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_personnel_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_runtime_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_people_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_core_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_comms_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_police_owner,sw_police_personnel_owner,sw_runtime_owner,sw_people_owner,sw_core_owner,sw_police_career_owner,sw_hr_owner,sw_training_owner,sw_property_owner,sw_comms_owner TO postgres;
CREATE SCHEMA sw_police AUTHORIZATION sw_police_owner;
SET ROLE sw_police_owner;
GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_personnel_owner;
CREATE TABLE sw_police.rank_definition(rank_code text PRIMARY KEY,rank_title text,rank_order smallint);
INSERT INTO sw_police.rank_definition(rank_code,rank_title,rank_order) VALUES ('CONSTABLE','Constable',1);
CREATE TABLE sw_police.organisation_component(
 component_id text PRIMARY KEY,component_code text NOT NULL UNIQUE,component_name text NOT NULL
);
CREATE TABLE sw_police.position_definition(
 position_id text PRIMARY KEY,position_code text NOT NULL UNIQUE,
 component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
 position_title text NOT NULL,position_type text NOT NULL CHECK(position_type IN ('sworn','civilian','mixed')),
 purpose text NOT NULL,command_scope text NOT NULL,
 minimum_rank_order smallint,maximum_rank_order smallint,source_ref text NOT NULL,
 CHECK ((position_type='civilian' AND minimum_rank_order IS NULL AND maximum_rank_order IS NULL)
     OR (position_type IN ('sworn','mixed') AND minimum_rank_order BETWEEN 1 AND 9
         AND maximum_rank_order BETWEEN minimum_rank_order AND 9))
);
CREATE TABLE sw_police.authorised_post(
 post_id text PRIMARY KEY,post_code text NOT NULL UNIQUE,
 position_id text NOT NULL REFERENCES sw_police.position_definition(position_id),
 component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
 slot_no smallint NOT NULL CHECK(slot_no>0),
 post_status text NOT NULL DEFAULT 'vacant' CHECK(post_status IN ('vacant','filled','frozen','abolished')),
 authorised_tick bigint NOT NULL DEFAULT 0 CHECK(authorised_tick>=0),
 source_ref text NOT NULL,
 UNIQUE(position_id,component_id,slot_no)
);
RESET ROLE;
SET ROLE sw_police_personnel_owner;
CREATE TABLE sw_police.personnel(
 personnel_id uuid PRIMARY KEY,
 person_id integer NOT NULL UNIQUE,
 personnel_category text NOT NULL,
 service_classification text NOT NULL,
 service_number text NOT NULL,
 dossier_state text NOT NULL,
 identity_link_state text NOT NULL
);
CREATE TABLE sw_police.personnel_service_engagement(
 appointment_id uuid PRIMARY KEY,
 personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
 appointment_type text NOT NULL,
 personnel_category text NOT NULL,
 is_primary boolean NOT NULL,
 service_state text NOT NULL,
 effective_from_tick bigint NOT NULL,
 effective_to_tick bigint
);
CREATE TABLE sw_police.personnel_service_event(
 service_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
 appointment_id uuid NOT NULL REFERENCES sw_police.personnel_service_engagement(appointment_id),
 event_kind text NOT NULL,
 prior_state text,
 new_state text,
 effective_tick bigint NOT NULL,
 actor_ref text NOT NULL,
 authority_ref text,
 source_ref text NOT NULL UNIQUE,
 reason text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE FUNCTION sw_police.reject_personnel_history_mutation() RETURNS trigger
LANGUAGE plpgsql AS $function$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new service event',TG_TABLE_NAME;
END
$function$;
CREATE TRIGGER personnel_service_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.personnel_service_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();
CREATE TABLE sw_police.personnel_supervision_link(
 supervision_link_id uuid PRIMARY KEY,
 supervisor_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
 supervisee_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
 relationship_type text NOT NULL,
 effective_from_tick bigint NOT NULL,
 effective_to_tick bigint,
 authority_source text NOT NULL,
 authorised_by_ref text,
 source_ref text NOT NULL UNIQUE,
 CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick)
);
INSERT INTO sw_police.personnel(personnel_id,person_id,personnel_category,service_classification,service_number,dossier_state,identity_link_state)
SELECT md5('fixture-personnel-'||n)::uuid,n,
 CASE WHEN n<=398 THEN 'sworn_officer' WHEN n<=418 THEN 'reserve' ELSE 'civilian_employee' END,
 CASE WHEN n<=418 THEN 'sworn' ELSE 'civilian' END,
 'SW-'||lpad(n::text,4,'0'),'serving','verified'
FROM generate_series(1,500) n;
INSERT INTO sw_police.personnel_service_engagement(
 appointment_id,personnel_id,appointment_type,personnel_category,is_primary,service_state,effective_from_tick,effective_to_tick
)
SELECT md5('fixture-appointment-'||person_id)::uuid,personnel_id,'opening',personnel_category,true,'active',0,NULL
FROM sw_police.personnel;
INSERT INTO sw_police.personnel_service_event(
 personnel_id,appointment_id,event_kind,prior_state,new_state,effective_tick,
 actor_ref,authority_ref,source_ref,reason
)
SELECT p.personnel_id,e.appointment_id,'appointed',NULL,'active',0,
 'BP06-OPENING-COHORT','BP06:OPENING-PERSONNEL-COHORT',
 'BP06:FIXTURE:APPOINTMENT:'||p.person_id::text,
 'Disposable opening service engagement fixture'
FROM sw_police.personnel p
JOIN sw_police.personnel_service_engagement e ON e.personnel_id=p.personnel_id;
RESET ROLE;

CREATE SCHEMA sw_people AUTHORIZATION sw_people_owner;
SET ROLE sw_people_owner;
CREATE TABLE sw_people.person(person_id integer PRIMARY KEY);
INSERT INTO sw_people.person(person_id) SELECT n FROM generate_series(1,500) n;
CREATE TABLE sw_people.population_state(
 person_id integer PRIMARY KEY,
 life_status smallint NOT NULL,
 scope_status smallint NOT NULL,
 effective_tick bigint NOT NULL,
 last_event_id bigint,
 usual_resident boolean NOT NULL,
 physically_present boolean NOT NULL,
 active_police_service boolean NOT NULL
);
INSERT INTO sw_people.population_state(
 person_id,life_status,scope_status,effective_tick,last_event_id,
 usual_resident,physically_present,active_police_service
)
SELECT n,1,1,0,NULL,true,true,true FROM generate_series(1,500) n;
GRANT USAGE ON SCHEMA sw_people TO sw_police_personnel_owner;
GRANT SELECT ON sw_people.population_state TO sw_police_personnel_owner;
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
 world_tick bigint NOT NULL,
 causation_event_id bigint,
 correlation_id uuid,
 idempotency_key text UNIQUE,
 subject_kind text,
 subject_id bigint,
 source_ref text,
 attributes jsonb NOT NULL DEFAULT '{}'::jsonb
);
CREATE TABLE sw_core.database_operation(
 operation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 operation_kind text NOT NULL CHECK(operation_kind IN ('migration','data_import','backup','restore','verification')),
 target_project_id text NOT NULL,
 target_branch_id text NOT NULL,
 database_name text NOT NULL,
 database_bytes_before bigint NOT NULL CHECK(database_bytes_before>=0),
 database_bytes_after bigint NOT NULL CHECK(database_bytes_after>=0),
 approval_reference text,
 outcome text NOT NULL CHECK(outcome IN ('started','succeeded','failed','rejected')),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
GRANT USAGE ON SCHEMA sw_core TO sw_runtime_owner;
GRANT REFERENCES ON TABLE sw_core.simulation_event TO sw_runtime_owner;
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
 last_event_id bigint REFERENCES sw_core.simulation_event(event_id),
 updated_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
INSERT INTO sw_runtime.state(singleton,state,player_present,bootstrap_open,world_tick)
VALUES(1,0,false,true,0);
GRANT USAGE ON SCHEMA sw_runtime TO sw_police_personnel_owner;
GRANT SELECT ON sw_runtime.state TO sw_police_personnel_owner;
GRANT UPDATE(singleton) ON sw_runtime.state TO sw_police_personnel_owner;
RESET ROLE;


-- BP04-owned employer reference fixture used by BP33 opening employment acceptance.
CREATE SCHEMA sw_property AUTHORIZATION sw_property_owner;
SET ROLE sw_property_owner;
CREATE TABLE sw_property.business(
 business_id text PRIMARY KEY,legal_name text NOT NULL,status text NOT NULL,
 source_dataset text,source_record jsonb
);
CREATE TABLE sw_property.organisation(
 organisation_id text PRIMARY KEY,display_name text NOT NULL,
 organisation_type text NOT NULL,registered_city text NOT NULL,status text NOT NULL,
 source_dataset text NOT NULL,source_record jsonb NOT NULL
);
CREATE TABLE sw_property.establishment(
 establishment_id text PRIMARY KEY,business_id text REFERENCES sw_property.business(business_id),
 organisation_id text REFERENCES sw_property.organisation(organisation_id),
 establishment_name text NOT NULL,status text NOT NULL,source_dataset text,source_record jsonb
);
RESET ROLE;
