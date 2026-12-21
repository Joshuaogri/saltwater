CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_personnel_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_police_owner,sw_police_personnel_owner TO postgres;
CREATE SCHEMA sw_police AUTHORIZATION sw_police_owner;
SET ROLE sw_police_owner;
GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_personnel_owner;
CREATE TABLE sw_police.rank_definition(rank_code text PRIMARY KEY,rank_title text,rank_order smallint);
CREATE TABLE sw_police.position_definition(position_id text PRIMARY KEY);
CREATE TABLE sw_police.authorised_post(post_id text PRIMARY KEY,post_code text,position_id text REFERENCES sw_police.position_definition(position_id),component_id text);
RESET ROLE;
SET ROLE sw_police_personnel_owner;
CREATE TABLE sw_police.personnel(
 personnel_id uuid PRIMARY KEY,
 person_id integer NOT NULL UNIQUE,
 personnel_category text NOT NULL,
 service_classification text NOT NULL,
 service_number text NOT NULL
);
CREATE TABLE sw_police.personnel_service_engagement(
 appointment_id uuid PRIMARY KEY,
 personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
 appointment_type text NOT NULL,
 is_primary boolean NOT NULL,
 service_state text NOT NULL,
 effective_from_tick bigint NOT NULL,
 effective_to_tick bigint
);
INSERT INTO sw_police.personnel(personnel_id,person_id,personnel_category,service_classification,service_number)
SELECT md5('fixture-personnel-'||n)::uuid,n,
 CASE WHEN n<=398 THEN 'sworn_officer' WHEN n<=418 THEN 'reserve' ELSE 'civilian_employee' END,
 CASE WHEN n<=418 THEN 'sworn' ELSE 'civilian' END,
 'SW-'||lpad(n::text,4,'0')
FROM generate_series(1,500) n;
INSERT INTO sw_police.personnel_service_engagement(
 appointment_id,personnel_id,appointment_type,is_primary,service_state,effective_from_tick,effective_to_tick
)
SELECT md5('fixture-appointment-'||person_id)::uuid,personnel_id,'opening',true,'active',0,NULL
FROM sw_police.personnel;
RESET ROLE;
