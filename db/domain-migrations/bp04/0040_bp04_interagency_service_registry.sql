-- BP04-owned interagency partner-service registry consumed by BP11.
-- No partner agencies or services are pre-seeded.
BEGIN;
SET LOCAL ROLE sw_property_owner;
CREATE TABLE sw_property.bp04_interagency_service_registry (
  service_ref text PRIMARY KEY CHECK(length(btrim(service_ref)) BETWEEN 1 AND 200),
  service_code text NOT NULL UNIQUE CHECK(length(btrim(service_code)) BETWEEN 1 AND 100),
  organisation_ref text NOT NULL CHECK(length(btrim(organisation_ref)) BETWEEN 1 AND 200),
  service_name text NOT NULL CHECK(length(btrim(service_name)) BETWEEN 1 AND 200),
  operational_state text NOT NULL CHECK(operational_state IN ('available','restricted','unavailable','suspended')),
  valid_from_tick bigint NOT NULL CHECK(valid_from_tick>=0),
  valid_until_tick bigint,
  source_ref text NOT NULL UNIQUE,
  CHECK(valid_until_tick IS NULL OR valid_until_tick>valid_from_tick)
);
CREATE INDEX bp04_interagency_service_state_idx
 ON sw_property.bp04_interagency_service_registry(operational_state,valid_from_tick,valid_until_tick);
REVOKE ALL ON sw_property.bp04_interagency_service_registry FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_property TO sw_comms_owner,sw_police_owner;
GRANT SELECT,REFERENCES ON sw_property.business TO sw_comms_owner;
GRANT SELECT ON sw_property.bp04_interagency_service_registry TO sw_comms_owner,sw_police_owner;
COMMENT ON TABLE sw_property.bp04_interagency_service_registry IS
 'BP04-owned authoritative fictional partner-service register. No agencies or service availability are invented; availability is tick-bound and BP11 outages can make a registered service unavailable.';
RESET ROLE;
COMMIT;
