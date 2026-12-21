-- BP42 migration 0002: decision-scoped permission grant reader.
-- The application supplies a verified session ID; PostgreSQL derives identity and roles.
BEGIN;

CREATE OR REPLACE FUNCTION sw_auth.matching_permission_grants(
  p_session_id uuid,
  p_action text,
  p_resource text,
  p_purpose text,
  p_at timestamptz
)
RETURNS TABLE(
  grant_id bigint,
  action text,
  resource_pattern text,
  purpose text,
  effect text,
  principal_id uuid,
  principal_kind text,
  role_code text,
  expires_at timestamptz,
  policy_version text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_auth
AS $bp42$
  SELECT g.grant_id,g.action,g.resource_pattern,g.purpose,g.effect,
         g.principal_id,g.principal_kind,g.role_code,g.expires_at,g.policy_version
  FROM sw_auth.session s
  JOIN sw_auth.principal principal
    ON principal.principal_id=s.principal_id AND principal.status='active'
  JOIN sw_auth.policy_version policy
    ON policy.policy_version=s.policy_version AND policy.active
  JOIN sw_auth.permission_grant g
    ON g.policy_version=policy.policy_version
  WHERE p_session_id IS NOT NULL
    AND p_action IS NOT NULL AND length(btrim(p_action)) BETWEEN 1 AND 120
    AND p_resource IS NOT NULL AND length(btrim(p_resource)) BETWEEN 1 AND 240
    AND p_purpose IS NOT NULL AND length(btrim(p_purpose)) BETWEEN 1 AND 120
    AND p_at IS NOT NULL
    AND s.session_id=p_session_id
    AND s.status='active'
    AND s.issued_at<=p_at AND s.expires_at>p_at
    AND g.action=p_action
    AND g.purpose=p_purpose
    AND (g.expires_at IS NULL OR g.expires_at>p_at)
    AND g.valid_from<=p_at
    AND (g.revoked_at IS NULL OR g.revoked_at>p_at)
    AND (
      g.resource_pattern=p_resource
      OR (
        right(g.resource_pattern,1)='*'
        AND left(p_resource,char_length(g.resource_pattern)-1)
            =left(g.resource_pattern,char_length(g.resource_pattern)-1)
      )
    )
    AND (g.principal_id IS NULL OR g.principal_id=s.principal_id)
    AND (g.principal_kind IS NULL OR g.principal_kind=principal.principal_kind)
    AND (
      g.role_code IS NULL
      OR EXISTS (
        SELECT 1 FROM sw_auth.principal_role role_assignment
        WHERE role_assignment.principal_id=s.principal_id
          AND role_assignment.role_code=g.role_code
          AND role_assignment.assigned_at<=p_at
          AND (role_assignment.revoked_at IS NULL OR role_assignment.revoked_at>p_at)
      )
    )
  ORDER BY g.grant_id
$bp42$;

REVOKE ALL ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)
  TO sw_game_command;

COMMIT;
