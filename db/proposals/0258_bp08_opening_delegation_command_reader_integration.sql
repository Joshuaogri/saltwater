-- BP08 expose narrowly scoped opening delegations through the existing
-- unit-command projection. Existing roster and geography writers therefore
-- consume the same actor/authority matching path; no rank or acting post is created.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.unit_command_roles_at_tick(p_tick bigint)
RETURNS TABLE (
  unit_id text,
  command_role_code text,
  command_role_title text,
  command_post_id text,
  post_status text,
  substantive_holder_personnel_id uuid,
  substantive_position_appointment_id uuid,
  direct_supervisor_post_id text,
  direct_supervisor_post_holder_personnel_id uuid,
  acting_command_holder_personnel_id uuid,
  acting_command_appointment_id text,
  acting_command_scope_ref text,
  acting_command_authority_ref text
)
LANGUAGE plpgsql STABLE
AS $bp08$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 command-role projection requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH role_posts AS (
    SELECT u.unit_id,d.position_code,d.position_title,p.post_id,p.post_status
    FROM sw_police.unit_profile u
    JOIN sw_police.authorised_post p
      ON sw_police.authorised_post_component_owner_at(p.post_id,p_tick)=u.unit_id
    JOIN sw_police.position_definition d ON d.position_id=p.position_id
    WHERE d.position_code IN ('BRANCH_HEAD','UNIT_SUPERVISOR')
  )
  SELECT rp.unit_id,rp.position_code,rp.position_title,rp.post_id,rp.post_status,
         holder.personnel_id,holder.position_appointment_id,
         reporting.supervisor_post_id,reporting.supervisor_personnel_id,
         acting.acting_personnel_id,acting.acting_command_appointment_id,
         acting.scope_ref,acting.authority_ref
  FROM role_posts rp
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
     AND service.service_state='active'
     AND service.effective_from_tick<=p_tick
     AND (service.effective_to_tick IS NULL OR service.effective_to_tick>=p_tick)
    WHERE cpa.post_id=rp.post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick<=p_tick
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_tick)
    ORDER BY cpa.effective_from_tick DESC,cpa.position_appointment_id DESC
    LIMIT 1
  ) holder ON true
  LEFT JOIN LATERAL (
    SELECT rel.supervisor_post_id,supervisor.personnel_id AS supervisor_personnel_id
    FROM sw_police.position_reporting_relationship rel
    LEFT JOIN LATERAL (
      SELECT cpa.personnel_id
      FROM sw_police.career_post_appointment cpa
      JOIN sw_police.career_episode ce
        ON ce.career_id=cpa.career_id
       AND ce.personnel_id=cpa.personnel_id
       AND ce.player_id IS NULL
       AND ce.career_status='active'
      JOIN sw_police.personnel_service_engagement service
        ON service.personnel_id=cpa.personnel_id
       AND service.is_primary
       AND service.service_state='active'
       AND service.effective_from_tick<=p_tick
       AND (service.effective_to_tick IS NULL OR service.effective_to_tick>=p_tick)
      WHERE cpa.post_id=rel.supervisor_post_id
        AND cpa.appointment_type='substantive'
        AND cpa.effective_from_tick<=p_tick
        AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_tick)
      ORDER BY cpa.effective_from_tick DESC,cpa.position_appointment_id DESC
      LIMIT 1
    ) supervisor ON true
    WHERE rel.subordinate_post_id=rp.post_id
      AND rel.relationship_type='direct_line_management'
      AND rel.effective_from_tick<=p_tick
      AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=p_tick)
    ORDER BY rel.effective_from_tick DESC,rel.relationship_id
    LIMIT 1
  ) reporting ON true
  LEFT JOIN LATERAL (
    SELECT a.acting_personnel_id,a.acting_command_appointment_id,
           a.scope_ref,a.authority_ref
    FROM sw_police.acting_command_authority_at_tick(p_tick) a
    JOIN sw_police.career_episode ce
      ON ce.personnel_id=a.acting_personnel_id
     AND ce.player_id IS NULL
     AND ce.career_status='active'
    JOIN sw_police.personnel_service_engagement service
      ON service.personnel_id=a.acting_personnel_id
     AND service.is_primary
     AND service.service_state='active'
     AND service.effective_from_tick<=p_tick
     AND (service.effective_to_tick IS NULL OR service.effective_to_tick>=p_tick)
    WHERE a.command_post_id=rp.post_id
    ORDER BY a.effective_from_tick DESC,a.acting_command_appointment_id
    LIMIT 1
  ) acting ON true
  ORDER BY rp.unit_id,rp.position_code,rp.post_id;

  -- Opening delegations are projected as separate, explicitly labelled
  -- authority rows. They never populate a substantive/acting post or rank.
  IF p_tick=0 THEN
    RETURN QUERY
    SELECT d.unit_id,
           'OPENING_DELEGATION'::text,
           'Temporary opening administration'::text,
           'BP08-OPENING:'||d.delegation_id::text,
           'active'::text,
           NULL::uuid,
           NULL::uuid,
           NULL::text,
           NULL::uuid,
           d.delegate_personnel_id,
           'BP08-OPENING:'||d.delegation_id::text,
           d.scope_ref,
           'BP08-OPENING:'||d.unit_id||':'||d.authority_code
    FROM sw_police.bp08_opening_command_delegation d
    JOIN sw_police.personnel p ON p.personnel_id=d.delegate_personnel_id
      AND p.service_status='active'
    JOIN sw_police.career_episode ce ON ce.personnel_id=d.delegate_personnel_id
      AND ce.player_id IS NULL AND ce.career_status='active'
    JOIN sw_police.personnel_service_at_tick(d.delegate_personnel_id,p_tick) service
      ON service.personnel_category='sworn_officer'
     AND service.service_state='active'
    WHERE sw_police.bp08_opening_command_authority_at_tick(
      d.unit_id,d.delegate_personnel_id,d.authority_code,p_tick
    )
      AND NOT EXISTS(SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=p.person_id);
  END IF;
END
$bp08$;

COMMENT ON FUNCTION sw_police.unit_command_roles_at_tick(bigint) IS
 'BP08 command projection includes ordinary substantive/acting command and separately labelled tick-zero opening delegations. Opening delegations are unit- and authority-code-scoped, NPC-only, non-rank-bearing, and disappear after tick zero or recorded expiry/revocation.';

COMMIT;
