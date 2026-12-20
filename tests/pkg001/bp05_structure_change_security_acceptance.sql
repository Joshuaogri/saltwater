\set ON_ERROR_STOP on
-- BP05 structure-change writer privilege boundary.
-- Run after proposals 0043 and 0050 and proposal 0057 on disposable PostgreSQL.
DO $bp05$
DECLARE
  v_signature regprocedure :=
    'sw_police.apply_organisation_component_change(text,text,bigint,text,text,text,text,text,text,jsonb,text,text)'::regprocedure;
BEGIN
  IF NOT has_column_privilege('sw_police_owner','sw_runtime.state','singleton','UPDATE')
     OR has_column_privilege('sw_police_owner','sw_runtime.state','state','UPDATE')
     OR has_column_privilege('sw_police_owner','sw_runtime.state','player_present','UPDATE')
     OR has_column_privilege('sw_police_owner','sw_runtime.state','world_tick','UPDATE')
     OR has_column_privilege('sw_police_owner','sw_runtime.state','bootstrap_open','UPDATE') THEN
    RAISE EXCEPTION 'BP05 may lock runtime state but must not mutate simulation-state columns';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid=v_signature
      AND p.prosecdef
      AND 'pg_catalog, sw_police, sw_core, sw_runtime'=replace(array_to_string(p.proconfig,','),'search_path=','')
  ) THEN
    RAISE EXCEPTION 'structure-change writer must be SECURITY DEFINER with the fixed trusted search path';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM pg_proc p,
         LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
    WHERE p.oid=v_signature
      AND acl.grantee=0
      AND acl.privilege_type='EXECUTE'
  ) THEN
    RAISE EXCEPTION 'PUBLIC must not execute the structure-change writer';
  END IF;
  IF has_function_privilege('sw_game_readonly',v_signature,'EXECUTE') THEN
    RAISE EXCEPTION 'read-only game role must not execute the structure-change writer';
  END IF;
  IF NOT has_function_privilege('sw_game_command',v_signature,'EXECUTE') THEN
    RAISE EXCEPTION 'trusted game-command role must execute the controlled structure-change writer';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.structure_change_event','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.organisation_component_version','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.reporting_relationship_termination','INSERT') THEN
    RAISE EXCEPTION 'game-command role must not bypass the controlled writer through direct table inserts';
  END IF;
END
$bp05$;
SELECT 'BP05 structure-change writer access-control acceptance passed' AS result;
