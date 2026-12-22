\set ON_ERROR_STOP on
DO $bp08$
BEGIN
  IF to_regclass('sw_police.bp08_schema_migration') IS NULL THEN
    RAISE EXCEPTION 'BP08 migration ledger missing';
  END IF;
  IF (SELECT count(*) FROM sw_police.bp08_schema_migration)<>3 THEN
    RAISE EXCEPTION 'BP08 must install all three ordered owner migrations';
  END IF;
  IF (SELECT count(*) FROM sw_police.unit_profile)<>31 THEN
    RAISE EXCEPTION 'BP08 opening unit catalogue is incomplete';
  END IF;
  IF NOT has_function_privilege('sw_game_command','sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly','sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP08 assignment writer ACL is not command-only';
  END IF;
END
$bp08$;

-- Execute each read path against an empty disposable world so SQL bodies and
-- upstream contracts are actually resolved, without inventing personnel data.
SELECT count(*) FROM sw_police.unit_command_roles_at_tick(0);
SELECT count(*) FROM sw_police.unit_post_staffing_at_tick(0);
SELECT count(*) FROM sw_police.unit_assigned_post_qualification_candidates_at_tick(0);
SELECT count(*) FROM sw_police.roster_slot_npc_candidates_at_tick(0);
SELECT count(*) FROM sw_police.roster_slot_work_rest_readiness_at_tick(0);
SELECT count(*) FROM sw_police.roster_slot_leave_coverage_at_tick(0);
SELECT count(*) FROM sw_police.roster_slot_eligibility_at_tick(0);
