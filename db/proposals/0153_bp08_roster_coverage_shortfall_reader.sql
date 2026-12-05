-- BP08 read-only coverage shortfall projection. It never creates plans or assignments.
-- Disposable PostgreSQL acceptance installs this after the BP08 assignment lifecycle.
BEGIN;

CREATE FUNCTION sw_police.roster_coverage_shortfalls_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  plan_ref text,
  plan_state text,
  unit_id text,
  shift_instance_id uuid,
  shift_ref text,
  shift_start_tick bigint,
  shift_end_tick bigint,
  coverage_slot_id uuid,
  slot_ref text,
  duty_function_code text,
  required_count integer,
  assigned_count integer,
  eligible_npc_assigned_count integer,
  shortfall_count integer,
  coverage_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player
AS $bp08_coverage_shortfalls$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 roster coverage reader requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT plan.roster_plan_id,plan.plan_ref,plan.lifecycle_state,plan.unit_id,
         shift.shift_instance_id,shift.shift_ref,shift.start_tick,shift.end_tick,
         slot.coverage_slot_id,slot.slot_ref,slot.duty_function_code,
         slot.required_count::integer,
         count(DISTINCT assignment.roster_assignment_id)::integer,
         count(DISTINCT assignment.roster_assignment_id) FILTER (
           WHERE eligibility.eligibility_state='eligible_for_controlled_assignment_only'
             AND personnel.service_status='active'
             AND career.personnel_id IS NOT NULL
             AND player_binding.person_id IS NULL
         )::integer,
         GREATEST(slot.required_count::integer -
           count(DISTINCT assignment.roster_assignment_id) FILTER (
             WHERE eligibility.eligibility_state='eligible_for_controlled_assignment_only'
               AND personnel.service_status='active'
               AND career.personnel_id IS NOT NULL
               AND player_binding.person_id IS NULL
           )::integer,0),
         CASE
           WHEN count(DISTINCT assignment.roster_assignment_id) FILTER (
             WHERE eligibility.eligibility_state='eligible_for_controlled_assignment_only'
               AND personnel.service_status='active'
               AND career.personnel_id IS NOT NULL
               AND player_binding.person_id IS NULL
           ) >= slot.required_count THEN 'fully_covered'
           WHEN count(DISTINCT assignment.roster_assignment_id)>0 THEN 'coverage_shortfall_or_assignment_blocked'
           ELSE 'uncovered'
         END
  FROM sw_police.duty_roster_plan plan
  JOIN sw_police.duty_shift_instance shift
    ON shift.roster_plan_id=plan.roster_plan_id
   AND shift.shift_state='planned'
   AND shift.end_tick>p_tick
  JOIN sw_police.duty_roster_coverage_slot slot
    ON slot.shift_instance_id=shift.shift_instance_id
  LEFT JOIN sw_police.duty_roster_assignment assignment
    ON assignment.shift_instance_id=shift.shift_instance_id
   AND assignment.coverage_slot_id=slot.coverage_slot_id
   AND assignment.assignment_state='assigned'
   AND assignment.effective_from_tick<=shift.start_tick
   AND assignment.effective_to_tick>=shift.end_tick
  LEFT JOIN sw_police.personnel personnel
    ON personnel.personnel_id=assignment.personnel_id
  LEFT JOIN sw_police.career_episode career
    ON career.personnel_id=assignment.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  LEFT JOIN sw_player.identity_binding player_binding
    ON player_binding.person_id=personnel.person_id
  LEFT JOIN sw_police.roster_slot_eligibility_at_tick(p_tick) eligibility
    ON eligibility.shift_instance_id=shift.shift_instance_id
   AND eligibility.coverage_slot_id=slot.coverage_slot_id
   AND eligibility.personnel_id=assignment.personnel_id
  WHERE plan.lifecycle_state IN ('authorised','published')
    AND plan.effective_from_tick<=shift.start_tick
    AND (plan.effective_to_tick IS NULL OR plan.effective_to_tick>=shift.end_tick)
  GROUP BY plan.roster_plan_id,plan.plan_ref,plan.lifecycle_state,plan.unit_id,
           shift.shift_instance_id,shift.shift_ref,shift.start_tick,shift.end_tick,
           slot.coverage_slot_id,slot.slot_ref,slot.duty_function_code,slot.required_count
  ORDER BY shift.start_tick,plan.plan_ref,slot.slot_ref;
END
$bp08_coverage_shortfalls$;

REVOKE ALL ON FUNCTION sw_police.roster_coverage_shortfalls_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_coverage_shortfalls_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;

COMMENT ON FUNCTION sw_police.roster_coverage_shortfalls_at_tick(bigint) IS
 'Read-only BP08 view of future/current authorised roster coverage. Counts full-shift assignments separately from currently eligible active NPC career holders, excludes player-bound identities, and reports the remaining shortfall. Does not create plans, shifts, requirements, assignments or personnel.';

COMMIT;
