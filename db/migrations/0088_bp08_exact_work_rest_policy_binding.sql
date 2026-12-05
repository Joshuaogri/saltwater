-- BP08 binds each roster plan to one exact BP33 work/rest policy version.
-- The evaluator consumes that explicit binding; unrelated policies cannot make it ambiguous.
BEGIN;

ALTER TABLE sw_police.duty_roster_plan
  ADD COLUMN work_rest_policy_ref text,
  ADD COLUMN work_rest_policy_version integer;

ALTER TABLE sw_police.duty_roster_plan
  ADD CONSTRAINT duty_roster_plan_work_rest_policy_fk
  FOREIGN KEY(work_rest_policy_ref,work_rest_policy_version)
  REFERENCES sw_hr.work_rest_policy_version(policy_ref,policy_version);

CREATE FUNCTION sw_police.guard_roster_plan_work_rest_policy()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08_plan_policy$
BEGIN
  IF NEW.lifecycle_state IN ('authorised','published')
     AND (NEW.work_rest_policy_ref IS NULL OR NEW.work_rest_policy_version IS NULL) THEN
    RAISE EXCEPTION 'authorised or published roster plans require an exact BP33 work/rest policy version';
  END IF;
  IF (NEW.work_rest_policy_ref IS NULL) <> (NEW.work_rest_policy_version IS NULL) THEN
    RAISE EXCEPTION 'BP08 work/rest policy reference and version must be supplied together';
  END IF;
  RETURN NEW;
END
$bp08_plan_policy$;

CREATE TRIGGER duty_roster_plan_work_rest_policy_guard
BEFORE INSERT OR UPDATE OF lifecycle_state,work_rest_policy_ref,work_rest_policy_version
ON sw_police.duty_roster_plan
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_roster_plan_work_rest_policy();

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
           p.person_id,pl.work_rest_policy_ref,pl.work_rest_policy_version
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
    JOIN sw_police.duty_roster_plan pl USING(roster_plan_id)
    JOIN sw_police.personnel p USING(personnel_id)
  ),
  evaluated AS (
    SELECT c.*,
           w.policy_ref,w.policy_version,
           w.maximum_consecutive_work_ticks,
           w.minimum_rest_between_shifts_ticks,
           w.rolling_window_ticks,
           w.maximum_work_in_rolling_window_ticks,
           (w.work_rest_policy_id IS NOT NULL) AS policy_found,
           (w.lifecycle_state='approved'
             AND w.effective_from_tick<=c.start_tick
             AND (w.effective_to_tick IS NULL OR w.effective_to_tick>=c.end_tick)) AS policy_effective,
           prior.last_work_end,
           COALESCE(prior.rolling_work_ticks,0)::bigint AS rolling_work_ticks,
           COALESCE(prior.consecutive_work_ticks,0)::bigint AS consecutive_work_ticks,
           prior.history_count
    FROM candidates c
    LEFT JOIN sw_hr.work_rest_policy_version w
      ON w.policy_ref=c.work_rest_policy_ref
     AND w.policy_version=c.work_rest_policy_version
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
        SELECT h.*,lag(h.work_end) OVER(ORDER BY h.work_start,h.work_end) AS previous_end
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
         e.personnel_id,e.employment_id,e.work_rest_policy_ref,e.work_rest_policy_version,
         CASE
           WHEN e.work_rest_policy_ref IS NULL THEN 'policy_not_bound_to_roster_plan'
           WHEN NOT e.policy_found THEN 'bound_policy_version_missing'
           WHEN NOT e.policy_effective THEN 'bound_policy_not_approved_or_not_effective_for_full_shift'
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
           WHEN e.work_rest_policy_ref IS NULL OR NOT e.policy_found OR NOT e.policy_effective
             THEN 'work_rest_blocked'
           WHEN e.history_count IS NULL OR e.history_count=0 THEN 'work_rest_blocked'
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

COMMENT ON COLUMN sw_police.duty_roster_plan.work_rest_policy_ref IS
  'Exact BP33 work/rest policy reference selected for this roster plan; never inferred from unrelated active policies.';
COMMENT ON COLUMN sw_police.duty_roster_plan.work_rest_policy_version IS
  'Exact immutable BP33 work/rest policy version selected for this roster plan.';
COMMENT ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint) IS
  'BP08 read-only full-shift work/rest readiness. Uses only the exact BP33 policy version bound to the roster plan, requires it approved and effective for the whole shift, and fails closed for missing binding or verified attendance history.';

COMMIT;
