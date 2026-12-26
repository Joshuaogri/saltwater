\set ON_ERROR_STOP on
BEGIN;
DO $accept$
DECLARE v_owner text; v_definition text;
BEGIN
 IF to_regclass('sw_police.dispatch_route_assessment') IS NULL
    OR to_regprocedure('sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)') IS NULL THEN
  RAISE EXCEPTION 'BP10 dispatch route assessment interface is missing';
 END IF;
 SELECT pg_get_userbyid(c.relowner) INTO v_owner FROM pg_class c
 WHERE c.oid='sw_police.dispatch_route_assessment'::regclass;
 IF v_owner<>'sw_police_owner' THEN RAISE EXCEPTION 'BP10 route assessment owner mismatch'; END IF;
 SELECT pg_get_userbyid(p.proowner),pg_get_functiondef(p.oid)
 INTO v_owner,v_definition FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='sw_police' AND p.proname='record_dispatch_route_assessment';
 IF v_owner<>'sw_police_owner' OR position('SECURITY DEFINER' IN v_definition)=0
    OR position('current running player-present world tick' IN v_definition)=0 THEN
  RAISE EXCEPTION 'BP10 route evidence writer owner/security/tick contract is incorrect';
 END IF;
 IF NOT has_function_privilege('sw_game_command','sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)','EXECUTE')
    OR has_function_privilege('sw_game_readonly','sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)','EXECUTE')
    OR NOT has_table_privilege('sw_game_command','sw_police.dispatch_route_assessment','SELECT')
    OR has_table_privilege('sw_game_command','sw_police.dispatch_route_assessment','INSERT')
    OR has_table_privilege('sw_game_command','sw_police.dispatch_route_assessment','UPDATE')
    OR has_table_privilege('sw_game_command','sw_police.dispatch_route_assessment','DELETE') THEN
  RAISE EXCEPTION 'BP10 route evidence writer/read ACL is incorrect';
 END IF;
 IF (SELECT count(*) FROM sw_police.dispatch_route_assessment)<>0 THEN
  RAISE EXCEPTION 'BP10 route assessment migration seeded operational records';
 END IF;
END
$accept$;
ROLLBACK;
