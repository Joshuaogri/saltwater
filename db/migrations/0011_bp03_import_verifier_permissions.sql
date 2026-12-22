-- BP03 production importer runs as neondb_owner.
-- Bring the existing generation-batch grant under migration control and add
-- only the two missing read/normalisation routines used by final verification.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_names_owner;

GRANT EXECUTE ON FUNCTION sw_names.record_generation_batch(
    text, smallint, smallint, text, bigint, bytea, integer, text, text, text
) TO neondb_owner;
GRANT EXECUTE ON FUNCTION sw_names.normalize_name(text) TO neondb_owner;
GRANT EXECUTE ON FUNCTION sw_names.latest_status(bigint) TO neondb_owner;

RESET ROLE;
COMMIT;
