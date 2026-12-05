-- BP08 roster reader must be current-tick, BP42 decision-scoped and non-enumerable.
\set ON_ERROR_STOP on
DO $bp08_roster_reader$
DECLARE
  v_proc oid;
  v_def text;
  v_acl aclitem[];
  v_owner oid;
  v_tick bigint;
  v_unit text;
  v_rows bigint;
BEGIN
  SELECT p.oid,pg_get_functiondef(p.oid),p.proacl,p.proowner
    INTO STRICT v_proc,v_def,v_acl,v_owner
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='sw_police' AND p.proname='unit_roster_at_tick'
    AND pg_get_function_identity_arguments(p.oid)='uuid, text, bigint';

  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid=v_proc)
     OR NOT EXISTS(SELECT 1 FROM unnest((SELECT proconfig FROM pg_proc WHERE oid=v_proc)) c
                   WHERE replace(c,' ','')='search_path=pg_catalog,sw_police,sw_auth,sw_runtime')
     OR NOT has_function_privilege('sw_game_command',v_proc,'EXECUTE')
     OR has_function_privilege('sw_game_readonly',v_proc,'EXECUTE')
     OR EXISTS(SELECT 1 FROM aclexplode(coalesce(v_acl,acldefault('f',v_owner))) a
               WHERE a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'BP08 roster reader execution boundary is incorrect';
  END IF;

  IF position('matching_permission_grants' IN v_def)=0
     OR position('read_unit_roster' IN v_def)=0
     OR position('operational_command' IN v_def)=0
     OR position('d.has_allow AND NOT d.has_deny' IN v_def)=0
     OR position('p_tick=t.world_tick' IN v_def)=0
     OR position('effective_from_tick' IN v_def)=0
     OR position('planned_end_tick' IN v_def)=0
     OR position('actual_end_tick' IN v_def)=0
     OR position('personnel_service_current' IN v_def)=0
     OR position('service_state' IN v_def)=0
     OR position('authorised_post_component_owner_at' IN v_def)=0
     OR position('career.player_id IS NULL' IN v_def)=0
     OR position("career.career_status='active'" IN v_def)=0
     OR position('sw_player.identity_binding' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 roster reader is missing BP42 authorization, deny precedence, current-tick or effective interval filters';
  END IF;

  IF has_table_privilege('sw_game_command','sw_police.unit_membership','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_police.unit_membership','SELECT') THEN
    RAISE EXCEPTION 'game roles must not bypass the BP08 protected roster reader';
  END IF;

  -- Behavioral negative paths: an unknown session, NULL session, and stale tick
  -- must all fail closed without requiring fabricated NPC roster fixtures.
      SELECT world_tick INTO STRICT v_tick
    FROM sw_runtime.state WHERE singleton=true;
    SELECT unit_id INTO v_unit
    FROM sw_police.unit_profile
    ORDER BY unit_id
    LIMIT 1;

    SELECT count(*) INTO v_rows
    FROM sw_police.unit_roster_at_tick(gen_random_uuid(),v_unit,v_tick);
    IF v_rows<>0 THEN
      RAISE EXCEPTION 'unknown session unexpectedly read BP08 roster rows';
    END IF;

    SELECT count(*) INTO v_rows
    FROM sw_police.unit_roster_at_tick(NULL,v_unit,v_tick);
    IF v_rows<>0 THEN
      RAISE EXCEPTION 'NULL session unexpectedly read BP08 roster rows';
    END IF;

    SELECT count(*) INTO v_rows
    FROM sw_police.unit_roster_at_tick(gen_random_uuid(),v_unit,v_tick-1);
    IF v_rows<>0 THEN
      RAISE EXCEPTION 'stale tick unexpectedly read BP08 roster rows';
    END IF;
END
$bp08_roster_reader$;
SELECT 'BP08 protected roster reader security acceptance passed' AS result;
