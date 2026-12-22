\set ON_ERROR_STOP on
DO $bp08$
BEGIN
  IF to_regclass('sw_police.bp08_schema_migration') IS NULL THEN
    RAISE EXCEPTION 'BP08 migration ledger missing';
  END IF;
  IF (SELECT count(*) FROM sw_police.bp08_schema_migration)<>3 THEN
    RAISE EXCEPTION 'BP08 must install all three ordered owner migrations';
  END IF;
  IF to_regclass('sw_police.position_qualification_policy') IS NULL
     OR to_regclass('sw_police.position_qualification_requirement') IS NULL THEN
    RAISE EXCEPTION 'BP08 position qualification policy and requirement tables are missing';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.position_qualification_requirement','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.position_qualification_requirement','UPDATE') THEN
    RAISE EXCEPTION 'BP08 qualification requirements must remain read-only to game roles';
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

-- Verify the BP05-owned temporal post-owner reader against its disposable authorised post.
DO $bp05_reader$
BEGIN
  IF sw_police.authorised_post_component_owner_at('BP08-FIXTURE-POST',0)<>'SWPS-UNIT-PATROL' THEN
    RAISE EXCEPTION 'BP05 temporal authorised-post owner reader returned the wrong component';
  END IF;
  BEGIN
    PERFORM sw_police.authorised_post_component_owner_at('BP08-FIXTURE-POST',-1);
    RAISE EXCEPTION 'BP05 reader accepted a negative tick';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP05 reader accepted a negative tick' THEN RAISE; END IF;
  END;
END
$bp05_reader$;

-- Verify the BP05-owned temporal post-owner reader against its disposable authorised post.
DO $bp05_reader$
BEGIN
  IF sw_police.authorised_post_component_owner_at('BP08-FIXTURE-POST',0)<>'SWPS-UNIT-PATROL' THEN
    RAISE EXCEPTION 'BP05 temporal authorised-post owner reader returned the wrong component';
  END IF;
  BEGIN
    PERFORM sw_police.authorised_post_component_owner_at('BP08-FIXTURE-POST',-1);
    RAISE EXCEPTION 'BP05 reader accepted a negative tick';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP05 reader accepted a negative tick' THEN RAISE; END IF;
  END;
END
$bp05_reader$;

-- Execute each read path against an empty disposable world so SQL bodies and
-- upstream contracts are actually resolved, without inventing personnel data.
SELECT count(*) FROM sw_police.unit_command_roles_at_tick(0);
SELECT count(*) FROM sw_police.unit_post_staffing_at_tick(0);
SELECT count(*) FROM sw_police.unit_assigned_post_qualification_candidates_at_tick(0);
SELECT count(*) FROM sw_police.roster_slot_npc_candidates_at_tick(0);
SELECT count(*) FROM sw_police.roster_slot_work_rest_readiness_at_tick(0);
SELECT count(*) FROM sw_police.roster_slot_leave_coverage_at_tick(0);
SELECT count(*) FROM sw_police.roster_slot_eligibility_at_tick(0);
