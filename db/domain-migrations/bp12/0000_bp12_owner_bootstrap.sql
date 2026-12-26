-- BP12 owner bootstrap and narrowly scoped upstream grants.
-- Run once as the authorized Neon database owner. Ends with SET ROLE sw_incident_owner
-- so the numbered migrations that follow create objects under the BP12 owner.
DO $bp12$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_incident_owner') THEN
    CREATE ROLE sw_incident_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
  END IF;
END
$bp12$;
GRANT sw_incident_owner TO CURRENT_USER;
GRANT sw_migration_executor TO sw_incident_owner;
GRANT sw_police_owner TO sw_migration_executor;
GRANT sw_police_personnel_owner TO sw_migration_executor;
CREATE SCHEMA IF NOT EXISTS sw_incident AUTHORIZATION sw_incident_owner;
ALTER SCHEMA sw_incident OWNER TO sw_incident_owner;
CREATE TABLE IF NOT EXISTS sw_incident.bp12_schema_migration (
  version integer PRIMARY KEY CHECK (version > 0),
  migration_name text NOT NULL UNIQUE,
  source_sha256 text NOT NULL CHECK (source_sha256 ~ '^[0-9a-f]{64}$'),
  applied_at timestamptz NOT NULL DEFAULT now(),
  applied_by text NOT NULL DEFAULT current_user
);
ALTER TABLE sw_incident.bp12_schema_migration OWNER TO sw_incident_owner;

SET ROLE sw_migration_executor;
SET ROLE sw_geo_owner;
GRANT USAGE ON SCHEMA sw_geo TO sw_incident_owner;
GRANT SELECT, REFERENCES ON sw_geo.entity TO sw_incident_owner;
RESET ROLE;

SET ROLE sw_migration_executor;
SET ROLE sw_people_owner;
GRANT USAGE ON SCHEMA sw_people TO sw_incident_owner;
GRANT SELECT, REFERENCES ON sw_people.person TO sw_incident_owner;
RESET ROLE;

SET ROLE sw_migration_executor;
SET ROLE sw_core_owner;
GRANT USAGE ON SCHEMA sw_core TO sw_incident_owner;
GRANT SELECT, INSERT ON sw_core.event_type TO sw_incident_owner;
GRANT SELECT, INSERT, REFERENCES ON sw_core.simulation_event TO sw_incident_owner;
GRANT USAGE, SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_incident_owner;
RESET ROLE;

SET ROLE sw_migration_executor;
SET ROLE sw_runtime_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_incident_owner;
GRANT SELECT ON sw_runtime.state TO sw_incident_owner;
GRANT UPDATE (last_event_id, updated_at) ON sw_runtime.state TO sw_incident_owner;
RESET ROLE;

SET ROLE sw_police_owner;
GRANT USAGE ON SCHEMA sw_police TO sw_incident_owner;
GRANT SELECT, REFERENCES ON sw_police.unit_profile TO sw_incident_owner;
RESET ROLE;

SET ROLE sw_police_personnel_owner;
GRANT SELECT, REFERENCES ON sw_police.personnel TO sw_incident_owner;
RESET ROLE;

SET ROLE sw_incident_owner;
