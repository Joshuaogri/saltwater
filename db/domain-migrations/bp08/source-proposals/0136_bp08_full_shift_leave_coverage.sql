-- BP08 full-shift leave and employment-episode coverage, sourced from BP33.
-- Leave overlap is interval-based; endpoint snapshots are deliberately not used.
BEGIN;

CREATE FUNCTION sw_police.roster_slot_leave_coverage_at_tick(p_tick bigint)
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
           c.personnel_id,c.employment_id,s.start_tick,s.end_tick,
           p.person_id
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
    JOIN sw_police.personnel p USING(personnel_id)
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
        WHERE x.leave_ref=d.leave_ref
      ) cancellation ON true
      WHERE d.employment_id=c.employment_id
        AND d.decision_status='approved'
        AND d.effective_from_tick<c.end_tick
        AND LEAST(d.effective_to_tick,COALESCE(cancellation.cancelled_from_tick,d.effective_to_tick))>c.start_tick
    ) l ON true
  )
  SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
         c.personnel_id,c.employment_id,c.start_tick,c.end_tick,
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
  ORDER BY c.roster_plan_id,c.shift_instance_id,c.slot_ref,c.personnel_id;
END
$bp08_leave_coverage$;

COMMENT ON FUNCTION sw_police.roster_slot_leave_coverage_at_tick(bigint) IS
  'Read-only BP08 full-shift leave coverage. Uses BP33 approved leave intervals and cancellation effective ticks, tests interval overlap across the entire shift, and verifies the employment episode covers the full shift. Does not infer leave from endpoint snapshots or create assignments.';

REVOKE ALL ON FUNCTION sw_police.roster_slot_leave_coverage_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_leave_coverage_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;

COMMIT;
