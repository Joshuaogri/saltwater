-- BP08 access-filtered current unit roster reader.
-- The caller supplies a verified session identifier; BP42 derives principal/roles.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.unit_roster_at_tick(
  p_session_id uuid,
  p_unit_id text,
  p_tick bigint
)
RETURNS TABLE(
  membership_id uuid,
  personnel_id uuid,
  unit_id text,
  post_id text,
  membership_type text,
  effective_from_tick bigint,
  planned_end_tick bigint,
  actual_end_tick bigint,
  source_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_runtime
AS $bp08$
  WITH decision AS (
    SELECT
      count(*) FILTER(WHERE g.effect='allow')>0 AS has_allow,
      count(*) FILTER(WHERE g.effect='deny')>0 AS has_deny
    FROM sw_auth.matching_permission_grants(
      p_session_id,
      'read_unit_roster',
      'unit/'||p_unit_id,
      'operational_command',
      statement_timestamp()
    ) g
  ),
  current_tick AS (
    SELECT world_tick FROM sw_runtime.state WHERE singleton=true
  )
  SELECT m.membership_id,m.personnel_id,m.unit_id,m.post_id,
         m.membership_type,m.effective_from_tick,m.planned_end_tick,
         m.actual_end_tick,m.source_ref
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current service
    ON service.personnel_id=m.personnel_id
   AND service.service_state IN ('active','probationary')
  JOIN sw_police.career_episode career
    ON career.personnel_id=m.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  CROSS JOIN decision d
  CROSS JOIN current_tick t
  WHERE p_session_id IS NOT NULL
    AND p_unit_id IS NOT NULL AND length(btrim(p_unit_id)) BETWEEN 1 AND 120
    AND p_tick>=0 AND p_tick=t.world_tick
    AND d.has_allow AND NOT d.has_deny
    AND m.unit_id=p_unit_id
    AND NOT EXISTS (SELECT 1 FROM sw_player.identity_binding player_binding WHERE player_binding.person_id=(SELECT p.person_id FROM sw_police.personnel p WHERE p.personnel_id=m.personnel_id))
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_tick)=p_unit_id
    AND m.effective_from_tick<=p_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_tick)
  ORDER BY m.effective_from_tick,m.membership_id
$bp08$;

REVOKE ALL ON FUNCTION sw_police.unit_roster_at_tick(uuid,text,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.unit_roster_at_tick(uuid,text,bigint)
  TO sw_game_command;

COMMIT;
