\set ON_ERROR_STOP on
BEGIN;
DO $bp32_assessment_authority$
DECLARE v_body text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM information_schema.columns
   WHERE table_schema='sw_training' AND table_name='qualification_assessment_outcome'
   AND column_name='assessment_authority_decision_ref' AND is_nullable='NO') THEN
   RAISE EXCEPTION 'BP32 assessment authority decision is not mandatory';
 END IF;
 IF to_regprocedure('sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text,text)') IS NULL THEN
   RAISE EXCEPTION 'BP32 authority-bound assessment writer is missing';
 END IF;
 IF has_function_privilege('sw_game_command',
 'sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text)','EXECUTE') THEN
   RAISE EXCEPTION 'BP32 legacy unauthorised assessment writer remains executable';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
 'sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text,text)','EXECUTE') THEN
   RAISE EXCEPTION 'BP32 authority-bound assessment writer is unavailable';
 END IF;
 v_body:=pg_get_functiondef('sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text,text)'::regprocedure);
 IF position('decision_authorises' IN v_body)=0
 OR position('qualification_assessment' IN v_body)=0
 OR position('p_assessment_authority_decision_ref' IN v_body)=0
 OR position('p_assessor_ref' IN v_body)=0
 OR position('p_qualification_ref' IN v_body)=0 THEN
   RAISE EXCEPTION 'BP32 assessment writer does not enforce exact BP30 assessor authority';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_training.qualification_assessment_outcome) THEN
   RAISE EXCEPTION 'BP32 acceptance must not seed assessment records';
 END IF;
END
$bp32_assessment_authority$;
ROLLBACK;
SELECT 'BP32 assessment authority acceptance passed' AS result;
