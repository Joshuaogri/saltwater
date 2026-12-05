-- BP08 roster reader must be current-tick, BP42 decision-scoped and non-enumerable.
-- All authorization fixtures are disposable and rolled back.
\set ON_ERROR_STOP on
BEGIN;
DO $bp08_roster_reader$
DECLARE
  v_proc oid;
  v_def text;
  v_acl aclitem[];
  v_owner oid;
  v_tick bigint;
  v_unit text;
  v_rows bigint;
  v_policy text;
  v_principal uuid := gen_random_uuid();
  v_session uuid := gen_random_uuid();
  v_at timestamptz := clock_timestamp();
BEGIN
  -- Resolve the declared signature directly; formatted identity-argument
  -- text is not a stable lookup contract across PostgreSQL versions.
  SELECT 'sw_police.unit_roster_at_tick(uuid,text,bigint)'::regprocedure::oid
    INTO STRICT v_proc;
  SELECT pg_get_functiondef(p.oid),p.proacl,p.proowner
    INTO STRICT v_def,v_acl,v_owner
  FROM pg_proc p
  WHERE p.oid=v_proc;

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
     OR position('career.career_status' IN v_def)=0
     OR position('active' IN v_def)=0
     OR position('sw_player.identity_binding' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 roster reader is missing BP42 authorization, deny precedence, current-tick or effective interval filters';
  END IF;

  IF has_table_privilege('sw_game_command','sw_police.unit_membership','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_police.unit_membership','SELECT') THEN
    RAISE EXCEPTION 'game roles must not bypass the BP08 protected roster reader';
  END IF;

  -- Invalid, null and stale sessions must fail closed.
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

  -- A real, active session without an allow grant must still see no roster.
  SELECT policy_version INTO v_policy
  FROM sw_auth.policy_version WHERE active=true;
  IF v_policy IS NULL THEN
    v_policy:='BP08-ROSTER-ACCEPT-'||gen_random_uuid()::text;
    INSERT INTO sw_auth.policy_version(policy_version,description,active)
    VALUES(v_policy,'Disposable BP08 roster reader acceptance policy',true);
  END IF;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES(v_principal,'bp08-roster-acceptance',v_principal::text,'test','active');
  INSERT INTO sw_auth.session(
    session_id,principal_id,credential_digest,issued_at,expires_at,policy_version
  ) VALUES(
    v_session,v_principal,gen_random_bytes(32),v_at-interval '1 minute',
    v_at+interval '1 hour',v_policy
  );

  SELECT count(*) INTO v_rows
  FROM sw_police.unit_roster_at_tick(v_session,v_unit,v_tick);
  IF v_rows<>0 THEN
    RAISE EXCEPTION 'valid session without an allow grant unexpectedly read BP08 roster rows';
  END IF;

  -- An explicit deny must also fail closed, even if a broad allow exists.
  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES
    ('read_unit_roster','unit/'||v_unit,'operational_command','allow',v_principal,v_policy,v_at-interval '1 minute'),
    ('read_unit_roster','unit/'||v_unit,'operational_command','deny',v_principal,v_policy,v_at-interval '1 minute');

  SELECT count(*) INTO v_rows
  FROM sw_police.unit_roster_at_tick(v_session,v_unit,v_tick);
  IF v_rows<>0 THEN
    RAISE EXCEPTION 'explicit BP42 deny failed to override allow for BP08 roster read';
  END IF;
END
$bp08_roster_reader$;
SELECT 'BP08 protected roster reader security acceptance passed' AS result;
ROLLBACK;
