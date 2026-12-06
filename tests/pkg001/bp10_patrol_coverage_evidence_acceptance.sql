\set ON_ERROR_STOP on
BEGIN;
DO $bp10$
DECLARE coverage_def text;
BEGIN
 IF to_regprocedure('sw_police.patrol_coverage_evidence(uuid)') IS NULL THEN
  RAISE EXCEPTION 'BP10 verified checkpoint coverage reader is missing';
 END IF;
 IF NOT has_function_privilege('sw_game_readonly',
   'sw_police.patrol_coverage_evidence(uuid)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
   'sw_police.patrol_coverage_evidence(uuid)','EXECUTE') THEN
  RAISE EXCEPTION 'BP10 coverage evidence reader grants are incorrect';
 END IF;
 IF has_table_privilege('sw_game_readonly','sw_police.patrol_checkpoint_event','SELECT')
 OR has_table_privilege('sw_game_command','sw_police.patrol_checkpoint_event','SELECT') THEN
  RAISE EXCEPTION 'BP10 raw checkpoint ledger must remain inaccessible';
 END IF;
 IF position('verified_checkpoint_presence' IN
   pg_get_functiondef('sw_police.patrol_coverage_evidence(uuid)'::regprocedure))=0
 OR position('no_verified_presence' IN
   pg_get_functiondef('sw_police.patrol_coverage_evidence(uuid)'::regprocedure))=0 THEN
  RAISE EXCEPTION 'BP10 coverage reader does not distinguish evidence from no evidence';
 END IF;
 IF position('target_presence_minutes' IN
   pg_get_functiondef('sw_police.patrol_coverage_evidence(uuid)'::regprocedure))=0 THEN
  RAISE EXCEPTION 'BP10 planned minutes are not reported separately from verified presence';
 END IF;
 coverage_def:=pg_get_functiondef('sw_police.patrol_coverage_evidence(uuid)'::regprocedure);
 IF position('DISTINCT ON' IN coverage_def)=0
    OR position('effective_tick DESC' IN coverage_def)=0
    OR position('unverified_checkpoint_count' IN coverage_def)=0
    OR position('checkpoint_gap_percent' IN coverage_def)=0 THEN
  RAISE EXCEPTION 'BP10 coverage variance does not use the latest outcome per checkpoint and report the gap';
 END IF;
END
$bp10$;
ROLLBACK;
