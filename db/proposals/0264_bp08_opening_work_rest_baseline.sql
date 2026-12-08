-- Tick-zero first-shift rest baseline: no prior work is recorded because
-- the BP06/BP33 opening employment begins at tick zero. No attendance is invented.
BEGIN;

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
           p.person_id,employment.effective_from_tick AS employment_from_tick,
           employment.recorded_tick AS employment_recorded_tick,
           plan.work_rest_policy_ref,plan.work_rest_policy_version
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
    JOIN sw_police.duty_roster_plan plan USING(roster_plan_id)
    JOIN sw_police.personnel p USING(personnel_id)
    JOIN sw_hr.employment employment ON employment.employment_id=c.employment_id
  ),
  policy_counts AS (
    SELECT c.shift_instance_id,count(w.work_rest_policy_id) AS policy_count,
           (array_agg(w.work_rest_policy_id ORDER BY w.policy_ref,w.policy_version))[1] AS policy_id
    FROM candidates c
    LEFT JOIN sw_hr.work_rest_policy_version w
      ON w.policy_ref=c.work_rest_policy_ref
     AND w.policy_version=c.work_rest_policy_version
     AND w.lifecycle_state='approved'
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
           prior.history_count,
           (p_tick=0 AND c.start_tick=0
             AND c.employment_from_tick=0 AND c.employment_recorded_tick=0
             AND COALESCE(prior.history_count,0)=0
             AND NOT EXISTS (
               SELECT 1 FROM sw_hr.actual_attendance_reference prior_attendance
               WHERE prior_attendance.person_id=c.person_id
                 AND prior_attendance.actual_start_tick IS NOT NULL
                 AND prior_attendance.actual_start_tick<c.start_tick
             )) AS opening_baseline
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
           WHEN e.history_count IS NULL OR e.history_count=0 THEN
             CASE WHEN e.opening_baseline THEN 'opening_baseline_no_prior_work'
                  ELSE 'attendance_history_unverified' END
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
           WHEN e.history_count IS NULL OR e.history_count=0 THEN
             CASE WHEN e.opening_baseline THEN 'opening_baseline_no_prior_work'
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
          WHEN e.work_rest_state NOT IN ('work_rest_limits_fit_verified_history','opening_baseline_no_prior_work')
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
 'Read-only BP08 full-shift work/rest readiness. Requires one approved BP33 policy across the shift and verified prior attendance, except the opening tick-zero first shift where active BP33 employment starts at tick zero and no prior attendance exists. The opening exception records no prior work; it does not fabricate attendance.';

COMMENT ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint) IS
 'Consolidated read-only BP08/BP33 eligibility. Requires rank/qualification, unit membership, employment availability, full-shift leave coverage and work/rest compliance. The only no-history exception is the tick-zero first opening shift for employment commencing at tick zero.';



-- Chief-approved opening policy for the first eight-hour shift. Thresholds are
-- expressed in BP37 minute-ticks: 8h shift, 11h minimum rest, 48h/7-day cap.
CREATE FUNCTION sw_hr.materialise_opening_police_work_rest_policy(
  p_chief_personnel_id uuid,p_reason text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_police,sw_people,sw_runtime,sw_player
AS $bp33_opening_work_rest$
DECLARE
  v_tick bigint;
  v_chief_person_id integer;
  v_term_id uuid;
  v_approval_ref text;
  v_existing sw_hr.work_rest_policy_version%ROWTYPE;
BEGIN
  IF p_chief_personnel_id IS NULL
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'opening BP33 work/rest policy requires the appointed Chief and recorded reason';
  END IF;
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;
  IF v_tick<>0 THEN
    RAISE EXCEPTION 'opening BP33 work/rest policy is limited to running tick zero';
  END IF;
  SELECT t.term_id,p.person_id INTO STRICT v_term_id,v_chief_person_id
  FROM sw_police.chief_term t
  JOIN sw_police.personnel p ON p.personnel_id=t.personnel_id
  JOIN sw_police.career_post_appointment a
    ON a.position_appointment_id=t.position_appointment_id
   AND a.personnel_id=t.personnel_id
   AND a.appointment_type='substantive'
   AND a.effective_from_tick<=0
   AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=0)
  JOIN sw_police.career_episode ce
    ON ce.career_id=a.career_id AND ce.personnel_id=a.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
  WHERE t.personnel_id=p_chief_personnel_id
    AND t.term_number=1 AND t.starts_at_tick=0
    AND t.renewal_of_term_id IS NULL
    AND NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event e
      WHERE e.term_id=t.term_id
        AND e.event_kind IN ('term_ended_retirement','term_ended_terminal'));
  v_approval_ref:='BP05:CHIEF-TERM:'||v_term_id::text||':BP33:OPENING-WORK-REST';

  INSERT INTO sw_hr.work_rest_policy_version(
    policy_ref,policy_version,lifecycle_state,effective_from_tick,effective_to_tick,
    maximum_consecutive_work_ticks,minimum_rest_between_shifts_ticks,
    rolling_window_ticks,maximum_work_in_rolling_window_ticks,
    approval_ref,approved_by_person_id,approved_tick,source_ref
  ) VALUES (
    'SWPS-POLICE-OPENING-8H',1,'approved',0,NULL,
    480,660,10080,2880,
    v_approval_ref,v_chief_person_id,0,'BP33:OPENING:POLICE:WORK-REST:V1'
  ) ON CONFLICT(policy_ref,policy_version) DO NOTHING;

  SELECT * INTO STRICT v_existing FROM sw_hr.work_rest_policy_version
  WHERE policy_ref='SWPS-POLICE-OPENING-8H' AND policy_version=1;
  IF v_existing.lifecycle_state<>'approved'
     OR v_existing.effective_from_tick<>0
     OR v_existing.effective_to_tick IS NOT NULL
     OR v_existing.maximum_consecutive_work_ticks<>480
     OR v_existing.minimum_rest_between_shifts_ticks<>660
     OR v_existing.rolling_window_ticks<>10080
     OR v_existing.maximum_work_in_rolling_window_ticks<>2880
     OR v_existing.approval_ref<>v_approval_ref
     OR v_existing.approved_by_person_id<>v_chief_person_id
     OR v_existing.approved_tick<>0
     OR v_existing.source_ref<>'BP33:OPENING:POLICE:WORK-REST:V1' THEN
    RAISE EXCEPTION 'existing opening BP33 work/rest policy conflicts with the Chief-approved baseline';
  END IF;
  RETURN 'SWPS-POLICE-OPENING-8H';
END
$bp33_opening_work_rest$;

REVOKE ALL ON FUNCTION sw_hr.materialise_opening_police_work_rest_policy(uuid,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.materialise_opening_police_work_rest_policy(uuid,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_hr.materialise_opening_police_work_rest_policy(uuid,text) IS
 'Idempotently records the initial Chief-approved BP33 opening work/rest policy: one 8-hour shift, 11-hour minimum rest and a 48-hour maximum across a seven-day rolling window. Approval is tied to the actual opening Chief term; no attendance or prior work is fabricated.';

COMMIT;
