-- Tick-zero opening shifts have no pre-world attendance history. Treat that exact
-- opening baseline as zero prior work, but never waive history requirements later.
CREATE OR REPLACE FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  employment_id text,
  work_rest_policy_ref text,
  work_rest_policy_version integer,
  work_rest_state text,
  prior_verified_work_ticks bigint,
  minimum_rest_ticks bigint,
  candidate_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_work_rest$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 work/rest readiness requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH candidates AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.personnel_id,c.employment_id,s.start_tick,s.end_tick,s.shift_ref,
           p.person_id
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
    JOIN sw_police.personnel p USING(personnel_id)
  ),
  policy_counts AS (
    SELECT c.shift_instance_id,count(w.work_rest_policy_id) AS policy_count,
           (array_agg(w.work_rest_policy_id ORDER BY w.policy_ref,w.policy_version))[1] AS policy_id
    FROM candidates c
    LEFT JOIN sw_hr.work_rest_policy_version w
      ON w.lifecycle_state='approved'
     AND w.effective_from_tick<=c.start_tick
     AND (w.effective_to_tick IS NULL OR w.effective_to_tick>=c.end_tick)
    GROUP BY c.shift_instance_id
  ),
  evaluated AS (
    SELECT c.*,
           w.policy_ref,w.policy_version,
           w.maximum_consecutive_work_ticks,
           w.minimum_rest_between_shifts_ticks,
           w.rolling_window_ticks,
           w.maximum_work_in_rolling_window_ticks,
           pc.policy_count,
           prior.last_work_end,
           COALESCE(prior.rolling_work_ticks,0)::bigint AS rolling_work_ticks,
           COALESCE(prior.consecutive_work_ticks,0)::bigint AS consecutive_work_ticks,
           prior.history_count
    FROM candidates c
    JOIN policy_counts pc USING(shift_instance_id)
    LEFT JOIN sw_hr.work_rest_policy_version w ON w.work_rest_policy_id=pc.policy_id
    LEFT JOIN LATERAL (
      WITH history AS (
        SELECT a.actual_start_tick AS work_start,a.actual_end_tick AS work_end
        FROM sw_hr.actual_attendance_reference a
        WHERE a.person_id=c.person_id
          AND a.verification_status='verified'
          AND a.attendance_status IN ('present','late','early_departure')
          AND a.actual_start_tick IS NOT NULL
          AND a.actual_end_tick IS NOT NULL
          AND a.recorded_tick<=p_tick
          AND a.actual_start_tick<c.start_tick
      ),
      ordered AS (
        SELECT h.*,
          lag(h.work_end) OVER(ORDER BY h.work_start,h.work_end) AS previous_end
        FROM history h
      ),
      streaks AS (
        SELECT o.*,
          sum(CASE WHEN o.previous_end IS NULL
                     OR o.work_start-o.previous_end>=w.minimum_rest_between_shifts_ticks
                   THEN 1 ELSE 0 END)
            OVER(ORDER BY o.work_start,o.work_end) AS streak_id
        FROM ordered o
      )
      SELECT max(h.work_end) AS last_work_end,
        sum(greatest(0::bigint,least(h.work_end,c.start_tick)-
          greatest(h.work_start,c.start_tick-w.rolling_window_ticks)))::bigint AS rolling_work_ticks,
        sum(h.work_end-h.work_start) FILTER (
          WHERE h.streak_id=(SELECT max(streak_id) FROM streaks)
        )::bigint AS consecutive_work_ticks,
        count(*)::integer AS history_count
      FROM streaks h
    ) prior ON w.work_rest_policy_id IS NOT NULL
  )
  SELECT e.roster_plan_id,e.shift_instance_id,e.coverage_slot_id,e.slot_ref,
         e.personnel_id,e.employment_id,e.policy_ref,e.policy_version,
         CASE
           WHEN e.policy_count=0 THEN 'policy_not_configured'
           WHEN e.policy_count>1 THEN 'policy_ambiguous'
           WHEN (e.history_count IS NULL OR e.history_count=0)
             AND p_tick=0 AND e.start_tick=0 AND e.end_tick=480
             AND EXISTS (
               SELECT 1 FROM sw_hr.employment opening_employment
               WHERE opening_employment.employment_id=e.employment_id
                 AND opening_employment.employment_status='active'
                 AND opening_employment.effective_from_tick=0
                 AND (opening_employment.effective_to_tick IS NULL
                      OR opening_employment.effective_to_tick>=e.end_tick)
             ) THEN 'work_rest_limits_fit_opening_baseline'
           WHEN e.history_count IS NULL OR e.history_count=0 THEN 'attendance_history_unverified'
           WHEN e.last_work_end>e.start_tick THEN 'prior_work_overlap'
           WHEN e.start_tick-e.last_work_end<e.minimum_rest_between_shifts_ticks THEN 'minimum_rest_not_met'
           WHEN e.rolling_work_ticks+(e.end_tick-e.start_tick)>e.maximum_work_in_rolling_window_ticks THEN 'rolling_work_limit_exceeded'
           WHEN e.consecutive_work_ticks+(e.end_tick-e.start_tick)>e.maximum_consecutive_work_ticks THEN 'consecutive_work_limit_exceeded'
           ELSE 'work_rest_limits_fit_verified_history'
         END,
         e.rolling_work_ticks,
         CASE WHEN e.last_work_end IS NULL THEN NULL ELSE e.start_tick-e.last_work_end END,
         CASE
           WHEN e.policy_count<>1 THEN 'work_rest_blocked'
           WHEN (e.history_count IS NULL OR e.history_count=0) THEN
             CASE WHEN p_tick=0 AND e.start_tick=0 AND e.end_tick=480
                        AND EXISTS (
                          SELECT 1 FROM sw_hr.employment opening_employment
                          WHERE opening_employment.employment_id=e.employment_id
                            AND opening_employment.employment_status='active'
                            AND opening_employment.effective_from_tick=0
                            AND (opening_employment.effective_to_tick IS NULL
                                 OR opening_employment.effective_to_tick>=e.end_tick)
                        )
                  THEN 'work_rest_limits_fit_opening_baseline'
                  ELSE 'work_rest_blocked' END
           WHEN e.last_work_end>e.start_tick THEN 'work_rest_blocked'
           WHEN e.start_tick-e.last_work_end<e.minimum_rest_between_shifts_ticks THEN 'work_rest_blocked'
           WHEN e.rolling_work_ticks+(e.end_tick-e.start_tick)>e.maximum_work_in_rolling_window_ticks THEN 'work_rest_blocked'
           WHEN e.consecutive_work_ticks+(e.end_tick-e.start_tick)>e.maximum_consecutive_work_ticks THEN 'work_rest_blocked'
           ELSE 'work_rest_limits_fit_verified_history_only'
         END
  FROM evaluated e
  ORDER BY e.roster_plan_id,e.shift_instance_id,e.slot_ref,e.personnel_id;
