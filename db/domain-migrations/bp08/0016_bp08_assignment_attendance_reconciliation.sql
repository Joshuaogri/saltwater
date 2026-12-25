-- BP08 read-only reconciliation of formal NPC roster assignments to BP33 attendance.
-- BP33 remains the only writer/authority for attendance evidence.
BEGIN;

CREATE FUNCTION sw_police.roster_assignment_attendance_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_assignment_id uuid,
  roster_plan_id uuid,
  shift_instance_id uuid,
  shift_ref text,
  unit_id text,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  person_id integer,
  assignment_state text,
  assignment_from_tick bigint,
  assignment_to_tick bigint,
  employment_id text,
  attendance_ref text,
  attendance_status text,
  attendance_verification_status text,
  attendance_evidence_state text,
  actual_start_tick bigint,
  actual_end_tick bigint,
  attendance_recorded_tick bigint,
  attendance_source_ref text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_assignment_attendance$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 assignment attendance reconciliation requires a non-negative simulation tick';
  END IF;

  -- BP33 owns actual attendance. Until its canonical source table exists,
  -- return roster assignments with explicit not-yet-recorded attendance.
  -- Never infer absence or create attendance evidence here.
  IF to_regclass('sw_hr.actual_attendance_reference') IS NULL THEN
    RETURN QUERY
    SELECT a.roster_assignment_id,a.roster_plan_id,s.shift_instance_id,
           s.shift_ref,s.unit_id,a.coverage_slot_id,c.slot_ref,
           a.personnel_id,p.person_id,a.assignment_state,
           a.effective_from_tick,a.effective_to_tick,
           NULL::text,NULL::text,NULL::text,NULL::text,
           'not_yet_recorded'::text,NULL::bigint,NULL::bigint,
           NULL::bigint,NULL::text
    FROM sw_police.duty_roster_assignment a
    JOIN sw_police.duty_shift_instance s ON s.shift_instance_id=a.shift_instance_id
    JOIN sw_police.duty_roster_coverage_slot c
      ON c.coverage_slot_id=a.coverage_slot_id
     AND c.shift_instance_id=a.shift_instance_id
    JOIN sw_police.personnel p ON p.personnel_id=a.personnel_id
    WHERE a.recorded_tick<=p_tick AND s.start_tick<=p_tick
    ORDER BY s.start_tick,s.shift_ref,c.slot_ref,p.person_id;
    RETURN;
  END IF;

  RETURN QUERY
(p_tick bigint)
RETURNS TABLE (
  roster_assignment_id uuid,
  roster_plan_id uuid,
  shift_instance_id uuid,
  shift_ref text,
  unit_id text,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  person_id integer,
  assignment_state text,
  assignment_from_tick bigint,
  assignment_to_tick bigint,
  employment_id text,
  attendance_ref text,
  attendance_status text,
  attendance_verification_status text,
  attendance_evidence_state text,
  actual_start_tick bigint,
  actual_end_tick bigint,
  attendance_recorded_tick bigint,
  attendance_source_ref text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_assignment_attendance$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 assignment attendance reconciliation requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT a.roster_assignment_id,a.roster_plan_id,s.shift_instance_id,
         s.shift_ref,s.unit_id,a.coverage_slot_id,c.slot_ref,
         a.personnel_id,p.person_id,a.assignment_state,
         a.effective_from_tick,a.effective_to_tick,
         attendance.employment_id,
         attendance.attendance_ref,attendance.attendance_status,
         attendance.verification_status,
         CASE
           WHEN attendance.attendance_ref IS NULL THEN 'not_yet_recorded'
           WHEN expected.employment_id IS NULL
             OR attendance.employment_id IS DISTINCT FROM expected.employment_id
             THEN 'employment_reference_mismatch'
           WHEN attendance.verification_status='disputed' THEN 'disputed'
           WHEN attendance.verification_status<>'verified' THEN 'reported_unverified'
           WHEN attendance.attendance_status='absent' THEN 'verified_absent'
           WHEN attendance.attendance_status='excused' THEN 'verified_excused'
           WHEN attendance.attendance_status='unverified' THEN 'reported_unverified'
           WHEN attendance.attendance_status IN ('present','late','early_departure')
             THEN 'verified_presence'
           ELSE 'verified_other_status'
         END,
         attendance.actual_start_tick,attendance.actual_end_tick,
         attendance.recorded_tick,attendance.source_ref
  FROM sw_police.duty_roster_assignment a
  JOIN sw_police.duty_shift_instance s
    ON s.shift_instance_id=a.shift_instance_id
  JOIN sw_police.duty_roster_coverage_slot c
    ON c.coverage_slot_id=a.coverage_slot_id
   AND c.shift_instance_id=a.shift_instance_id
  JOIN sw_police.personnel p ON p.personnel_id=a.personnel_id
  LEFT JOIN sw_hr.actual_attendance_reference attendance
    ON attendance.planned_shift_ref=s.shift_ref
   AND attendance.person_id=p.person_id
   AND attendance.recorded_tick<=p_tick
  LEFT JOIN LATERAL (
    SELECT e.employment_id
    FROM sw_hr.employment_availability_at_tick(s.start_tick) e
    WHERE e.person_id=p.person_id
      AND e.employment_id=attendance.employment_id
  ) expected ON attendance.attendance_ref IS NOT NULL
  WHERE a.recorded_tick<=p_tick
    AND s.start_tick<=p_tick
  ORDER BY s.start_tick,s.shift_ref,c.slot_ref,p.person_id,
           attendance.recorded_tick,attendance.attendance_ref;
END
$bp08_assignment_attendance$;

COMMENT ON FUNCTION sw_police.roster_assignment_attendance_at_tick(bigint) IS
  'Read-only reconciliation of formal BP08 NPC roster assignments to BP33 actual attendance evidence. Matches shift_ref to planned_shift_ref and the canonical person identity, then validates that exact attendance employment_id against BP33 employment availability effective at shift start. Missing attendance is reported as not_yet_recorded and never inferred as absence. BP33 remains authoritative for attendance recording and verification; this projection does not create attendance, assignments or deployment records.';

REVOKE ALL ON FUNCTION sw_police.roster_assignment_attendance_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_assignment_attendance_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;

COMMIT;
