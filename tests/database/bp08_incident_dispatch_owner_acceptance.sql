\set ON_ERROR_STOP on
BEGIN;

DO $accept$
DECLARE
 v_result record;
 v_definition text;
 v_owner text;
BEGIN
 IF to_regclass('sw_police.unit_deployment_resource') IS NULL
    OR to_regclass('sw_police.unit_deployment_resource_event') IS NULL
    OR to_regclass('sw_police.unit_readiness') IS NULL THEN
  RAISE EXCEPTION 'BP08 incident dispatch relations are missing';
 END IF;
 SELECT pg_get_viewdef('sw_police.unit_readiness'::regclass,true) INTO v_definition;
 IF position('unit_resource_readiness_projection' IN v_definition)=0
    OR position('resources_ready' IN v_definition)=0
    OR position('AND false' IN v_definition)>0 THEN
  RAISE EXCEPTION 'BP08 unit-readiness adapter does not consume BP09 canonical resource readiness';
 END IF;
 IF to_regprocedure('sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,integer,text,text,text,text,bigint)') IS NULL
    OR to_regprocedure('sw_police.transition_unit_deployment(uuid,text,text,text,text,text,text,text,bigint)') IS NULL
    OR to_regprocedure('sw_police.assign_unit_deployment_vehicle(uuid,text,text,text,text,text,text,text,bigint)') IS NULL THEN
  RAISE EXCEPTION 'BP08 incident dispatch writer functions are missing';
 END IF;
 SELECT pg_get_userbyid(p.proowner),pg_get_functiondef(p.oid)
 INTO v_owner,v_definition
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='sw_police' AND p.proname='create_authorised_unit_deployment';
 IF v_owner<>'sw_police_owner'
    OR position('SECURITY DEFINER' IN v_definition)=0
    OR position('BP12 owns incident records' IN v_definition)=0 THEN
  RAISE EXCEPTION 'BP08 dispatch writer owner/security/BP12 fail-closed contract is incorrect';
 END IF;
 IF NOT has_function_privilege('sw_game_command','sw_police.bp11_dispatch_crew_candidates_at_tick(text,bigint,integer)','EXECUTE')
    OR has_function_privilege('sw_game_readonly','sw_police.bp11_dispatch_crew_candidates_at_tick(text,bigint,integer)','EXECUTE') THEN
  RAISE EXCEPTION 'BP08 dispatch crew candidate reader ACL is incorrect';
 END IF;
 IF NOT has_function_privilege('sw_game_command','sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,integer,text,text,text,text,bigint)','EXECUTE')
    OR has_function_privilege('sw_game_readonly','sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,integer,text,text,text,text,bigint)','EXECUTE') THEN
  RAISE EXCEPTION 'BP08 incident dispatch writer execute ACL is incorrect';
 END IF;
 SELECT pg_get_userbyid(p.proowner),pg_get_functiondef(p.oid) INTO v_owner,v_definition
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='sw_police' AND p.proname='assign_unit_deployment_vehicle';
 IF v_owner<>'sw_police_owner' OR position('SECURITY DEFINER' IN v_definition)=0 THEN
  RAISE EXCEPTION 'BP08 vehicle reservation writer owner/security contract is incorrect';
 END IF;
 IF NOT has_table_privilege('sw_game_command','sw_police.unit_deployment','SELECT')
    OR NOT has_table_privilege('sw_game_command','sw_police.unit_deployment_member','SELECT')
    OR NOT has_table_privilege('sw_game_command','sw_police.unit_profile','SELECT') THEN
  RAISE EXCEPTION 'BP08 dispatch selector read grants are incomplete';
 END IF;
 IF has_table_privilege('sw_game_command','sw_police.unit_deployment_resource','INSERT')
    OR has_table_privilege('sw_game_command','sw_police.unit_deployment_resource','UPDATE')
    OR has_table_privilege('sw_game_command','sw_police.unit_deployment_resource','DELETE')
    OR has_table_privilege('sw_game_command','sw_police.unit_deployment_resource_event','INSERT')
    OR has_table_privilege('sw_game_command','sw_police.unit_deployment_resource_event','UPDATE')
    OR has_table_privilege('sw_game_command','sw_police.unit_deployment_resource_event','DELETE') THEN
  RAISE EXCEPTION 'BP08 deployment-resource direct DML is exposed to game command';
 END IF;
 IF (SELECT count(*) FROM sw_police.unit_deployment_resource)<>0
    OR (SELECT count(*) FROM sw_police.unit_deployment_resource_event)<>0 THEN
  RAISE EXCEPTION 'BP08 incident dispatch migration seeded operational resource records';
 END IF;
END
$accept$;

SET LOCAL ROLE sw_game_command;
DO $fail_closed$
DECLARE
 v_result record;
BEGIN
 SELECT * INTO v_result
 FROM sw_police.create_authorised_unit_deployment(
   'SWPS-UNIT-PATROL',
   'general_patrol',
   1,
   ARRAY['00000000-0000-0000-0000-000000000001'::uuid],
   'BP12 absence acceptance probe',
   3,
   'npc-director:00000000-0000-0000-0000-000000000001',
   'bp08-fixture-authority',
   'bp08-fixture-source',
   'bp08-bp12-absent-probe',
   0
 );
 IF v_result.status<>'rejected' OR v_result.deployment_id IS NOT NULL THEN
  RAISE EXCEPTION 'BP11 dispatch did not fail closed while BP12 incident owner was absent';
 END IF;
END
$fail_closed$;
RESET ROLE;

DO $no_write$
BEGIN
 IF EXISTS(SELECT 1 FROM sw_police.unit_deployment WHERE idempotency_key='bp08-bp12-absent-probe') THEN
  RAISE EXCEPTION 'BP11 created a deployment without BP12 incident master';
 END IF;
END
$no_write$;

ROLLBACK;
