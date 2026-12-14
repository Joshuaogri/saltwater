-- BP42 grant reads are scoped to the verified session and exact requested decision context.
BEGIN;
DO $bp42$
DECLARE
  v_policy text;
  v_at timestamptz := clock_timestamp()+interval '1 second';
  v_principal uuid := gen_random_uuid();
  v_other_principal uuid := gen_random_uuid();
  v_session uuid := gen_random_uuid();
  v_count bigint;
  v_allow bigint;
  v_deny bigint;
  v_expiring_grant bigint;
  v_revocable_grant bigint;
  v_proc record;
BEGIN
  SELECT policy_version INTO v_policy
  FROM sw_auth.policy_version WHERE active=true;
  IF v_policy IS NULL THEN
    v_policy:='BP42-ACCEPT-'||gen_random_uuid()::text;
    INSERT INTO sw_auth.policy_version(policy_version,description,active)
    VALUES(v_policy,'Disposable BP42 decision-scope acceptance',true);
  END IF;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind)
  VALUES
    (v_principal,'bp42-acceptance',v_principal::text,'player'),
    (v_other_principal,'bp42-acceptance',v_other_principal::text,'player');

  INSERT INTO sw_auth.session(
    session_id,principal_id,credential_digest,issued_at,expires_at,policy_version
  ) VALUES (
    v_session,v_principal,gen_random_bytes(32),v_at-interval '1 minute',
    v_at+interval '4 hours',v_policy
  );

  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_at)
  VALUES(v_principal,'case_reader',v_at-interval '1 minute');

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES
    ('read_case','case/SEC-42','investigation','allow',v_principal,v_policy,v_at-interval '1 minute'),
    ('read_case','case/SEC-42','investigation','deny',v_principal,v_policy,v_at-interval '1 minute'),
    ('read_case','case/SEC-42','training','allow',v_principal,v_policy,v_at-interval '1 minute'),
    ('read_case','case/OTHER','investigation','allow',v_principal,v_policy,v_at-interval '1 minute'),
    ('read_case','case/SEC-42','investigation','allow',v_other_principal,v_policy,v_at-interval '1 minute');

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,role_code,policy_version,valid_from
  ) VALUES('read_case','case/*','investigation','allow','case_reader',v_policy,v_at-interval '1 minute');

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_kind,policy_version,valid_from
  ) VALUES('read_case','case/SEC-42','investigation','allow','officer',v_policy,v_at-interval '1 minute');

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,role_code,policy_version,valid_from
  ) VALUES
    ('read_case','case/SEC-42','investigation','allow','unassigned_role',v_policy,v_at-interval '1 minute'),
    ('export_case','case/SEC-42','investigation','allow','case_reader',v_policy,v_at-interval '1 minute');

  SELECT count(*),count(*) FILTER(WHERE effect='allow'),count(*) FILTER(WHERE effect='deny')
    INTO v_count,v_allow,v_deny
  FROM sw_auth.matching_permission_grants(
    v_session,'read_case','case/SEC-42','investigation',v_at
  );
  IF v_count<>3 OR v_allow<>2 OR v_deny<>1 THEN
    RAISE EXCEPTION 'BP42 scoped grant reader returned %, allow %, deny %; expected 3, 2, 1',
      v_count,v_allow,v_deny;
  END IF;

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,
    valid_from,expires_at
  ) VALUES (
    'read_expiring','case/EXPIRING','investigation','allow',
    v_principal,v_policy,v_at-interval '1 minute',v_at+interval '1 hour'
  ) RETURNING grant_id INTO v_expiring_grant;
  SELECT count(*) INTO v_count
  FROM sw_auth.matching_permission_grants(
    v_session,'read_expiring','case/EXPIRING','investigation',v_at+interval '2 hours'
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'BP42 returned an expired permission grant';
  END IF;

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES (
    'read_revocable','case/REVOCABLE','investigation','allow',
    v_principal,v_policy,v_at-interval '1 minute'
  ) RETURNING grant_id INTO v_revocable_grant;
  UPDATE sw_auth.permission_grant SET revoked_at=v_at+interval '2 hours'
  WHERE grant_id=v_revocable_grant;
  SELECT count(*) INTO v_count
  FROM sw_auth.matching_permission_grants(
    v_session,'read_revocable','case/REVOCABLE','investigation',v_at+interval '3 hours'
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'BP42 returned a revoked permission grant';
  END IF;

  UPDATE sw_auth.principal_role SET revoked_at=v_at
  WHERE principal_id=v_principal AND role_code='case_reader';
  SELECT count(*) INTO v_count
  FROM sw_auth.matching_permission_grants(
    v_session,'read_case','case/SEC-42','investigation',v_at
  );
  IF v_count<>2 THEN
    RAISE EXCEPTION 'BP42 scoped reader did not immediately exclude a revoked role grant';
  END IF;

  UPDATE sw_auth.session SET status='revoked',revoked_at=v_at WHERE session_id=v_session;
  SELECT count(*) INTO v_count
  FROM sw_auth.matching_permission_grants(
    v_session,'read_case','case/SEC-42','investigation',v_at
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'BP42 scoped reader returned grants for a revoked session';
  END IF;

  FOR v_proc IN
    SELECT p.oid::regprocedure AS signature,p.prosecdef,p.proconfig,p.proacl,p.proowner
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_auth' AND p.proname='matching_permission_grants'
  LOOP
    IF NOT v_proc.prosecdef
       OR NOT EXISTS (
         SELECT 1 FROM unnest(v_proc.proconfig) cfg
         WHERE replace(cfg,' ','')='search_path=pg_catalog,sw_auth'
       )
       OR NOT has_function_privilege('sw_game_command',v_proc.signature,'EXECUTE')
       OR has_function_privilege('sw_game_readonly',v_proc.signature,'EXECUTE')
       OR EXISTS (
         SELECT 1 FROM aclexplode(coalesce(v_proc.proacl,acldefault('f',v_proc.proowner))) a
         WHERE a.grantee=0 AND a.privilege_type='EXECUTE'
       ) THEN
      RAISE EXCEPTION 'BP42 scoped grant reader security boundary is incorrect';
    END IF;
  END LOOP;

  IF has_table_privilege('sw_game_command','sw_auth.permission_grant','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_auth.permission_grant','SELECT') THEN
    RAISE EXCEPTION 'game roles must not directly enumerate the permission grant catalogue';
  END IF;
END
$bp42$;
ROLLBACK;
