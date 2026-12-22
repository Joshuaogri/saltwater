\set ON_ERROR_STOP on
DO $bp08_completed_attendance$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('sw_police.completed_shift_attendance_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 completed-shift attendance reader missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.completed_shift_attendance_at_tick(bigint)'::regprocedure)
    INTO v_def;
  IF position('actual_attendance_reference' IN v_def)=0
     OR position('planned_shift_ref=shift.shift_ref' IN v_def)=0
     OR position('shift.shift_state=''completed''' IN v_def)=0
     OR position('shift.end_tick<=p_tick' IN v_def)=0
     OR position('attendance.recorded_tick<=p_tick' IN v_def)=0
     OR position('verified_absent' IN v_def)=0
     OR position('reported_unverified' IN v_def)=0
     OR position('disputed' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 completed-shift attendance reader is missing history/effective-tick controls';
  END IF;
  IF has_function_privilege('sw_game_command',
       'sw_police.completed_shift_attendance_at_tick(bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP08 completed-shift attendance reader is exposed to command role';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
       'sw_police.completed_shift_attendance_at_tick(bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP08 readonly role cannot execute completed-shift attendance reader';
  END IF;
  BEGIN
    PERFORM * FROM sw_police.completed_shift_attendance_at_tick(-1);
    RAISE EXCEPTION 'negative tick accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 completed-shift attendance reader requires a non-negative simulation tick' THEN RAISE; END IF;
  END;
END
$bp08_completed_attendance$;
SELECT 'BP08 completed-shift attendance reconciliation acceptance passed' AS result;
