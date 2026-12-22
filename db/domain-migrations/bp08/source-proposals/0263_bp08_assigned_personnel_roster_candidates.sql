-- BP08 roster candidates must be the already-appointed members of a unit.
-- Vacancy candidates are for recruitment/posting and cannot staff an operational shift.
BEGIN;

CREATE FUNCTION sw_police.unit_assigned_post_qualification_candidates_at_tick(p_tick bigint)
RETURNS TABLE (
  unit_id text,
  post_id text,
  position_code text,
  personnel_id uuid,
  career_id uuid,
  substantive_rank_code text,
  rank_order smallint,
  rank_fit_state text,
  qualification_requirement_count integer,
  verified_qualification_count integer,
  qualification_shortfall integer,
  qualification_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player
AS $bp08_assigned_roster_candidates$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 assigned-post roster candidate reader requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH appointed AS (
    SELECT owner.unit_id,post.post_id,position.position_code,position.position_id,
           position.position_type,position.minimum_rank_order,position.maximum_rank_order,
           appointment.personnel_id,appointment.career_id,service.personnel_category,
           p.person_id
    FROM sw_police.authorised_post post
    JOIN sw_police.position_definition position ON position.position_id=post.position_id
    JOIN LATERAL (
      SELECT sw_police.authorised_post_component_owner_at(post.post_id,p_tick) AS unit_id
    ) owner ON owner.unit_id IS NOT NULL
    JOIN sw_police.career_post_appointment appointment
      ON appointment.post_id=post.post_id
     AND appointment.appointment_type='substantive'
     AND appointment.effective_from_tick<=p_tick
     AND (appointment.effective_to_tick IS NULL OR appointment.effective_to_tick>=p_tick)
    JOIN sw_police.personnel p ON p.personnel_id=appointment.personnel_id
      AND p.service_status='active'
    JOIN sw_police.career_episode career
      ON career.career_id=appointment.career_id
     AND career.personnel_id=appointment.personnel_id
     AND career.player_id IS NULL
     AND career.career_status='active'
     AND career.started_tick<=p_tick
    JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,p_tick) service
      ON service.service_state='active'
    JOIN sw_police.unit_membership membership
      ON membership.personnel_id=appointment.personnel_id
     AND membership.unit_id=owner.unit_id
     AND membership.effective_from_tick<=p_tick
     AND (membership.planned_end_tick IS NULL OR membership.planned_end_tick>=p_tick)
     AND (membership.actual_end_tick IS NULL OR membership.actual_end_tick>p_tick)
    WHERE post.post_status='filled'
      AND service.personnel_category IN ('sworn_officer','civilian_employee')
      AND NOT EXISTS(
        SELECT 1 FROM sw_player.identity_binding binding
        WHERE binding.person_id=p.person_id
      )
  ),
  rank_evidence AS (
    SELECT a.*,
      rank_evidence.rank_count,rank_evidence.rank_code,rank_evidence.rank_order
    FROM appointed a
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS rank_count,
             (array_agg(assignment.rank_code ORDER BY assignment.effective_from_tick DESC))[1] AS rank_code,
             (array_agg(rank.rank_order ORDER BY assignment.effective_from_tick DESC))[1]::smallint AS rank_order
      FROM sw_police.career_rank_assignment assignment
      JOIN sw_police.rank_definition rank ON rank.rank_code=assignment.rank_code
      WHERE assignment.personnel_id=a.personnel_id
        AND assignment.career_id=a.career_id
        AND assignment.assignment_type='substantive'
        AND assignment.effective_from_tick<=p_tick
        AND (assignment.effective_to_tick IS NULL OR assignment.effective_to_tick>p_tick)
    ) rank_evidence ON true
  ),
  qualification_evidence AS (
    SELECT r.*,
      CASE WHEN r.personnel_category='sworn_officer' THEN
        (SELECT policy.policy_status
         FROM sw_police.position_qualification_policy policy
         WHERE policy.position_id=r.position_id
           AND policy.effective_from_tick<=p_tick
           AND (policy.effective_to_tick IS NULL OR policy.effective_to_tick>=p_tick)
         ORDER BY policy.effective_from_tick DESC
         LIMIT 1)
      ELSE NULL END AS sworn_policy_status,
      sworn.requirement_count AS sworn_requirement_count,
      sworn.verified_count AS sworn_verified_count,
      civilian.classification_required,
      civilian.classification_verified
    FROM rank_evidence r
    LEFT JOIN LATERAL (
      SELECT count(requirement.qualification_ref)::integer AS requirement_count,
             count(requirement.qualification_ref) FILTER (
               WHERE evidence.verification_status='verified'
                 AND (evidence.valid_to_tick IS NULL OR evidence.valid_to_tick>=p_tick)
             )::integer AS verified_count
      FROM sw_police.position_qualification_requirement requirement
      LEFT JOIN LATERAL (
        SELECT outcome.verification_status,outcome.valid_to_tick
        FROM sw_police.personnel_qualification_reference outcome
        WHERE outcome.personnel_id=r.personnel_id
          AND outcome.qualification_ref=requirement.qualification_ref
          AND outcome.effective_from_tick<=p_tick
        ORDER BY outcome.effective_from_tick DESC,outcome.qualification_record_id DESC
        LIMIT 1
      ) evidence ON true
      WHERE requirement.position_id=r.position_id
        AND requirement.effective_from_tick<=p_tick
        AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=p_tick)
    ) sworn ON r.personnel_category='sworn_officer'
    LEFT JOIN LATERAL (
      SELECT count(requirement.classification_code)::integer AS classification_required,
             count(requirement.classification_code) FILTER (
               WHERE assignment.classification_code=requirement.classification_code
             )::integer AS classification_verified
      FROM sw_police.position_civilian_classification_requirement requirement
      LEFT JOIN LATERAL (
        SELECT current.classification_code
        FROM sw_police.personnel_civilian_classification current
        WHERE current.personnel_id=r.personnel_id
          AND current.effective_from_tick<=p_tick
          AND (current.effective_to_tick IS NULL OR current.effective_to_tick>=p_tick)
        ORDER BY current.effective_from_tick DESC,current.classification_assignment_id
        LIMIT 1
      ) assignment ON true
      WHERE requirement.position_id=r.position_id
        AND requirement.effective_from_tick<=p_tick
        AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=p_tick)
    ) civilian ON r.personnel_category='civilian_employee'
  )
  SELECT q.unit_id,q.post_id,q.position_code,q.personnel_id,q.career_id,
         CASE WHEN q.personnel_category='sworn_officer' THEN q.rank_code ELSE NULL END,
         CASE WHEN q.personnel_category='sworn_officer' THEN q.rank_order ELSE NULL END,
         CASE
           WHEN q.personnel_category='civilian_employee' THEN 'rank_not_applicable'
           WHEN q.rank_count=1 AND q.rank_order BETWEEN q.minimum_rank_order AND q.maximum_rank_order
             THEN 'rank_fit'
           ELSE 'rank_gap'
         END,
         CASE WHEN q.personnel_category='sworn_officer'
              THEN COALESCE(q.sworn_requirement_count,0)
              ELSE COALESCE(q.classification_required,0) END,
         CASE WHEN q.personnel_category='sworn_officer'
              THEN COALESCE(q.sworn_verified_count,0)
              ELSE COALESCE(q.classification_verified,0) END,
         CASE WHEN q.personnel_category='sworn_officer'
              THEN COALESCE(q.sworn_requirement_count,0)-COALESCE(q.sworn_verified_count,0)
              ELSE COALESCE(q.classification_required,0)-COALESCE(q.classification_verified,0) END,
         CASE
           WHEN q.personnel_category='sworn_officer'
             AND q.rank_count=1
             AND q.rank_order BETWEEN q.minimum_rank_order AND q.maximum_rank_order
             AND q.sworn_policy_status='not_required'
             AND COALESCE(q.sworn_requirement_count,0)=0 THEN 'verified'
           WHEN q.personnel_category='sworn_officer'
             AND q.rank_count=1
             AND q.rank_order BETWEEN q.minimum_rank_order AND q.maximum_rank_order
             AND q.sworn_policy_status='required'
             AND q.sworn_requirement_count>0
             AND q.sworn_verified_count=q.sworn_requirement_count THEN 'verified'
           WHEN q.personnel_category='civilian_employee'
             AND q.classification_required>0
             AND q.classification_verified=q.classification_required THEN 'verified'
           ELSE 'qualification_gap'
         END
  FROM qualification_evidence q
  WHERE (q.personnel_category='sworn_officer'
          AND q.position_type IN ('sworn','mixed')
          AND q.rank_count=1
          AND q.rank_order BETWEEN q.minimum_rank_order AND q.maximum_rank_order)
     OR (q.personnel_category='civilian_employee'
          AND q.position_type IN ('civilian','mixed')
          AND q.classification_required>0
          AND q.classification_verified=q.classification_required)
  ORDER BY q.unit_id,q.post_id,q.rank_order NULLS LAST,q.personnel_id;
