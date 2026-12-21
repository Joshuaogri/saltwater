-- BP42-owned dependency proposal for the BP05 Chief-term lifecycle.
-- This is intentionally a source proposal, not an executable migration.
-- BP42 owns sw_auth schema and permission-reader ACLs.
BEGIN;

DO $bp42_grant$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_police_owner') THEN
    RAISE EXCEPTION 'BP05 owner role sw_police_owner is not provisioned';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_auth'
      AND p.proname='matching_permission_grants'
      AND pg_get_function_identity_arguments(p.oid)=
        'p_session_id uuid, p_action text, p_resource text, p_purpose text, p_at timestamp with time zone'
  ) THEN
    RAISE EXCEPTION 'Expected BP42 decision-scoped permission reader signature is absent';
  END IF;
END
$bp42_grant$;

-- The BP05 SECURITY DEFINER response function must call the reader as
-- sw_police_owner. It receives no direct access to the grant catalogue.
GRANT USAGE ON SCHEMA sw_auth TO sw_police_owner;
GRANT EXECUTE ON FUNCTION
  sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)
  TO sw_police_owner;

DO $bp42_verify$
BEGIN
  IF NOT has_schema_privilege('sw_police_owner','sw_auth','USAGE')
     OR NOT has_function_privilege(
       'sw_police_owner',
       'sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)',
       'EXECUTE'
     )
     OR has_table_privilege('sw_police_owner','sw_auth.permission_grant','SELECT') THEN
    RAISE EXCEPTION 'BP05 reader integration must be function-only and least-privileged';
  END IF;
END
$bp42_verify$;

COMMIT;
