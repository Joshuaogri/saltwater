-- BP13 isolated owner bootstrap and narrow BP12 incident reference.
DO $bp13$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='sw_crime_owner') THEN
  CREATE ROLE sw_crime_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
 END IF;
END $bp13$;
GRANT sw_crime_owner TO CURRENT_USER;
GRANT sw_migration_executor TO sw_crime_owner;
GRANT sw_incident_owner TO sw_migration_executor;
CREATE SCHEMA IF NOT EXISTS sw_crime AUTHORIZATION sw_crime_owner;
ALTER SCHEMA sw_crime OWNER TO sw_crime_owner;
CREATE TABLE IF NOT EXISTS sw_crime.bp13_schema_migration(
 version integer PRIMARY KEY CHECK(version>0),
 migration_name text NOT NULL UNIQUE,
 source_sha256 text NOT NULL CHECK(source_sha256~'^[0-9a-f]{64}$'),
 applied_at timestamptz NOT NULL DEFAULT now(),
 applied_by text NOT NULL DEFAULT current_user
);
ALTER TABLE sw_crime.bp13_schema_migration OWNER TO sw_crime_owner;
SET ROLE sw_migration_executor;
SET ROLE sw_incident_owner;
GRANT USAGE ON SCHEMA sw_incident TO sw_crime_owner;
GRANT SELECT,REFERENCES ON sw_incident.incident TO sw_crime_owner;
RESET ROLE;
REVOKE sw_incident_owner FROM sw_migration_executor;
REVOKE sw_migration_executor FROM sw_crime_owner;
SET ROLE sw_crime_owner;
