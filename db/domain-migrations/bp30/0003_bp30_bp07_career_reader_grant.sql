-- BP30 grants BP07 career owner only the narrow authority decision reader.
-- No direct governance table or sequence privileges are granted.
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
    RAISE EXCEPTION 'BP07 career owner must exist before BP30 grants its reader';
  END IF;
  IF role_row.rolcanlogin OR role_row.rolsuper OR role_row.rolcreatedb
     OR role_row.rolcreaterole OR role_row.rolreplication OR role_row.rolbypassrls
     OR role_row.rolinherit THEN
    RAISE EXCEPTION 'BP07 career owner must remain NOLOGIN, NOINHERIT and non-privileged';
  END IF;
  IF to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP30 decision reader is missing';
  END IF;
END
$grant_check$;

GRANT USAGE ON SCHEMA sw_governance TO sw_police_career_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_police_career_owner;

DO $acl_check$
BEGIN
  IF has_table_privilege('sw_police_career_owner','sw_governance.authority_grant','SELECT')
     OR has_table_privilege('sw_police_career_owner','sw_governance.governance_decision','SELECT')
     OR has_table_privilege('sw_police_career_owner','sw_governance.authority_grant','INSERT')
     OR has_table_privilege('sw_police_career_owner','sw_governance.governance_decision','INSERT') THEN
    RAISE EXCEPTION 'BP07 career owner must not receive direct BP30 table access';
  END IF;
END
$acl_check$;
COMMIT;
