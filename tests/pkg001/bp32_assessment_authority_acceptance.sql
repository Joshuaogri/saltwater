\set ON_ERROR_STOP on
BEGIN;
DO $bp32_director_assessment$
DECLARE v_body text;
BEGIN
 IF EXISTS(SELECT 1 FROM information_schema.columns
   WHERE table_schema='sw_training' AND table_name='qualification_assessment_outcome'
   AND column_name='assessment_authority_decision_ref') THEN
   RAISE EXCEPTION 'Routine BP32 NPC assessment still requires an individual BP30 decision';
 END IF;
 IF to_regprocedure('sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text)') IS NULL THEN
   RAISE EXCEPTION 'Controlled Director assessment writer is missing';
 END IF;
 IF to_regprocedure('sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text,text)') IS NOT NULL THEN
   RAISE EXCEPTION 'Obsolete per-assessment-authority writer remains';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
 'sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text)','EXECUTE') THEN
   RAISE EXCEPTION 'Director/game-command cannot record NPC assessment outcomes';
 END IF;
 IF has_table_privilege('sw_game_command','sw_training.qualification_assessment_outcome','INSERT')
 OR has_table_privilege('sw_game_readonly','sw_training.qualification_assessment_outcome','SELECT') THEN
   RAISE EXCEPTION 'BP32 assessment ledger direct access is too broad';
 END IF;
 v_body:=pg_get_functiondef('sw_training.record_qualification_assessment_outcome(text,uuid,text,text,text,bigint,text,text,text,text,text,text)'::regprocedure);
 IF position('decision_authorises' IN v_body)>0 THEN
   RAISE EXCEPTION 'Routine assessment writer still calls BP30 approval';
 END IF;
 IF position('qualification_definition' IN v_body)=0
 OR position('player_present' IN v_body)=0
 OR position('pg_advisory_xact_lock' IN v_body)=0 THEN
   RAISE EXCEPTION 'Director assessment writer lost standard, simulation-tick or replay-integrity checks';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_training.qualification_assessment_outcome) THEN
   RAISE EXCEPTION 'BP32 acceptance must not seed NPC assessment outcomes';
 END IF;
END
$bp32_director_assessment$;
ROLLBACK;
SELECT 'BP32 Director-managed NPC assessment acceptance passed' AS result;
