-- BP12 owner bootstrap and migration ledger.
-- Run before 0001/0002; no operational data is created.
DO $bp12$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_incident_owner') THEN
    CREATE ROLE sw_incident_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
  END IF;
END
$bp12$;
GRANT sw_incident_owner TO CURRENT_USER;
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
GRANT USAGE ON SCHEMA sw_core, sw_runtime, sw_geo, sw_people, sw_police TO sw_incident_owner;
GRANT SELECT ON sw_core.event_type, sw_geo.entity, sw_people.person,
  sw_police.personnel, sw_police.unit_profile TO sw_incident_owner;
GRANT INSERT ON sw_core.simulation_event TO sw_incident_owner;
GRANT UPDATE (last_event_id, updated_at) ON sw_runtime.state TO sw_incident_owner;
GRANT USAGE, SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_incident_owner;
GRANT REFERENCES ON sw_core.simulation_event TO sw_incident_owner;
GRANT REFERENCES ON sw_people.person TO sw_incident_owner;
GRANT REFERENCES ON sw_police.personnel TO sw_incident_owner;
GRANT REFERENCES ON sw_police.unit_profile TO sw_incident_owner;
GRANT REFERENCES ON sw_geo.entity TO sw_incident_owner;
SET ROLE sw_incident_owner;
