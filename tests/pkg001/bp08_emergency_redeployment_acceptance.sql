\set ON_ERROR_STOP on
BEGIN;
DO $bp08_emergency$
DECLARE v_def text;
BEGIN
 IF to_regclass('sw_police.unit_emergency_redeployment_assessment') IS NULL
 OR to_regclass('sw_police.unit_emergency_redeployment_displacement') IS NULL
 OR to_regclass('sw_police.unit_emergency_redeployment_review_event') IS NULL
 OR to_regprocedure('sw_police.record_unit_emergency_redeployment_assessment(uuid,uuid,text,text,text,text,text,text,text,text,text,bigint,bigint,text,text)') IS NULL
 OR to_regprocedure('sw_police.confirm_unit_emergency_redeployment_displacement(uuid,text,text,bigint,text,text,text)') IS NULL
 OR to_regprocedure('sw_police.record_unit_emergency_redeployment_review(uuid,bigint,text,bigint,text,text,text,text,text)') IS NULL
 THEN RAISE EXCEPTION 'BP08 emergency redeployment assessment, displacement or review interface is missing'; END IF;
 SELECT pg_get_functiondef(
  'sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)'::regprocedure
 ) INTO v_def;
 IF position('unit_emergency_redeployment_assessment' IN v_def)=0
 OR position('unit_emergency_redeployment_displacement' IN v_def)=0
 OR position('review_due_tick' IN v_def)=0
 OR position('displaced.status=''reassigned''' IN v_def)=0 THEN
  RAISE EXCEPTION 'BP08 emergency deployment proposal is missing risk, displacement and timed-review gates';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM information_schema.columns
  WHERE table_schema='sw_police'
    AND table_name='unit_emergency_redeployment_displacement'
    AND column_name='authority_ref'
 ) THEN RAISE EXCEPTION 'BP08 emergency displacement must preserve the accepting command authority'; END IF;
 IF NOT has_function_privilege('sw_game_command',
  'sw_police.record_unit_emergency_redeployment_assessment(uuid,uuid,text,text,text,text,text,text,text,text,text,bigint,bigint,text,text)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
  'sw_police.confirm_unit_emergency_redeployment_displacement(uuid,text,text,bigint,text,text,text)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
  'sw_police.record_unit_emergency_redeployment_review(uuid,bigint,text,bigint,text,text,text,text,text)','EXECUTE')
 THEN RAISE EXCEPTION 'BP08 emergency redeployment controlled writer grants are incomplete'; END IF;
 IF has_table_privilege('sw_game_command','sw_police.unit_emergency_redeployment_assessment','INSERT')
 OR has_table_privilege('sw_game_command','sw_police.unit_emergency_redeployment_displacement','INSERT')
 OR has_table_privilege('sw_game_command','sw_police.unit_emergency_redeployment_review_event','INSERT')
 THEN RAISE EXCEPTION 'BP08 emergency redeployment must not expose direct table writes'; END IF;
 IF EXISTS(SELECT 1 FROM sw_police.unit_emergency_redeployment_assessment)
 OR EXISTS(SELECT 1 FROM sw_police.unit_emergency_redeployment_displacement)
 OR EXISTS(SELECT 1 FROM sw_police.unit_emergency_redeployment_review_event)
 THEN RAISE EXCEPTION 'opening emergency redeployment acceptance must not fabricate operational orders'; END IF;
END
$bp08_emergency$;
ROLLBACK;
SELECT 'BP08 emergency redeployment risk/displacement/review acceptance passed' AS result;
