-- BP08 read-only reconciliation of BP33 attendance evidence for completed shifts.
-- Reports recorded evidence only; does not infer missing attendance or assignments.
BEGIN;

CREATE FUNCTION sw_police.completed_shift_attendance_at_tick(p_tick bigint)
RETURNS TABLE (
  shift_instance_id uuid,
  shift_ref text,
  unit_id text,
  shift_start_tick bigint,
  shift_end_tick bigint,
  employment_id text,
  person_id integer,
  attendance_ref text,
  attendance_status text,
  attendance_verification_status text,
  attendance_evidence_state text,
  actual_start_tick bigint,
  actual_end_tick bigint,
  attendance_recorded_tick bigint,
  attendance_source_ref text
)
LANGUAGE plpgsql STABLE
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_completed_attendance$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 completed-shift attendance reader requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT shift.shift_instance_id,shift.shift_ref,shift.unit_id,
         shift.start_tick,shift.end_tick,attendance.employment_id,
         attendance.person_id,attendance.attendance_ref,
         attendance.attendance_status,attendance.verification_status,
         CASE
           WHEN attendance.verification_status='disputed' THEN 'disputed'
           WHEN attendance.verification_status<>'verified' THEN 'reported_unverified'
           WHEN attendance.attendance_status='absent' THEN 'verified_absent'
           WHEN attendance.attendance_status='excused' THEN 'verified_excused'
           WHEN attendance.attendance_status='unverified' THEN 'reported_unverified'
           ELSE 'verified'
         END,
         attendance.actual_start_tick,attendance.actual_end_tick,
         attendance.recorded_tick,attendance.source_ref
  FROM sw_police.duty_shift_instance shift
  JOIN sw_hr.actual_attendance_reference attendance
    ON attendance.planned_shift_ref=shift.shift_ref
   AND attendance.recorded_tick<=p_tick
  WHERE shift.shift_state='completed'
    AND shift.end_tick<=p_tick
  ORDER BY shift.end_tick,shift.shift_ref,attendance.employment_id;
END
$bp08_completed_attendance$;

COMMENT ON FUNCTION sw_police.completed_shift_attendance_at_tick(bigint) IS
  'Read-only historical reconciliation of BP33 attendance evidence against completed BP08 shifts. Returns only actual attendance records recorded by the requested tick, joined by planned_shift_ref=shift_ref. It does not infer absence of attendance, create assignments, or claim roster coverage.';

REVOKE ALL ON FUNCTION sw_police.completed_shift_attendance_at_tick(bigint)
  FROM PUBLIC,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.completed_shift_attendance_at_tick(bigint)
  TO sw_game_readonly;

COMMIT;
