\set ON_ERROR_STOP on
BEGIN;
DO $bp32_controlled$
BEGIN
 IF EXISTS(SELECT 1 FROM sw_training.qualification_definition)
 OR EXISTS(SELECT 1 FROM sw_training.qualification_award_authority) THEN
   RAISE EXCEPTION 'BP32 must not seed unapproved standards or NPC awards';
 END IF;
 IF to_regprocedure('sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text)') IS NULL
 OR to_regprocedure('sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)') IS NULL THEN
   RAISE EXCEPTION 'BP32 controlled definition or award writer is missing';
 END IF;
 IF has_table_privilege('sw_game_command','sw_training.qualification_definition','INSERT')
 OR has_table_privilege('sw_game_command','sw_training.qualification_award_authority','INSERT') THEN
   RAISE EXCEPTION 'BP32 game command role can bypass controlled writers';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
   'sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
   'sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)','EXECUTE') THEN
   RAISE EXCEPTION 'BP32 controlled writers are not granted to game command role';
 END IF;
 IF to_regprocedure('sw_training.publish_qualification_award_to_bp06(text,text,text)') IS NULL
 OR NOT has_function_privilege('sw_game_command',
   'sw_training.publish_qualification_award_to_bp06(text,text,text)','EXECUTE') THEN
   RAISE EXCEPTION 'BP32 award publication into BP06 is missing or unavailable';
 END IF;
 IF position('a.approver_ref=NEW.actor_ref' IN pg_get_functiondef(
   'sw_training.require_authorised_bp32_award_for_bp06()'::regprocedure))=0
 OR position('a.authority_decision_ref=NEW.authority_ref' IN pg_get_functiondef(
   'sw_training.require_authorised_bp32_award_for_bp06()'::regprocedure))=0
 OR position('qualification_definition' IN pg_get_functiondef(
   'sw_training.require_authorised_bp32_award_for_bp06()'::regprocedure))=0 THEN
   RAISE EXCEPTION 'BP06 guard does not bind the exact BP32 award, approver, decision and definition';
 END IF;
END
$bp32_controlled$;
ROLLBACK;
SELECT 'BP32 controlled qualification definition and award acceptance passed' AS result;
