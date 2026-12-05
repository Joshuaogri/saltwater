\set ON_ERROR_STOP on
BEGIN;
DO $bp32_assessment$
DECLARE v_body text;
BEGIN
 IF to_regclass('sw_training.qualification_assessment_outcome') IS NULL
 OR to_regprocedure('sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text,text)') IS NULL THEN
   RAISE EXCEPTION 'BP32 assessment outcome register or controlled writer is missing';
 END IF;
 IF has_table_privilege('sw_game_command','sw_training.qualification_assessment_outcome','INSERT')
 OR has_table_privilege('sw_game_readonly','sw_training.qualification_assessment_outcome','SELECT') THEN
   RAISE EXCEPTION 'BP32 assessment outcome ledger has unintended direct access';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
 'sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text,text)','EXECUTE') THEN
   RAISE EXCEPTION 'BP32 assessment outcome writer is unavailable to game command';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger
   WHERE tgrelid='sw_training.qualification_award_authority'::regclass
   AND tgname='qualification_award_requires_passing_assessment'
   AND NOT tgisinternal AND tgenabled<>'D') THEN
   RAISE EXCEPTION 'BP32 award is not gated by a passing assessment outcome';
 END IF;
 v_body:=pg_get_functiondef('sw_training.require_passing_bp32_assessment()'::regprocedure);
 IF position('a.personnel_id=NEW.personnel_id' IN v_body)=0
 OR position('a.qualification_ref=NEW.qualification_ref' IN v_body)=0
 OR position('a.qualification_version=NEW.qualification_version' IN v_body)=0
 OR position('a.outcome=''pass''' IN v_body)=0
 OR position('a.assessment_ref=NEW.evidence_ref' IN v_body)=0 THEN
   RAISE EXCEPTION 'BP32 passing assessment gate does not bind the exact NPC, qualification, version and evidence ref';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_training.qualification_assessment_outcome) THEN
   RAISE EXCEPTION 'BP32 must not invent assessment outcomes or evidence';
 END IF;
END
$bp32_assessment$;
ROLLBACK;
SELECT 'BP32 assessment evidence gate acceptance passed' AS result;
