-- Saltwater production migration 0040: least-privilege game execution roles.
-- Creates database roles only; no login credentials, NPC accounts or player accounts.
-- Existing role definitions are validated and never silently weakened or elevated.
BEGIN;

DO $role_bootstrap$
DECLARE
  role_name text;
  role_row record;
BEGIN
  FOREACH role_name IN ARRAY ARRAY['sw_game_readonly', 'sw_game_command']
  LOOP
    SELECT rolcanlogin, rolsuper, rolcreatedb, rolcreaterole,
           rolreplication, rolbypassrls, rolinherit
      INTO role_row
      FROM pg_catalog.pg_roles
      WHERE rolname = role_name;

    IF FOUND THEN
      IF role_row.rolcanlogin
         OR role_row.rolsuper
         OR role_row.rolcreatedb
         OR role_row.rolcreaterole
         OR role_row.rolreplication
         OR role_row.rolbypassrls
         OR role_row.rolinherit THEN
        RAISE EXCEPTION
          'Existing role % does not match the required NOLOGIN/NOINHERIT least-privilege profile',
          role_name;
      END IF;
    ELSE
      EXECUTE format(
        'CREATE ROLE %I WITH NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS',
        role_name
      );
    END IF;
  END LOOP;
END
$role_bootstrap$;

COMMIT;