END
$bp08_assigned_roster_candidates$;

-- 0128 created the earlier candidate projection with a shorter RETURNS TABLE.
-- PostgreSQL cannot change a function's table return shape with CREATE OR REPLACE.
-- Drop this read-only projection before recreating it with BP33 availability fields.
DROP FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint);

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
AS $bp08_roster_candidate_reader$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 roster candidate reader requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT plan.roster_plan_id,shift.shift_instance_id,slot.coverage_slot_id,
         slot.slot_ref,shift.unit_id,candidate.personnel_id,candidate.post_id,
         candidate.position_code,candidate.substantive_rank_code,candidate.rank_order,
         candidate.qualification_state,
         'effective_unit_membership'::text,
         availability.employment_id,
         COALESCE(availability.availability_status,'employment_availability_unverified'),
         CASE
           WHEN candidate.qualification_state<>'verified' THEN 'qualification_not_verified'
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
  JOIN LATERAL sw_police.unit_assigned_post_qualification_candidates_at_tick(p_tick) candidate
    ON candidate.post_id=post.post_id
   AND candidate.unit_id=shift.unit_id
  JOIN sw_police.personnel personnel
    ON personnel.personnel_id=candidate.personnel_id
  LEFT JOIN LATERAL (
    SELECT a.employment_id,a.availability_status
    FROM sw_hr.employment_availability_at_tick(p_tick) a
    WHERE a.person_id=personnel.person_id
      AND a.employment_id='SWPS-EMP-OPENING-'||candidate.personnel_id::text
    ORDER BY a.employment_id
    LIMIT 1
  ) availability ON true
  WHERE plan.lifecycle_state IN ('authorised','published')
    AND plan.effective_from_tick<=p_tick
    AND (plan.effective_to_tick IS NULL OR plan.effective_to_tick>p_tick)
  ORDER BY plan.roster_plan_id,shift.shift_instance_id,slot.slot_ref,
           candidate.rank_order NULLS LAST,candidate.personnel_id;
END
$bp08_roster_candidate_reader$;

REVOKE ALL ON FUNCTION sw_police.unit_assigned_post_qualification_candidates_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.unit_assigned_post_qualification_candidates_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;

COMMENT ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint) IS
 'Read-only BP08 roster candidate projection from already-appointed effective unit members, not vacancy candidates. Requires current substantive post, unit membership, rank/qualification or civilian classification, and the canonical BP33 police-employment availability record.';

COMMIT;
