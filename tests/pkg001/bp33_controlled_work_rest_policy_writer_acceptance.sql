\set ON_ERROR_STOP on
DO $bp33_work_rest_writer$
BEGIN
  IF to_regclass('sw_hr.work_rest_policy_event') IS NULL THEN
    RAISE EXCEPTION 'BP33 policy event ledger missing';
  END IF;
  IF to_regprocedure('sw_hr.record_work_rest_policy_version(text,integer,text,bigint,bigint,bigint,bigint,bigint,bigint,integer,text,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'controlled BP33 policy writer missing';
  END IF;
  IF has_function_privilege('sw_game_readonly',
       'sw_hr.record_work_rest_policy_version(text,integer,text,bigint,bigint,bigint,bigint,bigint,bigint,integer,text,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_hr.record_work_rest_policy_version(text,integer,text,bigint,bigint,bigint,bigint,bigint,bigint,integer,text,text,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP33 policy writer role grants are incorrect';
  END IF;
  IF has_table_privilege('sw_game_command','sw_hr.work_rest_policy_event','INSERT')
     OR NOT has_table_privilege('sw_game_readonly','sw_hr.work_rest_policy_event','SELECT') THEN
    RAISE EXCEPTION 'BP33 policy event ledger grants are incorrect';
  END IF;
END
$bp33_work_rest_writer$;
SELECT 'BP33 controlled work/rest policy writer acceptance passed' AS result;
