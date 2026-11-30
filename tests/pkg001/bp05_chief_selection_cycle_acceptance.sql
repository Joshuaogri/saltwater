\set ON_ERROR_STOP on
DO $test$
DECLARE
  v_cycle regclass := to_regclass('sw_police.chief_selection_cycle');
  v_assessment regclass := to_regclass('sw_police.chief_interview_assessment');
  v_fn regprocedure;
BEGIN
  IF v_cycle IS NULL OR v_assessment IS NULL THEN
    RAISE EXCEPTION 'BP05 Chief selection-cycle or assessment table is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid=v_assessment AND conname='chief_interview_assessment_cycle_fk'
      AND contype='f'
  ) THEN RAISE EXCEPTION 'interview assessment cycle foreign key is missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger WHERE tgrelid=v_cycle
      AND tgname='chief_selection_cycle_immutable' AND NOT tgisinternal
  ) THEN RAISE EXCEPTION 'frozen selection-cycle immutability trigger is missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger WHERE tgrelid=v_assessment
      AND tgname='chief_interview_assessment_immutable' AND NOT tgisinternal
  ) THEN RAISE EXCEPTION 'interview assessment immutability trigger is missing'; END IF;
  v_fn:=to_regprocedure('sw_police.record_chief_selection_cycle(uuid,uuid,text,integer,jsonb,text)');
  IF v_fn IS NULL OR NOT EXISTS (
    SELECT 1 FROM pg_proc WHERE oid=v_fn AND prosecdef
  ) THEN RAISE EXCEPTION 'controlled SECURITY DEFINER selection-cycle writer is missing'; END IF;
  v_fn:=to_regprocedure('sw_police.record_chief_interview_assessment(uuid,uuid,uuid,text,jsonb,text)');
  IF v_fn IS NULL OR NOT EXISTS (
    SELECT 1 FROM pg_proc WHERE oid=v_fn AND prosecdef
  ) THEN RAISE EXCEPTION 'controlled SECURITY DEFINER interview writer is missing'; END IF;
  IF position('v_terminal_kind' in pg_get_functiondef(
       to_regprocedure('sw_police.record_chief_selection_cycle(uuid,uuid,text,integer,jsonb,text)')
     ))=0
     OR position('mandatory-retirement succession must open at the outgoing term exclusive boundary'
       in pg_get_functiondef(
         to_regprocedure('sw_police.record_chief_selection_cycle(uuid,uuid,text,integer,jsonb,text)')
       ))=0 THEN
    RAISE EXCEPTION 'selection-cycle writer does not support the exact mandatory-retirement boundary';
  END IF;
  IF has_table_privilege('sw_game_command',v_cycle,'INSERT')
     OR has_table_privilege('sw_game_command',v_assessment,'INSERT') THEN
    RAISE EXCEPTION 'game command role must use controlled BP05 writers, not direct table inserts';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_police.record_chief_selection_cycle(uuid,uuid,text,integer,jsonb,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.record_chief_interview_assessment(uuid,uuid,uuid,text,jsonb,text)','EXECUTE') THEN
    RAISE EXCEPTION 'game command role is missing controlled BP05 writer execution';
  END IF;
END
$test$;
