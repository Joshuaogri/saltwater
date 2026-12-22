-- BP42-owned least-privilege active-session character reader for BP05.
BEGIN;

CREATE FUNCTION sw_auth.active_session_person(p_session_id uuid)
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_auth
AS $function$
  SELECT s.active_person_id
  FROM sw_auth.session s
  JOIN sw_auth.principal p ON p.principal_id=s.principal_id AND p.status='active'
  WHERE s.session_id=p_session_id
    AND s.status='active'
    AND s.revoked_at IS NULL
    AND s.issued_at<=clock_timestamp()
    AND s.expires_at>clock_timestamp()
    AND s.active_person_id IS NOT NULL
$function$;

REVOKE ALL ON FUNCTION sw_auth.active_session_person(uuid) FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_auth TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_auth.active_session_person(uuid) TO sw_police_owner;
GRANT EXECUTE ON FUNCTION
  sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)
  TO sw_police_owner;

DO $verify$
BEGIN
  IF NOT has_schema_privilege('sw_police_owner','sw_auth','USAGE')
     OR NOT has_function_privilege('sw_police_owner','sw_auth.active_session_person(uuid)','EXECUTE')
     OR NOT has_function_privilege('sw_police_owner','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE')
     OR has_table_privilege('sw_police_owner','sw_auth.session','SELECT')
     OR has_table_privilege('sw_police_owner','sw_auth.principal','SELECT')
     OR has_table_privilege('sw_police_owner','sw_auth.permission_grant','SELECT') THEN
    RAISE EXCEPTION 'BP05 must use BP42 scoped session readers, not direct auth table access';
  END IF;
END
$verify$;

COMMIT;