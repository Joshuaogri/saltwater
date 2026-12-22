-- BP37-owned read-only temporal configuration contract for BP08 attachment duration guards.
BEGIN;

SET LOCAL ROLE sw_runtime_owner;

GRANT USAGE ON SCHEMA sw_runtime TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_runtime.get_active_temporal_configuration()
  TO sw_police_owner;

COMMIT;
