-- BP08 candidate reader includes active and upcoming planned shifts.
-- p_tick is the evaluation/knowledge tick; candidate fitness is evaluated at shift start.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.roster_slot_npc_candidates_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  unit_id text,
  personnel_id uuid,
  post_id text,
  position_code text,
  substantive_rank_code text,
  rank_order smallint,
  qualification_state text,
  membership_state text,
  employment_id text,
  employment_availability_state text,
  candidate_state text,
  attendance_evidence_state text,
  attendance_status text,
  attendance_verification_status text,
  attendance_ref text
)
LANGUAGE plpgsql STABLE
AS $bp08$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 roster candidate reader requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT plan.roster_plan_id,shift.shift_instance_id,slot.coverage_slot_id,
         slot.slot_ref,shift.unit_id,candidate.personnel_id,candidate.post_id,
         candidate.position_code,candidate.substantive_rank_code,candidate.rank_order,
         candidate.qualification_state,
         CASE WHEN membership.membership_id IS NULL THEN 'no_effective_unit_membership'
              ELSE 'effective_unit_membership' END,
         availability.employment_id,
         COALESCE(availability.availability_status,'employment_availability_unverified'),
         CASE
           WHEN candidate.qualification_state<>'verified' THEN 'qualification_not_verified'
           WHEN membership.membership_id IS NULL THEN 'unit_membership_missing'
           WHEN availability.employment_id IS NULL THEN 'employment_availability_unverified'
           WHEN availability.availability_status='on_approved_leave' THEN 'on_approved_leave'
           ELSE 'rank_qualification_membership_availability_fit_only'
         END,
         CASE
           WHEN attendance.attendance_ref IS NULL THEN 'not_yet_recorded'
           WHEN attendance.verification_status='disputed' THEN 'disputed'
           WHEN attendance.verification_status<>'verified' THEN 'reported_unverified'
           WHEN attendance.attendance_status='absent' THEN 'verified_absent'
           WHEN attendance.attendance_status='excused' THEN 'verified_excused'
           WHEN attendance.attendance_status='unverified' THEN 'reported_unverified'
           ELSE 'verified'
         END,
         attendance.attendance_status,
         attendance.verification_status,
         attendance.attendance_ref
  FROM sw_police.duty_roster_plan plan
  JOIN sw_police.duty_shift_instance shift
    ON shift.roster_plan_id=plan.roster_plan_id
   AND shift.shift_state='planned'
   AND shift.end_tick>p_tick
  JOIN sw_police.duty_roster_coverage_slot slot
    ON slot.shift_instance_id=shift.shift_instance_id
  JOIN sw_police.authorised_post post
    ON post.position_id=slot.position_id
   AND sw_police.authorised_post_component_owner_at(post.post_id,shift.start_tick)=shift.unit_id
  JOIN LATERAL sw_police.unit_vacancy_qualification_candidates_at_tick(shift.start_tick) candidate
    ON candidate.post_id=post.post_id
  LEFT JOIN LATERAL (
    SELECT m.membership_id
    FROM sw_police.unit_membership m
    WHERE m.personnel_id=candidate.personnel_id
      AND m.unit_id=shift.unit_id
      AND m.effective_from_tick<=shift.start_tick
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=shift.end_tick)
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=shift.end_tick)
    ORDER BY m.effective_from_tick DESC,m.membership_id
    LIMIT 1
  ) membership ON true
  LEFT JOIN sw_police.personnel personnel
    ON personnel.personnel_id=candidate.personnel_id
  LEFT JOIN LATERAL (
    SELECT a.employment_id,a.availability_status
    FROM sw_hr.employment_availability_at_tick(shift.start_tick) a
    WHERE a.person_id=personnel.person_id
    ORDER BY a.employment_id
    LIMIT 1
  ) availability ON true
  LEFT JOIN sw_hr.actual_attendance_reference attendance
    ON attendance.employment_id=availability.employment_id
   AND attendance.planned_shift_ref=shift.shift_ref
   AND attendance.recorded_tick<=p_tick
  WHERE plan.lifecycle_state IN ('authorised','published')
    AND plan.effective_from_tick<=shift.start_tick
    AND (plan.effective_to_tick IS NULL OR plan.effective_to_tick>=shift.end_tick)
  ORDER BY plan.roster_plan_id,shift.shift_instance_id,slot.slot_ref,
           candidate.rank_order,candidate.personnel_id;
END
$bp08$;

COMMENT ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint) IS
  'Read-only BP08 roster candidate projection for active and upcoming planned shifts (shift.end_tick>p_tick). p_tick is the knowledge/evaluation tick; rank, qualification, post ownership, unit membership and BP33 employment availability are evaluated for the full shift at shift.start_tick/end_tick. Attendance evidence is historical and visible only when recorded by p_tick. Does not create assignments or deployment authority.';

COMMIT;
