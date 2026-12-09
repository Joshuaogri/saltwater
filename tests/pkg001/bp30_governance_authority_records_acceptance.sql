\set ON_ERROR_STOP on
BEGIN;
DO $bp30$
DECLARE
  v_ok boolean;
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

  IF has_table_privilege('sw_game_command','sw_governance.governance_decision','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_governance.governance_decision','SELECT') THEN
    RAISE EXCEPTION 'BP30 governance decision table exposes an unintended game-role privilege';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_governance.decision_authorises(text,text,text,text,text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP05 command role cannot call BP30 decision authority resolver';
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
