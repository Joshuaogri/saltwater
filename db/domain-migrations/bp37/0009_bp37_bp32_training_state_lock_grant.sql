-- BP32 controlled opening-baseline evidence writers lock the runtime row
-- at tick zero. Grant only SELECT plus UPDATE(singleton), not state mutation.
BEGIN;
GRANT USAGE ON SCHEMA sw_runtime TO sw_training_owner;
GRANT SELECT ON TABLE sw_runtime.state TO sw_training_owner;
GRANT UPDATE(singleton) ON TABLE sw_runtime.state TO sw_training_owner;
DO $verify$
BEGIN
  IF NOT has_schema_privilege('sw_training_owner','sw_runtime','USAGE')
     OR NOT has_table_privilege('sw_training_owner','sw_runtime.state','SELECT')
     OR NOT has_column_privilege('sw_training_owner','sw_runtime.state','singleton','UPDATE')
     OR has_column_privilege('sw_training_owner','sw_runtime.state','state','UPDATE')
     OR has_column_privilege('sw_training_owner','sw_runtime.state','player_present','UPDATE')
     OR has_column_privilege('sw_training_owner','sw_runtime.state','bootstrap_open','UPDATE')
     OR has_column_privilege('sw_training_owner','sw_runtime.state','world_tick','UPDATE') THEN
    RAISE EXCEPTION 'BP37 BP32 training runtime lock grant must be SELECT plus singleton-only UPDATE';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_training'
      AND p.proname='record_opening_baseline_qualification_evidence'
      AND pg_get_userbyid(p.proowner)='sw_training_owner'
      AND p.prosecdef
  ) THEN
    RAISE EXCEPTION 'BP32 opening-baseline evidence writer owner/security-definer contract is missing';
  END IF;
END
$verify$;
COMMIT;
