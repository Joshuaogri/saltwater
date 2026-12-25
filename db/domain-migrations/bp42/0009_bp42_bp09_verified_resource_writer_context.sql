-- BP42 owner contract: resolve an active officer session to its trusted actor context for BP09.
BEGIN;
DO $preflight$
BEGIN
  IF to_regclass('sw_auth.session') IS NULL OR to_regclass('sw_auth.principal') IS NULL
     OR to_regprocedure('sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)') IS NULL
     OR to_regrole('sw_police_owner') IS NULL THEN
    RAISE EXCEPTION 'BP42 BP09 session-context prerequisites are missing';
  END IF;
END
$preflight$;
CREATE FUNCTION sw_auth.resource_writer_session_context(
  p_session_id uuid,
  p_expected_principal_id uuid,
  p_at timestamptz
)
RETURNS TABLE(principal_id uuid,principal_kind text,person_id integer,active_person_id integer)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_auth
AS $bp42$
  SELECT p.principal_id,p.principal_kind,p.person_id,s.active_person_id
  FROM sw_auth.session s
  JOIN sw_auth.principal p ON p.principal_id=s.principal_id
  WHERE p_session_id IS NOT NULL
    AND p_expected_principal_id IS NOT NULL
    AND p_at IS NOT NULL
    AND s.session_id=p_session_id
    AND s.principal_id=p_expected_principal_id
    AND s.status='active'
    AND s.issued_at<=p_at AND s.expires_at>p_at
    AND p.status='active'
    AND p.principal_kind='officer'
    AND s.active_person_id IS NOT NULL
    AND p.person_id=s.active_person_id
$bp42$;
ALTER FUNCTION sw_auth.resource_writer_session_context(uuid,uuid,timestamptz) OWNER TO sw_auth_owner;
REVOKE ALL ON FUNCTION sw_auth.resource_writer_session_context(uuid,uuid,timestamptz)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT USAGE ON SCHEMA sw_auth TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_auth.resource_writer_session_context(uuid,uuid,timestamptz)
  TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)
  TO sw_police_owner;
COMMIT;
