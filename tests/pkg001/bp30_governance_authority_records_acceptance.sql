\set ON_ERROR_STOP on
BEGIN;
DO $bp30$
DECLARE
  v_ok boolean;
  v_refs text[];
  v_id text := 'TEST-BP30-REORG-DECISION';
BEGIN
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP30-REORG-GRANT','TEST-GRANTOR','TEST-APPROVER','POLICE-STRUCTURE',
    'organisation_reorganisation','police_service','SWPS-DEP-001',0,
    'TEST-ROOT-AUTHORITY','BP30:acceptance'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    v_id,'organisation_reorganisation','approved','TEST-PROPOSER','TEST-APPROVER',
    'TEST-BP30-REORG-GRANT','police_service','SWPS-DEP-001',5,
    'Disposable BP30 authority contract positive path','BP30:acceptance','bp30-reorg-accept-0001'
  );

  SELECT sw_governance.decision_authorises(
    v_id,'TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',5
  ) INTO v_ok;
  IF NOT v_ok THEN RAISE EXCEPTION 'valid BP30 governance decision was not authorised'; END IF;

  SELECT array_agg(decision_id) INTO v_refs
  FROM sw_governance.bp30_authorised_decision_refs(
    'TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',5
  );
  IF v_refs IS NULL OR NOT (v_id=ANY(v_refs)) THEN
    RAISE EXCEPTION 'BP30 scoped decision-reference reader omitted a live matching decision';
  END IF;
  SELECT array_agg(decision_id) INTO v_refs
  FROM sw_governance.bp30_authorised_decision_refs(
    'OTHER-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',5
  );
  IF v_refs IS NOT NULL THEN
    RAISE EXCEPTION 'BP30 scoped decision-reference reader disclosed another actor decision';
  END IF;


  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP30-EXEC-GRANT','TEST-ROOT','TEST-EXECUTOR','POLICE-STRUCTURE',
    'restricted_approval_execution','police_service','SWPS-DEP-001',0,
    'TEST-ROOT-AUTHORITY','BP30:acceptance'
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP30-INDEPENDENT-EXECUTION','restricted_approval_execution','approved',
    'TEST-PROPOSER','TEST-APPROVER','TEST-BP30-EXEC-GRANT',
    'police_service','SWPS-DEP-001',5,
    'Independent executor must differ from proposer and approver',
    'BP30:acceptance','bp30-independent-execution-0001'
  );
  SELECT sw_governance.decision_execution_authorises(
    'TEST-BP30-INDEPENDENT-EXECUTION','TEST-EXECUTOR',
    'restricted_approval_execution','police_service','SWPS-DEP-001',5
  ) INTO v_ok;
  IF NOT v_ok THEN RAISE EXCEPTION 'independent executor was not authorised'; END IF;
  SELECT sw_governance.decision_execution_authorises(
    'TEST-BP30-INDEPENDENT-EXECUTION','TEST-APPROVER',
    'restricted_approval_execution','police_service','SWPS-DEP-001',5
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'approver was allowed to execute the same restricted action'; END IF;
  SELECT sw_governance.decision_execution_authorises(
    'TEST-BP30-INDEPENDENT-EXECUTION','TEST-PROPOSER',
    'restricted_approval_execution','police_service','SWPS-DEP-001',5
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'proposer was allowed to execute the restricted action'; END IF;
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP30-SELF-APPROVAL','restricted_approval_execution','approved',
    'TEST-SELF','TEST-SELF','TEST-BP30-EXEC-GRANT',
    'police_service','SWPS-DEP-001',5,
    'Self-approved decisions cannot authorise independent execution',
    'BP30:acceptance','bp30-self-approval-0001'
  );
  SELECT sw_governance.decision_execution_authorises(
    'TEST-BP30-SELF-APPROVAL','TEST-EXECUTOR',
    'restricted_approval_execution','police_service','SWPS-DEP-001',5
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'self-approved governance decision authorised execution'; END IF;


  SELECT sw_governance.decision_authorises(
    v_id,'OTHER-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',5
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'decision incorrectly authorised a different actor'; END IF;

  SELECT sw_governance.decision_authorises(
    v_id,'TEST-APPROVER','component_reparent',
    'police_service','SWPS-DEP-001',5
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'decision incorrectly authorised a different action'; END IF;

  SELECT sw_governance.decision_authorises(
    v_id,'TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',4
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'decision incorrectly authorised before effective tick'; END IF;

  SELECT sw_governance.decision_authorises(
    v_id,'TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-OTHER',5
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'decision incorrectly authorised outside its exact scope'; END IF;

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
    rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP30-EXPIRED-DECISION','organisation_reorganisation','approved',
    'TEST-PROPOSER','TEST-APPROVER','TEST-BP30-REORG-GRANT',
    'police_service','SWPS-DEP-001',5,6,
    'Disposable BP30 expiry boundary','BP30:acceptance','bp30-reorg-expiry-0001'
  );
  SELECT sw_governance.decision_authorises(
    'TEST-BP30-EXPIRED-DECISION','TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',5
  ) INTO v_ok;
  IF NOT v_ok THEN RAISE EXCEPTION 'decision was not authorised before its expiry tick'; END IF;
  SELECT sw_governance.decision_authorises(
    'TEST-BP30-EXPIRED-DECISION','TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',6
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'expired governance decision remained authorised'; END IF;

  INSERT INTO sw_governance.authority_grant_event(
    authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    'TEST-BP30-REORG-GRANT','suspended',6,'TEST-AUTHORITY','TEST-ROOT-AUTHORITY',
    'Test suspension','BP30:acceptance'
  );
  SELECT sw_governance.decision_authorises(
    v_id,'TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',6
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'suspended authority grant remained valid'; END IF;

  INSERT INTO sw_governance.authority_grant_event(
    authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    'TEST-BP30-REORG-GRANT','reactivated',7,'TEST-AUTHORITY','TEST-ROOT-AUTHORITY',
    'Test reactivation','BP30:acceptance'
  );
  SELECT sw_governance.decision_authorises(
    v_id,'TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',7
  ) INTO v_ok;
  IF NOT v_ok THEN RAISE EXCEPTION 'reactivated authority grant did not recover'; END IF;

  INSERT INTO sw_governance.authority_grant_event(
    authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    'TEST-BP30-REORG-GRANT','revoked',8,'TEST-AUTHORITY','TEST-ROOT-AUTHORITY',
    'Test revocation','BP30:acceptance'
  );
  SELECT sw_governance.decision_authorises(
    v_id,'TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',8
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'revoked authority grant remained valid'; END IF;

  BEGIN
    INSERT INTO sw_governance.authority_grant_event(
      authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
    ) VALUES (
      'TEST-BP30-REORG-GRANT','reactivated',9,'TEST-AUTHORITY','TEST-ROOT-AUTHORITY',
      'Must be rejected after revocation','BP30:acceptance'
    );
    RAISE EXCEPTION 'revoked authority grant was reactivated';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='revoked authority grant was reactivated' THEN RAISE; END IF;
  END;


  -- Delegation is exercised only where the BP42 authentication owner schema is installed.
  -- BP03's focused BP30 contract intentionally has no BP42 session/policy tables.
  IF to_regclass('sw_auth.policy_version') IS NOT NULL
     AND to_regclass('sw_auth.session') IS NOT NULL
     AND to_regclass('sw_auth.principal') IS NOT NULL THEN
  DECLARE
    v_policy text;
    v_session uuid := gen_random_uuid();
    v_principal uuid := gen_random_uuid();
    v_tick bigint;
    v_child text;
  BEGIN
    SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
    SELECT policy_version INTO v_policy FROM sw_auth.policy_version WHERE active=true;
    IF v_policy IS NULL THEN
      v_policy:='BP30-DELEGATION-'||gen_random_uuid()::text;
      INSERT INTO sw_auth.policy_version(policy_version,description,active)
      VALUES(v_policy,'Disposable BP30 delegation acceptance',true);
    END IF;
    INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind)
    VALUES(v_principal,'bp30-delegation-test',v_principal::text,'player');
    INSERT INTO sw_auth.session(
      session_id,principal_id,credential_digest,issued_at,expires_at,policy_version
    ) VALUES (
      v_session,v_principal,decode(repeat('00',32),'hex'),clock_timestamp()-interval '1 minute',
      clock_timestamp()+interval '1 hour',v_policy
    );

    INSERT INTO sw_governance.authority_grant(
      authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
      scope_kind,scope_ref,effective_from_tick,subdelegation_allowed,
      source_decision_ref,source_ref
    ) VALUES (
      'TEST-BP30-DELEGATION-PARENT','TEST-ROOT','NPC-CHIEF-01','CASE-REVIEW',
      'case_export','case','CASE-123',v_tick,true,
      'TEST-BP30-DELEGATION-DECISION','BP30:delegation-test'
    );
    INSERT INTO sw_governance.governance_decision(
      decision_id,decision_class,decision_status,proposer_ref,approver_ref,
      authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
      rationale,source_ref,idempotency_key
    ) VALUES (
      'TEST-BP30-DELEGATION-DECISION','case_export','approved',
      'NPC-CHIEF-PROPOSER','NPC-CHIEF-01','TEST-BP30-DELEGATION-PARENT',
      'case','CASE-123',v_tick,v_tick+20,
      'Approved finite parent delegation','BP30:delegation-test','bp30-parent-decision-0001'
    );

    SELECT sw_governance.delegate_authority(
      v_session,'TEST-BP30-DELEGATION-PARENT','TEST-BP30-DELEGATION-CHILD',
      'NPC-UNIT-COMMANDER-01',v_tick+10,false,
      'BP30:delegation-test','bp30-child-delegation-0001'
    ) INTO v_child;
    IF v_child<>'TEST-BP30-DELEGATION-CHILD' THEN
      RAISE EXCEPTION 'BP30 delegation writer returned an unexpected child grant';
    END IF;
    SELECT sw_governance.delegate_authority(
      v_session,'TEST-BP30-DELEGATION-PARENT','TEST-BP30-DELEGATION-CHILD',
      'NPC-UNIT-COMMANDER-01',v_tick+10,false,
      'BP30:delegation-test','bp30-child-delegation-0001'
    ) INTO v_child;
    IF v_child<>'TEST-BP30-DELEGATION-CHILD' THEN
      RAISE EXCEPTION 'BP30 delegation retry did not return the original child grant';
    END IF;

    SELECT sw_governance.decision_execution_authorises(
      'TEST-BP30-DELEGATION-DECISION','NPC-UNIT-COMMANDER-01',
      'case_export','case','CASE-123',v_tick
    ) INTO v_ok;
    IF NOT v_ok THEN RAISE EXCEPTION 'valid child delegation did not authorise its recipient'; END IF;

    SELECT sw_governance.decision_execution_authorises(
      'TEST-BP30-DELEGATION-DECISION','NPC-UNIT-COMMANDER-01',
      'case_export','case','CASE-OTHER',v_tick
    ) INTO v_ok;
    IF v_ok THEN RAISE EXCEPTION 'child delegation widened its parent resource scope'; END IF;
    SELECT sw_governance.decision_execution_authorises(
      'TEST-BP30-DELEGATION-DECISION','NPC-UNIT-COMMANDER-01',
      'case_export','case','CASE-123',v_tick+10
    ) INTO v_ok;
    IF v_ok THEN RAISE EXCEPTION 'expired child delegation remained authorised'; END IF;

    BEGIN
      PERFORM sw_governance.delegate_authority(
        v_session,'TEST-BP30-DELEGATION-CHILD','TEST-BP30-DELEGATION-GRANDCHILD',
        'NPC-THIRD-01',v_tick+5,false,'BP30:delegation-test',
        'bp30-grandchild-denied-0001'
      );
      RAISE EXCEPTION 'child grant without subdelegation permission created a grandchild';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM='child grant without subdelegation permission created a grandchild' THEN RAISE; END IF;
    END;

    INSERT INTO sw_governance.authority_grant_event(
      authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
    ) VALUES (
      'TEST-BP30-DELEGATION-PARENT','revoked',v_tick+1,'TEST-ROOT',
      'TEST-BP30-DELEGATION-DECISION','Parent grant revoked','BP30:delegation-test'
    );
    SELECT sw_governance.decision_execution_authorises(
      'TEST-BP30-DELEGATION-DECISION','NPC-UNIT-COMMANDER-01',
      'case_export','case','CASE-123',v_tick+1
    ) INTO v_ok;
    IF v_ok THEN RAISE EXCEPTION 'revoked parent authority did not invalidate its child'; END IF;
  END;
  END IF;

  IF has_table_privilege('sw_game_command','sw_governance.governance_decision','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_governance.governance_decision','SELECT') THEN
    RAISE EXCEPTION 'BP30 governance decision table exposes an unintended game-role privilege';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_governance.decision_authorises(text,text,text,text,text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP05 command role cannot call BP30 decision authority resolver';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_governance.bp30_authorised_decision_refs(text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_governance.bp30_authorised_decision_refs(text,text,text,text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP30 scoped decision-reference reader has incorrect game-role privileges';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_governance.decision_execution_authorises(text,text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_governance.decision_execution_authorises(text,text,text,text,text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP30 independent execution resolver has incorrect game-role privileges';
  END IF;
END
$bp30$;
COMMIT;
