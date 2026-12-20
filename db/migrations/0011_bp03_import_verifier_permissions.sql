-- BP03 production importer runs final reconciliation as the neondb_owner login.
-- Grant only the two SW-UNS read/normalisation routines used by that verifier.
-- Do not grant write functions or broaden privileges to application roles.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_names_owner;

GRANT EXECUTE ON FUNCTION sw_names.normalize_name(text) TO neondb_owner;
GRANT EXECUTE ON FUNCTION sw_names.latest_status(bigint) TO neondb_owner;

RESET ROLE;
COMMIT;
