-- BP42 grants BP07 career owner only the verified-session permission reader.
-- No principal, session, permission-grant or audit table privileges are granted.
BEGIN;
DO $grant_check$
DECLARE
  role_row record;
BEGIN
  SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit
    INTO role_row
  FROM pg_roles
  WHERE rolname='sw_police_career_owner';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP07 career owner must exist before BP42 grants its reader';
  END IF;
  IF role_row.rolcanlogin OR role_row.rolsuper OR role_row.rolcreatedb
     OR role_row.rolcreaterole OR role_row.rolreplication OR role_row.rolbypassrls
     OR role_row.rolinherit THEN
    RAISE EXCEPTION 'BP07 career owner must remain NOLOGIN, NOINHERIT and non-privileged';
  END IF;
  IF to_regprocedure('sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)') IS NULL THEN
    RAISE EXCEPTION 'BP42 decision-scoped permission reader is missing';
  END IF;
END
$grant_check$;

GRANT USAGE ON SCHEMA sw_auth TO sw_police_career_owner;
GRANT EXECUTE ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)
  TO sw_police_career_owner;

DO $acl_check$
BEGIN
  IF has_table_privilege('sw_police_career_owner','sw_auth.principal','SELECT')
     OR has_table_privilege('sw_police_career_owner','sw_auth.session','SELECT')
     OR has_table_privilege('sw_police_career_owner','sw_auth.permission_grant','SELECT')
     OR has_table_privilege('sw_police_career_owner','sw_auth.audit','SELECT')
     OR has_table_privilege('sw_police_career_owner','sw_auth.principal','INSERT')
     OR has_table_privilege('sw_police_career_owner','sw_auth.session','INSERT') THEN
    RAISE EXCEPTION 'BP07 career owner must not receive direct BP42 table access';
  END IF;
END
$acl_check$;
COMMIT;