END
$bp08_work_rest$;

CREATE OR REPLACE FUNCTION sw_police.roster_slot_eligibility_at_tick(p_tick bigint)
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
    LEFT JOIN sw_police.roster_slot_leave_coverage_at_tick(p_tick) leave
      ON leave.roster_plan_id=c.roster_plan_id
     AND leave.shift_instance_id=c.shift_instance_id
     AND leave.coverage_slot_id=c.coverage_slot_id
     AND leave.personnel_id=c.personnel_id
    LEFT JOIN sw_police.roster_slot_work_rest_readiness_at_tick(p_tick) work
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
          WHEN e.work_rest_state NOT IN ('work_rest_limits_fit_verified_history','work_rest_limits_fit_opening_baseline')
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

COMMENT ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint) IS
  'Read-only BP08 full-shift work/rest readiness. At tick zero only, an active opening employment episode beginning at tick zero may use an explicit zero-prior-work baseline when no prior attendance can exist; all later shifts require verified attendance history.';

COMMENT ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint) IS
  'Consolidated read-only BP08 NPC roster eligibility. Requires verified rank/qualification or civilian classification, effective membership, BP33 employment availability, full-shift leave coverage, and either verified work/rest history or the strict tick-zero opening zero-prior-work baseline.';

REVOKE ALL ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;
