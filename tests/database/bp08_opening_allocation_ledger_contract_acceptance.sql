\set ON_ERROR_STOP on
DO $bp08_opening_allocation_contract$
DECLARE
  v_owner text;
  v_triggers integer;
BEGIN
  IF to_regclass('sw_police.opening_personnel_allocation') IS NULL THEN
    RAISE EXCEPTION 'BP08 opening personnel allocation ledger is missing';
  END IF;
  SELECT pg_get_userbyid(c.relowner) INTO v_owner
  FROM pg_class c WHERE c.oid='sw_police.opening_personnel_allocation'::regclass;
  IF v_owner<>'sw_police_owner' THEN
    RAISE EXCEPTION 'opening allocation ledger owner mismatch: %',v_owner;
  END IF;

  IF NOT has_table_privilege('sw_game_command','sw_police.opening_personnel_allocation','SELECT')
     OR NOT has_table_privilege('sw_game_readonly','sw_police.opening_personnel_allocation','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.opening_personnel_allocation','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.opening_personnel_allocation','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.opening_personnel_allocation','DELETE')
     OR has_table_privilege('sw_game_readonly','sw_police.opening_personnel_allocation','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.opening_personnel_allocation','UPDATE')
     OR has_table_privilege('sw_game_readonly','sw_police.opening_personnel_allocation','DELETE') THEN
    RAISE EXCEPTION 'opening allocation ledger must be read-only to game roles';
  END IF;

  SELECT count(*) INTO v_triggers
  FROM pg_trigger
  WHERE tgrelid='sw_police.opening_personnel_allocation'::regclass
    AND NOT tgisinternal
    AND tgname IN ('opening_personnel_allocation_immutable','opening_personnel_allocation_no_truncate');
  IF v_triggers<>2 THEN
    RAISE EXCEPTION 'opening allocation ledger must have row mutation and truncate guards';
  END IF;

  IF (SELECT count(*) FROM sw_police.opening_personnel_allocation)<>0 THEN
    RAISE EXCEPTION 'schema installation must not materialise opening personnel allocations';
  END IF;
END
$bp08_opening_allocation_contract$;
SELECT 'BP08 immutable opening allocation ledger contract acceptance passed' AS result;
