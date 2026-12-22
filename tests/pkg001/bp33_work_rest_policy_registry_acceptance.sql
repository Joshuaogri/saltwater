\set ON_ERROR_STOP on
DO $bp33_work_rest_policy$
DECLARE v_count bigint; v_trigger_count integer;
BEGIN
  IF to_regclass('sw_hr.work_rest_policy_version') IS NULL THEN
    RAISE EXCEPTION 'BP33 work/rest policy registry missing';
  END IF;
  SELECT count(*) INTO v_count FROM sw_hr.work_rest_policy_version;
  IF v_count<>0 THEN
    RAISE EXCEPTION 'work/rest policy registry must not seed unapproved policy thresholds';
  END IF;
  SELECT count(*) INTO v_trigger_count
  FROM pg_trigger
  WHERE tgrelid='sw_hr.work_rest_policy_version'::regclass
    AND NOT tgisinternal
    AND tgname IN ('work_rest_policy_immutable','work_rest_policy_no_truncate');
  IF v_trigger_count<>2 THEN
    RAISE EXCEPTION 'work/rest policy history protections missing';
  END IF;
  IF has_table_privilege('sw_game_command','sw_hr.work_rest_policy_version','SELECT')
     OR has_table_privilege('sw_game_command','sw_hr.work_rest_policy_version','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_hr.work_rest_policy_version','INSERT') THEN
    RAISE EXCEPTION 'work/rest policy registry grants exceed read-only policy consumption';
  END IF;
  IF NOT has_table_privilege('sw_game_readonly','sw_hr.work_rest_policy_version','SELECT') THEN
    RAISE EXCEPTION 'readonly policy consumer cannot inspect work/rest policy registry';
  END IF;
END
$bp33_work_rest_policy$;
SELECT 'BP33 work/rest policy registry acceptance passed' AS result;
