-- BP08 roster candidates reconciled with BP33 effective employment availability (migration 0082).
-- Read-only projection; does not create employment, leave or assignments.
BEGIN;

DROP FUNCTION IF EXISTS sw_police.roster_slot_npc_candidates_at_tick(bigint);

-- The BP33 availability projection adds OUT columns; PostgreSQL requires a
-- drop/recreate rather than CREATE OR REPLACE when a table return type changes.
CREATE FUNCTION sw_police.roster_slot_npc_candidates_at_tick(p_tick bigint)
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
  candidate_state text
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
         END
  FROM sw_police.duty_roster_plan plan
  JOIN sw_police.duty_shift_instance shift
    ON shift.roster_plan_id=plan.roster_plan_id
   AND shift.shift_state='planned'
   AND shift.start_tick<=p_tick AND p_tick<shift.end_tick
  JOIN sw_police.duty_roster_coverage_slot slot
    ON slot.shift_instance_id=shift.shift_instance_id
  JOIN sw_police.authorised_post post
    ON post.position_id=slot.position_id
   AND sw_police.authorised_post_component_owner_at(post.post_id,p_tick)=shift.unit_id
  JOIN LATERAL sw_police.unit_vacancy_qualification_candidates_at_tick(p_tick) candidate
    ON candidate.post_id=post.post_id
  LEFT JOIN LATERAL (
    SELECT m.membership_id
    FROM sw_police.unit_membership m
    WHERE m.personnel_id=candidate.personnel_id
      AND m.unit_id=shift.unit_id
      AND m.effective_from_tick<=p_tick
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_tick)
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_tick)
    ORDER BY m.effective_from_tick DESC,m.membership_id
    LIMIT 1
  ) membership ON true
  LEFT JOIN sw_police.personnel personnel
    ON personnel.personnel_id=candidate.personnel_id
  LEFT JOIN LATERAL (
    SELECT a.employment_id,a.availability_status
    FROM sw_hr.employment_availability_at_tick(p_tick) a
    WHERE a.person_id=personnel.person_id
    ORDER BY a.employment_id
    LIMIT 1
  ) availability ON true
  WHERE plan.lifecycle_state IN ('authorised','published')
    AND plan.effective_from_tick<=p_tick
    AND (plan.effective_to_tick IS NULL OR plan.effective_to_tick>p_tick)
  ORDER BY plan.roster_plan_id,shift.shift_instance_id,slot.slot_ref,
           candidate.rank_order,candidate.personnel_id;
END
$bp08$;

COMMENT ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint) IS
  'Read-only BP08 roster slot candidate projection. Reuses BP08 rank/qualification and membership evidence and BP33 effective employment availability. Availability is evaluated at p_tick only; this is not full-shift leave coverage, working-time compliance, attendance, assignment or deployment authority.';

REVOKE ALL ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;

COMMIT;
