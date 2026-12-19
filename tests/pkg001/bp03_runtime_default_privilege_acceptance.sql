-- BP03 runtime role default-privilege regression test.
-- Disposable PostgreSQL only. Proves revoking future table DML defaults does not
-- retroactively change existing relation ACLs; production grants are not touched.
\set ON_ERROR_STOP on
BEGIN;

CREATE ROLE neondb_owner NOLOGIN;
CREATE ROLE saltwater_runtime_app LOGIN;
CREATE SCHEMA sw_auth AUTHORIZATION neondb_owner;
GRANT USAGE ON SCHEMA sw_auth TO saltwater_runtime_app;

SET ROLE neondb_owner;
ALTER DEFAULT PRIVILEGES IN SCHEMA sw_auth
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO saltwater_runtime_app;

CREATE TABLE sw_auth.created_before_correction(id integer PRIMARY KEY);

ALTER DEFAULT PRIVILEGES IN SCHEMA sw_auth
  REVOKE INSERT, UPDATE, DELETE ON TABLES FROM saltwater_runtime_app;

CREATE TABLE sw_auth.created_after_correction(id integer PRIMARY KEY);
RESET ROLE;

DO $acceptance$
BEGIN
  IF NOT has_table_privilege('saltwater_runtime_app',
       'sw_auth.created_before_correction','INSERT,UPDATE,DELETE') THEN
    RAISE EXCEPTION 'fixture error: pre-correction table should retain its existing grants';
  END IF;
  IF NOT has_table_privilege('saltwater_runtime_app',
       'sw_auth.created_after_correction','SELECT') THEN
    RAISE EXCEPTION 'runtime read access was not retained on future table';
  END IF;
  IF has_table_privilege('saltwater_runtime_app',
       'sw_auth.created_after_correction','INSERT')
     OR has_table_privilege('saltwater_runtime_app',
       'sw_auth.created_after_correction','UPDATE')
     OR has_table_privilege('saltwater_runtime_app',
       'sw_auth.created_after_correction','DELETE') THEN
    RAISE EXCEPTION 'future table still grants direct DML to runtime app';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_default_acl d
    CROSS JOIN LATERAL aclexplode(d.defaclacl) a
    WHERE d.defaclnamespace='sw_auth'::regnamespace
      AND d.defaclrole='neondb_owner'::regrole
      AND a.grantee='saltwater_runtime_app'::regrole
      AND a.privilege_type='SELECT'
  ) THEN
    RAISE EXCEPTION 'SELECT default grant is missing';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_default_acl d
    CROSS JOIN LATERAL aclexplode(d.defaclacl) a
    WHERE d.defaclnamespace='sw_auth'::regnamespace
      AND d.defaclrole='neondb_owner'::regrole
      AND a.grantee='saltwater_runtime_app'::regrole
      AND a.privilege_type IN ('INSERT','UPDATE','DELETE')
  ) THEN
    RAISE EXCEPTION 'default DML grant remains';
  END IF;
END
$acceptance$;

ROLLBACK;
