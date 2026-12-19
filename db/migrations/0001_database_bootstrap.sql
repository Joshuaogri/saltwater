-- Saltwater fresh database bootstrap. No gameplay or world data is inserted.
-- The fresh_migrate runner owns the transaction, ledger insert and catalogue fingerprint.
BEGIN;

DO $baseline_guard$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_namespace
    WHERE left(nspname,3)='sw_'
  ) THEN
    RAISE EXCEPTION 'fresh 0001 bootstrap refuses pre-existing sw_* schemas';
  END IF;

  IF (SELECT count(*) FROM pg_roles
      WHERE rolname IN ('sw_game_command','sw_game_readonly')) NOT IN (0,2) THEN
    RAISE EXCEPTION 'Neon game-role adoption requires both expected roles';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_roles
    WHERE left(rolname,3)='sw_'
      AND rolname NOT IN ('sw_game_command','sw_game_readonly')
  ) THEN
    RAISE EXCEPTION 'fresh 0001 bootstrap refuses unexpected pre-existing sw_* roles';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_roles
    WHERE rolname IN ('sw_game_command','sw_game_readonly')
      AND (rolcanlogin OR rolsuper OR rolcreatedb OR rolcreaterole
           OR rolinherit OR rolreplication OR rolbypassrls)
  ) THEN
    RAISE EXCEPTION 'Neon-provisioned game roles have unexpected security attributes';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_auth_members am
    JOIN pg_roles granted ON granted.oid=am.roleid
    JOIN pg_roles member ON member.oid=am.member
    JOIN pg_roles grantor ON grantor.oid=am.grantor
    WHERE (granted.rolname IN ('sw_game_command','sw_game_readonly')
        OR member.rolname IN ('sw_game_command','sw_game_readonly'))
      AND NOT (
        granted.rolname IN ('sw_game_command','sw_game_readonly')
        AND member.rolname='neondb_owner'
        AND grantor.rolname='cloud_admin'
        AND am.admin_option
        AND NOT am.inherit_option
        AND NOT am.set_option
      )
  ) OR (
    SELECT count(*) FROM pg_auth_members am
    JOIN pg_roles granted ON granted.oid=am.roleid
    JOIN pg_roles member ON member.oid=am.member
    JOIN pg_roles grantor ON grantor.oid=am.grantor
    WHERE granted.rolname IN ('sw_game_command','sw_game_readonly')
       OR member.rolname IN ('sw_game_command','sw_game_readonly')
  ) NOT IN (0,2) THEN
    RAISE EXCEPTION 'Neon-provisioned game-role memberships differ from the attested baseline';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_class c
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public'
      AND c.relkind IN ('r','p','v','m','S','f')
  ) THEN
    RAISE EXCEPTION 'fresh 0001 bootstrap requires an empty public schema';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_extension WHERE extname <> 'plpgsql'
  ) THEN
    RAISE EXCEPTION 'fresh 0001 bootstrap refuses unapproved extensions';
  END IF;
END
$baseline_guard$;

DO $roles$
BEGIN
  EXECUTE 'CREATE ROLE sw_core_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS';
  EXECUTE 'CREATE ROLE sw_migration_executor NOLOGIN NOSUPERUSER NOCREATEDB CREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS';
  EXECUTE 'CREATE ROLE sw_schema_verifier NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS';
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN
    EXECUTE 'CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN
    EXECUTE 'CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS';
  END IF;
END
$roles$;

GRANT sw_core_owner TO sw_migration_executor WITH INHERIT FALSE, SET TRUE;

DO $executor_membership$
BEGIN
  EXECUTE format(
    'GRANT sw_migration_executor TO %I WITH INHERIT FALSE, SET TRUE',
    current_user
  );
END
$executor_membership$;

CREATE SCHEMA sw_core AUTHORIZATION sw_core_owner;

SET LOCAL ROLE sw_core_owner;

REVOKE ALL ON SCHEMA sw_core FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_core TO sw_schema_verifier;

CREATE TABLE sw_core.schema_migration (
  version integer PRIMARY KEY CHECK (version > 0),
  migration_name text NOT NULL UNIQUE,
  checksum_sha256 text NOT NULL CHECK (checksum_sha256 ~ '^[0-9a-f]{64}$'),
  manifest_sha256 text NOT NULL CHECK (manifest_sha256 ~ '^[0-9a-f]{64}$'),
  git_commit_sha text NOT NULL CHECK (git_commit_sha ~ '^[0-9a-f]{40}$'),
  artifact_bytes bigint NOT NULL CHECK (artifact_bytes >= 0),
  applied_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  schema_fingerprint_sha256 text NOT NULL CHECK (schema_fingerprint_sha256 ~ '^[0-9a-f]{64}$')
);

CREATE TABLE sw_core.database_operation (
  operation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  operation_kind text NOT NULL CHECK (
    operation_kind IN ('migration','data_import','backup','restore','verification')
  ),
  target_project_id text NOT NULL,
  target_branch_id text NOT NULL,
  database_name text NOT NULL,
  artifact_sha256 text CHECK (
    artifact_sha256 IS NULL OR artifact_sha256 ~ '^[0-9a-f]{64}$'
  ),
  artifact_bytes bigint CHECK (artifact_bytes IS NULL OR artifact_bytes >= 0),
  database_bytes_before bigint NOT NULL CHECK (database_bytes_before >= 0),
  database_bytes_after bigint NOT NULL CHECK (database_bytes_after >= 0),
  approval_reference text,
  outcome text NOT NULL CHECK (outcome IN ('started','succeeded','failed','rejected')),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);


CREATE FUNCTION sw_core.reject_append_only_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $append_only$
BEGIN
  RAISE EXCEPTION '% is append-only; % is prohibited',
    TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, TG_OP
    USING ERRCODE='55000';
END
$append_only$;

CREATE TRIGGER schema_migration_no_update_delete
BEFORE UPDATE OR DELETE ON sw_core.schema_migration
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_append_only_mutation();

CREATE TRIGGER schema_migration_no_truncate
BEFORE TRUNCATE ON sw_core.schema_migration
FOR EACH STATEMENT EXECUTE FUNCTION sw_core.reject_append_only_mutation();

CREATE TRIGGER database_operation_no_update_delete
BEFORE UPDATE OR DELETE ON sw_core.database_operation
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_append_only_mutation();

CREATE TRIGGER database_operation_no_truncate
BEFORE TRUNCATE ON sw_core.database_operation
FOR EACH STATEMENT EXECUTE FUNCTION sw_core.reject_append_only_mutation();

REVOKE ALL ON ALL TABLES IN SCHEMA sw_core FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_core FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_core FROM PUBLIC;

GRANT SELECT ON sw_core.schema_migration, sw_core.database_operation TO sw_schema_verifier;

ALTER DEFAULT PRIVILEGES FOR ROLE sw_core_owner IN SCHEMA sw_core
  REVOKE ALL ON TABLES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_core_owner IN SCHEMA sw_core
  REVOKE ALL ON SEQUENCES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_core_owner IN SCHEMA sw_core
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

RESET ROLE;

COMMIT;
