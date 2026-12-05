-- BP08 consolidated roster eligibility: one read-only decision across existing authoritative gates.
-- Also makes BP33 leave cancellation visibility historical at the requested simulation tick.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.roster_slot_leave_coverage_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  employment_id text,
  shift_start_tick bigint,
  shift_end_tick bigint,
  leave_coverage_state text,
  conflicting_leave_refs text[],
  candidate_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_leave_coverage$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 leave coverage requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH candidate_shifts AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.personnel_id,c.employment_id,s.start_tick,s.end_tick
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
  ),
  coverage AS (
    SELECT c.*,
      e.employment_status,e.effective_from_tick AS employment_from_tick,
      e.effective_to_tick AS employment_to_tick,
      COALESCE(l.conflicting_leave_refs,ARRAY[]::text[]) AS leave_refs
    FROM candidate_shifts c
    LEFT JOIN sw_hr.employment e ON e.employment_id=c.employment_id
    LEFT JOIN LATERAL (
      SELECT array_agg(d.leave_ref ORDER BY d.effective_from_tick,d.leave_ref) AS conflicting_leave_refs
      FROM sw_hr.leave_decision d
      LEFT JOIN LATERAL (
        SELECT min(x.effective_tick) AS cancelled_from_tick
        FROM sw_hr.leave_cancellation_event x
        WHERE x.leave_ref=d.leave_ref AND x.effective_tick<=p_tick
      ) cancellation ON true
      WHERE d.employment_id=c.employment_id
        AND d.decision_status='approved'
        AND d.effective_from_tick<c.end_tick
        AND LEAST(d.effective_to_tick,COALESCE(cancellation.cancelled_from_tick,d.effective_to_tick))>c.start_tick
    ) l ON true
  )
  SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
         (SELECT p.personnel_id FROM sw_police.personnel p
           WHERE p.person_id=(SELECT e.person_id FROM sw_hr.employment e WHERE e.employment_id=c.employment_id)
           ORDER BY p.personnel_id LIMIT 1),
         c.employment_id,c.start_tick,c.end_tick,
         CASE
           WHEN c.employment_status IS DISTINCT FROM 'active'
             OR c.employment_from_tick IS NULL
             OR c.employment_from_tick>c.start_tick
             OR (c.employment_to_tick IS NOT NULL AND c.employment_to_tick<c.end_tick)
             THEN 'employment_episode_does_not_cover_full_shift'
           WHEN cardinality(c.leave_refs)>0 THEN 'approved_leave_overlaps_shift'
           ELSE 'no_approved_leave_overlap_full_shift'
         END,
         c.leave_refs,
         CASE
           WHEN c.employment_status IS DISTINCT FROM 'active'
             OR c.employment_from_tick IS NULL
             OR c.employment_from_tick>c.start_tick
             OR (c.employment_to_tick IS NOT NULL AND c.employment_to_tick<c.end_tick)
             THEN 'leave_coverage_blocked'
           WHEN cardinality(c.leave_refs)>0 THEN 'leave_coverage_blocked'
           ELSE 'leave_coverage_verified_for_recorded_leave'
         END
  FROM coverage c
  JOIN sw_police.personnel p
    ON p.person_id=(SELECT e.person_id FROM sw_hr.employment e WHERE e.employment_id=c.employment_id)
  ORDER BY c.roster_plan_id,c.shift_instance_id,c.slot_ref,p.personnel_id;
END
$bp08_leave_coverage$;

CREATE FUNCTION sw_police.roster_slot_eligibility_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  unit_id text,
  personnel_id uuid,
  employment_id text,
  qualification_state text,
  membership_state text,
  employment_availability_state text,
  leave_coverage_state text,
  conflicting_leave_refs text[],
  work_rest_state text,
  eligibility_state text,
  blocker_codes text[]
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08_roster_eligibility$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 roster eligibility requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH evaluated AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.unit_id,c.personnel_id,c.employment_id,c.qualification_state,
           c.membership_state,c.employment_availability_state,c.candidate_state,
           leave.leave_coverage_state,leave.conflicting_leave_refs,
           work.work_rest_state,work.candidate_state AS work_rest_candidate_state
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    LEFT JOIN LATERAL sw_police.roster_slot_leave_coverage_at_tick(p_tick) leave
      ON leave.roster_plan_id=c.roster_plan_id
     AND leave.shift_instance_id=c.shift_instance_id
     AND leave.coverage_slot_id=c.coverage_slot_id
     AND leave.personnel_id=c.personnel_id
    LEFT JOIN LATERAL sw_police.roster_slot_work_rest_readiness_at_tick(p_tick) work
      ON work.roster_plan_id=c.roster_plan_id
     AND work.shift_instance_id=c.shift_instance_id
     AND work.coverage_slot_id=c.coverage_slot_id
     AND work.personnel_id=c.personnel_id
  ),
  classified AS (
    SELECT e.*,
      array_remove(ARRAY[
        CASE WHEN e.candidate_state<>'rank_qualification_membership_availability_fit_only'
          THEN 'base_candidate_gate:'||e.candidate_state END,
        CASE WHEN e.leave_coverage_state IS NULL
          THEN 'leave_coverage_unavailable'
          WHEN e.leave_coverage_state<>'no_approved_leave_overlap_full_shift'
          THEN 'leave:'||e.leave_coverage_state END,
        CASE WHEN e.work_rest_state IS NULL
          THEN 'work_rest_evaluation_unavailable'
          WHEN e.work_rest_state<>'work_rest_limits_fit_verified_history'
          THEN 'work_rest:'||e.work_rest_state END
      ],NULL)::text[] AS blockers
    FROM evaluated e
  )
  SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
         c.unit_id,c.personnel_id,c.employment_id,c.qualification_state,
         c.membership_state,c.employment_availability_state,
         c.leave_coverage_state,c.conflicting_leave_refs,c.work_rest_state,
         CASE WHEN cardinality(c.blockers)=0
           THEN 'eligible_for_controlled_assignment_only'
           ELSE 'blocked' END,
         c.blockers
  FROM classified c
  ORDER BY c.roster_plan_id,c.shift_instance_id,c.slot_ref,c.personnel_id;
END
$bp08_roster_eligibility$;

COMMENT ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint) IS
  'Consolidated read-only BP08 NPC roster eligibility projection. Requires verified qualification, effective unit membership, BP33 employment availability, full-shift BP33 leave coverage and BP33 work/rest fit on verified attendance history. A fit is eligibility for a subsequent controlled assignment decision only; it is not an assignment, authorisation, publication or deployment.';

REVOKE ALL ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;

COMMIT;
