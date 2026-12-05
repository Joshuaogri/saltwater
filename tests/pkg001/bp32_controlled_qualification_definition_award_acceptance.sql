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
END
$bp32_controlled$;
ROLLBACK;
SELECT 'BP32 controlled qualification definition and award acceptance passed' AS result;
