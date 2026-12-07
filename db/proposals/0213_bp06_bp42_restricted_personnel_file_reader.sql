-- BP06 restricted personnel-file reader. BP42 session decisions are authoritative.
BEGIN;

CREATE FUNCTION sw_police.restricted_personnel_file_at_tick(
  p_session_id uuid,
  p_personnel_id uuid,
  p_tick bigint
)
RETURNS TABLE(
  personnel_id uuid,
  person_id integer,
  service_number text,
  service_standing text,
  service_status text,
  personnel_category text,
  supervisor_person_id integer,
  appointment_id uuid,
  appointment_type text,
  service_state text,
  effective_from_tick bigint,
  effective_to_tick bigint
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_runtime,sw_player
AS $bp06_restricted$
  WITH decision AS (
    SELECT
      count(*) FILTER(WHERE g.effect='allow')>0 AS has_allow,
      count(*) FILTER(WHERE g.effect='deny')>0 AS has_deny
    FROM sw_auth.matching_permission_grants(
      p_session_id,
      'read_restricted_personnel_file',
      'personnel/'||p_personnel_id::text||'/restricted',
      'personnel_management',
      statement_timestamp()
    ) g
  ),
  current_tick AS (
    SELECT world_tick FROM sw_runtime.state WHERE singleton=1
  )
  SELECT p.personnel_id,p.person_id,p.service_number,p.service_standing,
         p.service_status,p.personnel_category,p.supervisor_person_id,
         e.appointment_id,e.appointment_type,e.service_state,
         e.effective_from_tick,e.effective_to_tick
  FROM sw_police.personnel p
  LEFT JOIN LATERAL (
    SELECT engagement.*
    FROM sw_police.personnel_service_engagement engagement
    WHERE engagement.personnel_id=p.personnel_id
      AND engagement.is_primary
      AND engagement.effective_from_tick<=p_tick
    ORDER BY engagement.effective_from_tick DESC,engagement.created_at DESC
    LIMIT 1
  ) e ON true
  CROSS JOIN decision d
  CROSS JOIN current_tick t
  WHERE p_session_id IS NOT NULL
    AND p_personnel_id IS NOT NULL
    AND p_tick>=0 AND p_tick=t.world_tick
    AND d.has_allow AND NOT d.has_deny
    AND p.personnel_id=p_personnel_id
    AND NOT EXISTS(
      SELECT 1 FROM sw_player.identity_binding binding
      WHERE binding.person_id=p.person_id
    )
$bp06_restricted$;

REVOKE ALL ON FUNCTION sw_police.restricted_personnel_file_at_tick(uuid,uuid,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.restricted_personnel_file_at_tick(uuid,uuid,bigint)
  TO sw_game_command;

COMMIT;
