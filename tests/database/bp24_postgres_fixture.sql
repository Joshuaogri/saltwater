-- Minimal BP03 identity and upstream owner roles for BP24/BP42 disposable integration.
-- BP38 global migrations 0001-0006 are applied before this fixture.
BEGIN;
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_people_owner') THEN
    CREATE ROLE sw_people_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_police_owner') THEN
    CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_hr_owner') THEN
    CREATE ROLE sw_hr_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_police_career_owner') THEN
    CREATE ROLE sw_police_career_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
  END IF;
END
$roles$;
GRANT sw_people_owner,sw_police_owner,sw_hr_owner,sw_police_career_owner TO CURRENT_USER;
CREATE SCHEMA sw_people AUTHORIZATION sw_people_owner;
SET LOCAL ROLE sw_people_owner;
CREATE TABLE sw_people.person(person_id integer PRIMARY KEY);
INSERT INTO sw_people.person(person_id) VALUES (2),(9001);
RESET ROLE;
COMMIT;
