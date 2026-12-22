\set ON_ERROR_STOP on
DO $bp08_assignment_attendance$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('sw_police.roster_assignment_attendance_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 assignment-to-BP33 attendance reconciliation reader missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.roster_assignment_attendance_at_tick(bigint)'::regprocedure
  ) INTO v_def;
  IF position('actual_attendance_reference' IN v_def)=0
     OR position('planned_shift_ref' IN v_def)=0
     OR position('employment_availability_at_tick' IN v_def)=0
     OR position('not_yet_recorded' IN v_def)=0
     OR position('employment_reference_mismatch' IN v_def)=0
     OR position('attendance.recorded_tick<=p_tick' IN v_def)=0
     OR position('e.employment_id=attendance.employment_id' IN v_def)=0
     OR position('ORDER BY e.employment_id' IN v_def)>0
     OR position('LIMIT 1' IN v_def)>0 THEN
    RAISE EXCEPTION 'BP08 attendance reconciliation omits required BP33 matching or knowledge-time controls';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
    'sw_police.roster_assignment_attendance_at_tick(bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
    'sw_police.roster_assignment_attendance_at_tick(bigint)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) privilege
       WHERE p.oid='sw_police.roster_assignment_attendance_at_tick(bigint)'::regprocedure
         AND privilege.grantee=0 AND privilege.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP08 attendance reconciliation reader grants are incorrect';
  END IF;
  IF has_table_privilege('sw_game_command','sw_hr.actual_attendance_reference','INSERT')
     OR has_table_privilege('sw_game_command','sw_hr.actual_attendance_reference','UPDATE')
     OR has_table_privilege('sw_game_command','sw_hr.actual_attendance_reference','DELETE') THEN
    RAISE EXCEPTION 'BP08 must not grant direct BP33 attendance mutation';
  END IF;
END
$bp08_assignment_attendance$;
SELECT 'BP08 assignment-to-BP33 attendance reconciliation acceptance passed' AS result;
