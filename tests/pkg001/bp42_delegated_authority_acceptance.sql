-- BP42 durable delegation lifecycle acceptance. Run only on disposable PostgreSQL.
BEGIN;
DO $bp42$
DECLARE
  v_policy text := 'BP42-DELEGATION-'||gen_random_uuid()::text;
  v_issuer uuid := gen_random_uuid();
  v_recipient uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_issuer_session uuid := gen_random_uuid();
  v_recipient_session uuid := gen_random_uuid();
  v_at timestamptz := clock_timestamp()+interval '1 second';
  v_delegation bigint;
  v_future_delegation bigint;
  v_count bigint;
  v_revoke_denied boolean := false;
BEGIN
  INSERT INTO sw_auth.policy_version(policy_version,description,active)
  VALUES(v_policy,'Disposable BP42 delegation lifecycle acceptance',true);
  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind)
  VALUES
    (v_issuer,'bp42-delegation-test',v_issuer::text,'player'),
    (v_recipient,'bp42-delegation-test',v_recipient::text,'officer'),
    (v_other,'bp42-delegation-test',v_other::text,'player');
  INSERT INTO sw_auth.session(
    session_id,principal_id,credential_digest,issued_at,expires_at,policy_version
  ) VALUES
    (v_issuer_session,v_issuer,gen_random_bytes(32),v_at-interval '1 minute',v_at+interval '2 hours',v_policy),
    (v_recipient_session,v_recipient,gen_random_bytes(32),v_at-interval '1 minute',v_at+interval '2 hours',v_policy);
  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES
    ('delegate_authority','case/42','case_review','allow',v_issuer,v_policy,v_at-interval '1 minute'),
    ('read_case','case/42','case_review','allow',v_issuer,v_policy,v_at-interval '1 minute'),
    ('delegate_authority','case/FUTURE','future_review','allow',v_issuer,v_policy,v_at-interval '1 minute'),
    ('read_future','case/FUTURE','future_review','allow',v_issuer,v_policy,v_at-interval '1 minute');

  v_delegation := sw_auth.issue_delegated_authority(
    v_issuer_session,v_recipient,'read_case','case/42','case_review',
    v_at,v_at+interval '1 hour',v_at
  );
  SELECT count(*) INTO v_count
  FROM sw_auth.matching_permission_grants(
    v_recipient_session,'read_case','case/42','case_review',v_at+interval '5 minutes'
  )
  WHERE effect='allow';
  IF v_count<>1 THEN
    RAISE EXCEPTION 'recipient did not receive the exact delegated scope';
  END IF;

  SELECT count(*) INTO v_count
  FROM sw_auth.matching_permission_grants(
    v_recipient_session,'read_case','case/42','case_review',v_at+interval '2 hours'
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'delegated authority survived expiry';
  END IF;

  PERFORM sw_auth.revoke_delegated_authority(
    v_issuer_session,v_delegation,v_at+interval '10 minutes'
  );
  SELECT count(*) INTO v_count
  FROM sw_auth.matching_permission_grants(
    v_recipient_session,'read_case','case/42','case_review',v_at+interval '11 minutes'
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'revoked delegated authority remained effective';
  END IF;

  v_future_delegation := sw_auth.issue_delegated_authority(
    v_issuer_session,v_recipient,'read_future','case/FUTURE','future_review',
    v_at+interval '1 day',v_at+interval '2 days',v_at
  );
  PERFORM sw_auth.revoke_delegated_authority(
    v_issuer_session,v_future_delegation,v_at+interval '5 minutes'
  );
  SELECT count(*) INTO v_count
  FROM sw_auth.matching_permission_grants(
    v_recipient_session,'read_future','case/FUTURE','future_review',
    v_at+interval '1 day 1 minute'
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'pre-activation revocation allowed a future delegation to activate';
  END IF;

  BEGIN
    PERFORM sw_auth.revoke_delegated_authority(
      v_issuer_session,v_delegation,v_at+interval '12 minutes'
    );
  EXCEPTION WHEN OTHERS THEN
    v_revoke_denied := true;
  END;
  IF NOT v_revoke_denied THEN
    RAISE EXCEPTION 'duplicate revocation was accepted';
  END IF;

  BEGIN
    PERFORM sw_auth.issue_delegated_authority(
      v_issuer_session,v_issuer,'read_case','case/42','case_review',
      v_at,v_at+interval '1 hour',v_at
    );
    RAISE EXCEPTION 'self-delegation was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='self-delegation was accepted' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_auth.issue_delegated_authority(
      v_recipient_session,v_other,'read_case','case/42','case_review',
      v_at,v_at+interval '1 hour',v_at
    );
    RAISE EXCEPTION 'recipient without delegation authority issued a grant';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='recipient without delegation authority issued a grant' THEN RAISE; END IF;
  END;

  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.audit
    WHERE principal_id=v_issuer AND action='delegate_authority'
      AND resource='delegation:'||v_delegation::text
      AND reason='delegation_issued'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_auth.audit
    WHERE principal_id=v_issuer AND action='revoke_authority'
      AND resource='delegation:'||v_delegation::text
      AND reason='delegation_revoked'
  ) THEN
    RAISE EXCEPTION 'delegation issue/revoke audit events are missing';
  END IF;

  IF has_table_privilege('sw_game_command','sw_auth.delegated_authority','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_auth.delegated_authority','SELECT')
     OR has_function_privilege('sw_game_readonly',
       'sw_auth.issue_delegated_authority(uuid,uuid,text,text,text,timestamptz,timestamptz,timestamptz)',
       'EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_auth.issue_delegated_authority(uuid,uuid,text,text,text,timestamptz,timestamptz,timestamptz)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'delegation writer ACL is not least privilege';
  END IF;
END
$bp42$;
ROLLBACK;
