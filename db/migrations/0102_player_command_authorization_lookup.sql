-- Saltwater migration 0102: trusted player permission lookup.
-- Keeps permission evaluation in PostgreSQL and returns only grants matching
-- the verified active session, current policy, action, resource and purpose.

CREATE OR REPLACE FUNCTION sw_auth.matching_permission_grants(
  p_session_id uuid,
  p_action text,
  p_resource text,
  p_purpose text,
  p_at timestamptz
) RETURNS TABLE(
  grant_id bigint, action text, resource_pattern text, purpose text, effect text,
  principal_id uuid, principal_kind text, role_code text, expires_at timestamptz
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, sw_auth
AS $function$
  SELECT g.grant_id, g.action, g.resource_pattern, g.purpose, g.effect,
         g.principal_id, g.principal_kind, g.role_code, g.expires_at
  FROM sw_auth.permission_grant g
  JOIN sw_auth.session s
    ON s.session_id = p_session_id
   AND s.status = 'active'
   AND s.issued_at <= p_at
   AND s.expires_at > p_at
  JOIN sw_auth.principal p
    ON p.principal_id = s.principal_id
   AND p.status = 'active'
  JOIN sw_auth.policy_version pv
    ON pv.policy_version = s.policy_version
   AND pv.active = true
  WHERE g.valid_from <= p_at
    AND (g.expires_at IS NULL OR g.expires_at > p_at)
    AND g.revoked_at IS NULL
    AND g.policy_version = s.policy_version
    AND g.action = p_action
    AND (g.resource_pattern = '*' OR p_resource LIKE replace(g.resource_pattern, '*', '%'))
    AND g.purpose = p_purpose
    AND (g.principal_id IS NULL OR g.principal_id = p.principal_id)
    AND (g.principal_kind IS NULL OR g.principal_kind = p.principal_kind)
    AND (g.role_code IS NULL OR EXISTS (
      SELECT 1 FROM sw_auth.principal_role r
      WHERE r.principal_id = p.principal_id
        AND r.role_code = g.role_code
        AND r.revoked_at IS NULL
    ))
$function$;

REVOKE ALL ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz) TO saltwater_runtime_app;
