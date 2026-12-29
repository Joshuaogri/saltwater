-- SW_CORE owner migration: retire the legacy configurable population ceiling.
-- BP03 owns the person ledger; SW_CORE owns the legacy world configuration table.
-- Saltwater has no fixed, configurable or dynamic citywide population admission ceiling.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;
DO $uncapped_world_config$
DECLARE
  v_constraint record;
BEGIN
  IF to_regclass('sw_core.world_config') IS NOT NULL
     AND EXISTS (
       SELECT 1 FROM information_schema.columns
       WHERE table_schema='sw_core' AND table_name='world_config'
         AND column_name='living_population_limit'
     ) THEN
    FOR v_constraint IN
      SELECT conname FROM pg_constraint
      WHERE conrelid='sw_core.world_config'::regclass
        AND contype='c'
        AND pg_get_constraintdef(oid) ILIKE '%living_population_limit%'
    LOOP
      EXECUTE format('ALTER TABLE sw_core.world_config DROP CONSTRAINT %I',v_constraint.conname);
    END LOOP;
    ALTER TABLE sw_core.world_config
      ALTER COLUMN living_population_limit DROP NOT NULL;
    UPDATE sw_core.world_config SET living_population_limit=NULL
      WHERE living_population_limit IS NOT NULL;
    COMMENT ON COLUMN sw_core.world_config.living_population_limit IS
      'Retired legacy setting. Saltwater has no citywide population admission ceiling; retained nullable for backward-compatible readers only.';
  END IF;
END
$uncapped_world_config$;
RESET ROLE;
COMMIT;
