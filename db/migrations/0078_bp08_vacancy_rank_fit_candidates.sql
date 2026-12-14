-- BP08 rank-fit NPC vacancy candidate projection (migration 0078).
-- Rank/post fit is a screening result only, not full eligibility or selection.
BEGIN;

CREATE FUNCTION sw_police.unit_vacancy_rank_fit_candidates_at_tick(p_tick bigint)
RETURNS TABLE (
  unit_id text,
  post_id text,
  position_code text,
  personnel_id uuid,
  career_id uuid,
  substantive_rank_code text,
  rank_order smallint,
  rank_fit_state text
)
LANGUAGE plpgsql STABLE
AS $bp08$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 vacancy candidate projection requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT owner.unit_id,p.post_id,d.position_code,personnel.personnel_id,
         career.career_id,rank.rank_code,rank.rank_order,'rank_range_match'::text
  FROM sw_police.authorised_post p
  JOIN LATERAL (
    SELECT sw_police.authorised_post_component_owner_at(p.post_id,p_tick) AS unit_id
  ) owner ON owner.unit_id IS NOT NULL
  JOIN sw_police.unit_profile u ON u.unit_id=owner.unit_id
  JOIN sw_police.position_definition d ON d.position_id=p.position_id
  JOIN sw_police.personnel personnel
    ON personnel.personnel_category='sworn_officer'
   AND personnel.service_status='active'
  JOIN sw_police.career_episode career
    ON career.personnel_id=personnel.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  JOIN sw_police.personnel_service_engagement service
    ON service.personnel_id=personnel.personnel_id
   AND service.is_primary
   AND service.personnel_category='sworn_officer'
   AND service.service_state='active'
   AND service.effective_from_tick<=p_tick
   AND (service.effective_to_tick IS NULL OR service.effective_to_tick>=p_tick)
  JOIN sw_police.career_rank_assignment assignment
    ON assignment.career_id=career.career_id
   AND assignment.personnel_id=personnel.personnel_id
   AND assignment.assignment_type='substantive'
   AND assignment.effective_from_tick<=p_tick
   AND (assignment.effective_to_tick IS NULL OR assignment.effective_to_tick>=p_tick)
  JOIN sw_police.rank_definition rank ON rank.rank_code=assignment.rank_code
  WHERE sw_police.authorised_post_occupancy_at_tick(p.post_id,p_tick,NULL)='vacant'
    AND d.position_type='sworn'
    AND rank.rank_order BETWEEN d.minimum_rank_order AND d.maximum_rank_order
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.career_post_appointment occupied
      WHERE occupied.personnel_id=personnel.personnel_id
        AND occupied.appointment_type='substantive'
        AND occupied.effective_from_tick<=p_tick
        AND (occupied.effective_to_tick IS NULL OR occupied.effective_to_tick>=p_tick)
    )
    AND NOT EXISTS (
      SELECT 1 FROM sw_player.identity_binding binding
      WHERE binding.person_id=personnel.person_id
    )
  ORDER BY owner.unit_id,p.post_id,rank.rank_order,personnel.personnel_id;
END
$bp08$;

COMMENT ON FUNCTION sw_police.unit_vacancy_rank_fit_candidates_at_tick(bigint) IS
  'Read-only BP08 candidate screen for vacant sworn posts. Requires an active NPC career, active primary service and effective substantive rank within the position rank range, and excludes NPCs already holding a substantive post. Rank fit is not full eligibility, selection, appointment or authority.';

COMMIT;
