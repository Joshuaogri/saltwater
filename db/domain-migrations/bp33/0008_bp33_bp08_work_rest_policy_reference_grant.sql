-- BP33 grants BP08 REFERENCES only on the versioned work/rest policy registry.
-- BP08 already receives SELECT from 0005; no HR writes are granted.
BEGIN;
SET LOCAL ROLE sw_hr_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_owner') IS NULL
     OR to_regclass('sw_hr.work_rest_policy_version') IS NULL THEN
    RAISE EXCEPTION 'BP08 exact work/rest policy binding requires the BP33-owned versioned registry';
  END IF;
END
$preflight$;
GRANT REFERENCES ON TABLE sw_hr.work_rest_policy_version TO sw_police_owner;
GRANT USAGE ON SCHEMA sw_hr TO sw_game_command;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','REFERENCES')
     OR NOT has_schema_privilege('sw_game_command','sw_hr','USAGE')
     OR has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','INSERT')
     OR has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','UPDATE')
     OR has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','DELETE') THEN
    RAISE EXCEPTION 'BP33 BP08 work/rest grant must remain REFERENCES-only in addition to the existing read-only grant';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
