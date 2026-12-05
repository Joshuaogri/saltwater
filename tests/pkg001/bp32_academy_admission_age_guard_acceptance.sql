\set ON_ERROR_STOP on
BEGIN;
DO $bp32_academy$
DECLARE v_body text;
BEGIN
 IF to_regclass('sw_training.academy_admission_assessment') IS NULL
 OR to_regclass('sw_training.academy_admission_assessment_read') IS NULL
 OR to_regprocedure('sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)') IS NULL
 OR to_regprocedure('sw_training.require_admitted_academy_candidate(text,integer,bigint)') IS NULL THEN
   RAISE EXCEPTION 'BP32 academy admission register, read view or controlled functions are missing';
 END IF;
 IF has_table_privilege('sw_game_command','sw_training.academy_admission_assessment','INSERT')
 OR has_table_privilege('sw_game_command','sw_training.academy_admission_assessment','UPDATE')
 OR has_table_privilege('sw_game_readonly','sw_training.academy_admission_assessment','SELECT') THEN
   RAISE EXCEPTION 'BP32 academy admission ledger has unintended direct access';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
 'sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
 'sw_training.require_admitted_academy_candidate(text,integer,bigint)','EXECUTE')
 OR NOT has_table_privilege('sw_game_readonly','sw_training.academy_admission_assessment_read','SELECT') THEN
   RAISE EXCEPTION 'BP32 academy admission command/read permissions are incomplete';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger
   WHERE tgrelid='sw_training.academy_admission_assessment'::regclass
   AND tgname='academy_admission_assessment_immutable'
   AND NOT tgisinternal AND tgenabled<>'D') THEN
   RAISE EXCEPTION 'BP32 academy admission records are not protected as append-only';
 END IF;
 v_body:=pg_get_functiondef('sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)'::regprocedure);
 IF position('age_limit_years' IN v_body)=0
 OR position('v_age>35' IN v_body)=0
 OR position('deferred_birth_date_unverified' IN v_body)=0
 OR position('deferred_birth_date_invalid' IN v_body)=0
 OR position('world_date_at_tick' IN v_body)=0 THEN
   RAISE EXCEPTION 'BP32 academy admission does not enforce age 35 against verified historical calendar evidence';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_training.academy_admission_assessment) THEN
   RAISE EXCEPTION 'BP32 academy admission acceptance must not invent NPC admission decisions';
 END IF;
END
$bp32_academy$;
ROLLBACK;
SELECT 'BP32 academy admission age guard acceptance passed' AS result;
