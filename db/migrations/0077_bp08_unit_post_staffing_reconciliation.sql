-- BP08 effective-tick unit post staffing reconciliation (migration 0077).
-- Read-only projection: reports authorised unit posts, effective occupancy and
-- verified substantive NPC holders without allocating personnel or inventing ranks.
BEGIN;

CREATE FUNCTION sw_police.unit_post_staffing_at_tick(p_tick bigint)
RETURNS TABLE (
  unit_id text,
  post_id text,
  position_code text,
  position_title text,
  occupancy_state text,
  substantive_npc_personnel_id uuid,
  substantive_position_appointment_id uuid,
  staffing_reconciliation_state text
)
LANGUAGE plpgsql STABLE
AS $bp08$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 post staffing projection requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT owner.unit_id,p.post_id,d.position_code,d.position_title,
         sw_police.authorised_post_occupancy_at_tick(p.post_id,p_tick,NULL),
         holder.personnel_id,holder.position_appointment_id,
         CASE
           WHEN sw_police.authorised_post_occupancy_at_tick(p.post_id,p_tick,NULL)='vacant'
             THEN 'vacant'
           WHEN holder.personnel_id IS NOT NULL
             THEN 'occupied_by_active_npc'
           ELSE 'occupied_without_verified_active_npc_holder'
         END
  FROM sw_police.authorised_post p
  JOIN LATERAL (
    SELECT sw_police.authorised_post_component_owner_at(p.post_id,p_tick) AS unit_id
  ) owner ON owner.unit_id IS NOT NULL
  JOIN sw_police.unit_profile u ON u.unit_id=owner.unit_id
  JOIN sw_police.position_definition d ON d.position_id=p.position_id
  LEFT JOIN LATERAL (
    SELECT cpa.personnel_id,cpa.position_appointment_id
    FROM sw_police.career_post_appointment cpa
    JOIN sw_police.career_episode ce
      ON ce.career_id=cpa.career_id
     AND ce.personnel_id=cpa.personnel_id
     AND ce.player_id IS NULL
     AND ce.career_status='active'
    JOIN sw_police.personnel_service_engagement service
      ON service.personnel_id=cpa.personnel_id
     AND service.is_primary
     AND service.service_state IN ('active','probationary')
     AND service.effective_from_tick<=p_tick
     AND (service.effective_to_tick IS NULL OR service.effective_to_tick>=p_tick)
    WHERE cpa.post_id=p.post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick<=p_tick
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_tick)
    ORDER BY cpa.effective_from_tick DESC,cpa.position_appointment_id DESC
    LIMIT 1
  ) holder ON true
  ORDER BY owner.unit_id,p.post_id;
END
$bp08$;

COMMENT ON FUNCTION sw_police.unit_post_staffing_at_tick(bigint) IS
  'Read-only BP08 post-level staffing reconciliation at an effective tick. Distinguishes vacant authorised posts from posts with a verified active NPC substantive holder; does not allocate personnel, infer rank eligibility or create appointments.';

COMMIT;
