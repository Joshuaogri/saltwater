-- BP34/BP05 funded-post integration acceptance.
-- Disposable database only. No production financial records are created.
BEGIN;

CREATE TEMP TABLE bp34_test_post(post_id text PRIMARY KEY) ON COMMIT DROP;

DO $test$
DECLARE
  v_post text;
  v_state text;
  v_result record;
  v_expiring_post text;
  v_exception_only_post text;
BEGIN
  SELECT post_id INTO v_post
  FROM sw_police.authorised_post
  WHERE post_status='vacant'
  ORDER BY post_id
  LIMIT 1;
  IF v_post IS NULL THEN RAISE EXCEPTION 'fixture requires one existing vacant BP05 post'; END IF;
  INSERT INTO bp34_test_post(post_id) VALUES (v_post);

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-GRANT-001','TEST-GOVERNOR','TEST-FINANCE-AUTHOR',
    'POLICE_FINANCE_APPROVAL','APPROVE_POLICE_POST_FUNDING',
    'POLICE_POST',v_post,0,'TEST-BP34-GOV-DECISION-001','test:bp34:grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-GOV-DECISION-001','APPROVE_POLICE_POST_FUNDING','approved',
    'TEST-FINANCE-PROPOSER','TEST-FINANCE-AUTHOR','TEST-BP34-GRANT-001',
    'POLICE_POST',v_post,0,'Disposable BP34 funded-post acceptance authority',
    'test:bp34:governance-decision','test:bp34:gov-decision-001'
  );

  INSERT INTO sw_finance.budget_version(
    budget_version_ref,owner_institution_ref,version_no,currency_ref,
    effective_from_tick,approval_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-BUDGET-V1','SWPS-DEP-001',1,'TEST-CURRENCY-REF',
    0,'TEST-BP34-GOV-DECISION-001','test:bp34:budget'
  );

  INSERT INTO sw_finance.appropriation(
    appropriation_ref,budget_version_ref,purpose_ref,ceiling_minor_units,
    effective_from_tick,authority_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-APPROPRIATION-001','TEST-BP34-BUDGET-V1','POLICE_ESTABLISHMENT',
    1000000,0,'TEST-BP34-GOV-DECISION-001','test:bp34:appropriation'
  );

  INSERT INTO sw_finance.allocation(
    allocation_ref,appropriation_ref,cost_centre_ref,allocated_minor_units,
    effective_from_tick,authority_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-ALLOCATION-001','TEST-BP34-APPROPRIATION-001','SWPS-CMD-CORP',
    500000,0,'TEST-BP34-GOV-DECISION-001','test:bp34:allocation'
  );

  INSERT INTO sw_finance.commitment(
    commitment_ref,allocation_ref,obligation_kind,obligation_ref,
    amount_minor_units,effective_tick,authority_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-COMMITMENT-001','TEST-BP34-ALLOCATION-001','police_post',v_post,
    100000,0,'TEST-BP34-GOV-DECISION-001','test:bp34:commitment'
  );

  IF sw_finance.record_police_post_funding(
    'TEST-BP34-FUNDING-001',v_post,'TEST-BP34-BUDGET-V1',
    'TEST-BP34-APPROPRIATION-001','TEST-BP34-ALLOCATION-001',
    'TEST-BP34-COMMITMENT-001',100000,'TEST-BP34-GOV-DECISION-001',
    'TEST-FINANCE-AUTHOR',0,NULL,'test-watermark-1','test-policy-1',
    'VALID_APPROPRIATION_AND_COMMITMENT','TEST-FINANCE-SOURCE',
    'test:bp34:funding-decision-001','test:bp34:post-funding'
  )<>'TEST-BP34-FUNDING-001' THEN
    RAISE EXCEPTION 'authorised police-post funding decision was not recorded';
  END IF;

  -- Exact replay returns the original immutable decision.
  PERFORM sw_finance.record_police_post_funding(
    'TEST-BP34-FUNDING-001',v_post,'TEST-BP34-BUDGET-V1',
    'TEST-BP34-APPROPRIATION-001','TEST-BP34-ALLOCATION-001',
    'TEST-BP34-COMMITMENT-001',100000,'TEST-BP34-GOV-DECISION-001',
    'TEST-FINANCE-AUTHOR',0,NULL,'test-watermark-1','test-policy-1',
    'VALID_APPROPRIATION_AND_COMMITMENT','TEST-FINANCE-SOURCE',
    'test:bp34:funding-decision-001','test:bp34:post-funding'
  );

  -- Reusing the same request key for a different decision is rejected.
  BEGIN
    PERFORM sw_finance.record_police_post_funding(
      'TEST-BP34-FUNDING-CONFLICT',v_post,'TEST-BP34-BUDGET-V1',
      'TEST-BP34-APPROPRIATION-001','TEST-BP34-ALLOCATION-001',
      'TEST-BP34-COMMITMENT-001',100000,'TEST-BP34-GOV-DECISION-001',
      'TEST-FINANCE-AUTHOR',0,NULL,'test-watermark-1','test-policy-1',
      'VALID_APPROPRIATION_AND_COMMITMENT','TEST-FINANCE-SOURCE',
      'test:bp34:funding-decision-001','test:bp34:post-funding-conflict'
    );
    RAISE EXCEPTION 'conflicting funding decision replay unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='conflicting funding decision replay unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%idempotency reference conflicts with prior record%' THEN RAISE; END IF;
  END;

  IF (SELECT count(*) FROM sw_finance.police_post_funding
      WHERE idempotency_key='test:bp34:funding-decision-001')<>1 THEN
    RAISE EXCEPTION 'funding decision replay created duplicate source records';
  END IF;

  IF (SELECT idempotency_key FROM sw_finance.bp34_financial_audit_trace
      WHERE event_type='FUNDING_DECISION'
        AND event_ref='TEST-BP34-FUNDING-001')
      IS DISTINCT FROM 'test:bp34:funding-decision-001' THEN
    RAISE EXCEPTION 'financial audit trace omitted funding-decision idempotency provenance';
  END IF;

  IF sw_finance.record_finance_source_status(
    'TEST-BP34-SOURCE-AVAILABLE-001','TEST-FINANCE-SOURCE','available',0,
    'test-source-watermark-1','TEST-FINANCE-SOURCE-MONITOR',
    'test:bp34:source-status-available-1','test:bp34:source-status-available-1'
  )<>'TEST-BP34-SOURCE-AVAILABLE-001' THEN
    RAISE EXCEPTION 'available finance source status was not recorded';
  END IF;
  PERFORM sw_finance.record_finance_source_status(
    'TEST-BP34-SOURCE-AVAILABLE-001','TEST-FINANCE-SOURCE','available',0,
    'test-source-watermark-1','TEST-FINANCE-SOURCE-MONITOR',
    'test:bp34:source-status-available-1','test:bp34:source-status-available-1'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_post,0);
  IF v_result.funding_state<>'funded'
     OR v_result.funding_decision_ref<>'TEST-BP34-FUNDING-001'
     OR v_result.source_watermark<>'test-watermark-1' THEN
    RAISE EXCEPTION 'valid funded post did not resolve as funded: %',row_to_json(v_result);
  END IF;

  -- Source-status observations are immutable and must advance effective time.
  BEGIN
    PERFORM sw_finance.record_finance_source_status(
      'TEST-BP34-SOURCE-RETROGRADE','TEST-FINANCE-SOURCE','unavailable',0,
      'retrograde-watermark','TEST-FINANCE-SOURCE-MONITOR',
      'test:bp34:source-status-retrograde','test:bp34:source-status-retrograde'
    );
    RAISE EXCEPTION 'retrograde finance source status unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='retrograde finance source status unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%must advance effective time%' THEN RAISE; END IF;
  END;

  BEGIN
    UPDATE sw_finance.source_status_event
       SET source_status='unavailable'
     WHERE status_event_ref='TEST-BP34-SOURCE-AVAILABLE-001';
    RAISE EXCEPTION 'append-only source status unexpectedly allowed UPDATE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='append-only source status unexpectedly allowed UPDATE' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-COMMIT-GRANT','TEST-GOVERNOR','TEST-COMMIT-AUTHOR',
    'BUDGET_COMMITMENT','CREATE_BUDGET_COMMITMENT',
    'BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-001',0,
    'TEST-BP34-COMMIT-DECISION','test:bp34:commit-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-COMMIT-DECISION','CREATE_BUDGET_COMMITMENT','approved',
    'TEST-COMMIT-PROPOSER','TEST-COMMIT-AUTHOR','TEST-BP34-COMMIT-GRANT',
    'BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-001',0,
    'Disposable BP34 commitment authority','test:bp34:commit-decision',
    'test:bp34:commit-decision'
  );

  -- The writer serialises against the allocation and rejects overcommit.
  BEGIN
    PERFORM sw_finance.create_commitment(
      'TEST-BP34-COMMITMENT-OVER','TEST-BP34-ALLOCATION-001',
      'police_post','TEST-OTHER-POST',400001,0,
      'TEST-BP34-COMMIT-DECISION','TEST-COMMIT-AUTHOR','test:overcommit'
    );
    RAISE EXCEPTION 'over-capacity commitment unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='over-capacity commitment unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%exceeds available allocation capacity%' THEN RAISE; END IF;
  END;

  IF sw_finance.create_commitment(
    'TEST-BP34-COMMITMENT-EXACT','TEST-BP34-ALLOCATION-001',
    'police_post','TEST-OTHER-POST',400000,0,
    'TEST-BP34-COMMIT-DECISION','TEST-COMMIT-AUTHOR','test:exact-capacity'
  )<>'TEST-BP34-COMMITMENT-EXACT' THEN
    RAISE EXCEPTION 'exact-capacity commitment was not recorded';
  END IF;

  -- Exact replay is idempotent and does not consume capacity twice.
  PERFORM sw_finance.create_commitment(
    'TEST-BP34-COMMITMENT-EXACT','TEST-BP34-ALLOCATION-001',
    'police_post','TEST-OTHER-POST',400000,0,
    'TEST-BP34-COMMIT-DECISION','TEST-COMMIT-AUTHOR','test:exact-capacity'
  );

  IF (SELECT idempotency_key FROM sw_finance.commitment
      WHERE commitment_ref='TEST-BP34-COMMITMENT-EXACT')
      IS DISTINCT FROM 'legacy:commitment:TEST-BP34-COMMITMENT-EXACT' THEN
    RAISE EXCEPTION 'legacy nine-argument commitment writer did not persist its deterministic idempotency key';
  END IF;

  BEGIN
    PERFORM sw_finance.create_commitment(
      'TEST-BP34-COMMITMENT-EXTRA','TEST-BP34-ALLOCATION-001',
      'police_post','TEST-THIRD-POST',1,0,
      'TEST-BP34-COMMIT-DECISION','TEST-COMMIT-AUTHOR','test:overrun-after-exact'
    );
    RAISE EXCEPTION 'commitment beyond exhausted capacity unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='commitment beyond exhausted capacity unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%exceeds available allocation capacity%' THEN RAISE; END IF;
  END;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-RELEASE-GRANT','TEST-GOVERNOR','TEST-RELEASE-AUTHOR',
    'BUDGET_COMMITMENT_RELEASE','RELEASE_BUDGET_COMMITMENT',
    'BUDGET_COMMITMENT','TEST-BP34-COMMITMENT-001',0,
    'TEST-BP34-RELEASE-DECISION','test:bp34:release-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-RELEASE-DECISION','RELEASE_BUDGET_COMMITMENT','approved',
    'TEST-RELEASE-PROPOSER','TEST-RELEASE-AUTHOR','TEST-BP34-RELEASE-GRANT',
    'BUDGET_COMMITMENT','TEST-BP34-COMMITMENT-001',0,
    'Disposable BP34 commitment release authority','test:bp34:release-decision',
    'test:bp34:release-decision'
  );

  -- A release is a separate immutable, authority-checked lifecycle event.
  IF sw_finance.release_commitment(
    'TEST-BP34-RELEASE-EVENT-001','TEST-BP34-COMMITMENT-001',1,
    'TEST-BP34-RELEASE-DECISION','TEST-RELEASE-AUTHOR',
    'test:bp34:release-idempotency','test:bp34:release'
  )<>'TEST-BP34-RELEASE-EVENT-001' THEN
    RAISE EXCEPTION 'commitment release event was not recorded';
  END IF;

  -- Exact replay is idempotent and does not create a second lifecycle event.
  PERFORM sw_finance.release_commitment(
    'TEST-BP34-RELEASE-EVENT-001','TEST-BP34-COMMITMENT-001',1,
    'TEST-BP34-RELEASE-DECISION','TEST-RELEASE-AUTHOR',
    'test:bp34:release-idempotency','test:bp34:release'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_post,1);
  IF v_result.funding_state<>'unfunded' THEN
    RAISE EXCEPTION 'released commitment still incorrectly funds the post';
  END IF;

  -- Released capacity becomes available again at the event's effective tick.
  IF sw_finance.create_commitment(
    'TEST-BP34-COMMITMENT-AFTER-RELEASE','TEST-BP34-ALLOCATION-001',
    'police_post',v_post,100000,1,
    'TEST-BP34-COMMIT-DECISION','TEST-COMMIT-AUTHOR','test:after-release'
  )<>'TEST-BP34-COMMITMENT-AFTER-RELEASE' THEN
    RAISE EXCEPTION 'capacity was not restored after authorised release';
  END IF;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-LIFECYCLE-FUND-GRANT','TEST-GOVERNOR','TEST-LIFECYCLE-FUND-AUTHOR',
    'POLICE_FINANCE_APPROVAL','APPROVE_POLICE_POST_FUNDING',
    'POLICE_POST',v_post,1,'TEST-BP34-GOV-DECISION-001','test:bp34:lifecycle-funding'
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-LIFECYCLE-FUND-DECISION','APPROVE_POLICE_POST_FUNDING','approved',
    'TEST-LIFECYCLE-FUND-PROPOSER','TEST-LIFECYCLE-FUND-AUTHOR',
    'TEST-BP34-LIFECYCLE-FUND-GRANT','POLICE_POST',v_post,1,
    'Independent lifecycle funding authority for temporal commitment acceptance',
    'test:bp34:lifecycle-funding-decision','test:bp34:lifecycle-funding-decision'
  );

  INSERT INTO sw_finance.police_post_funding(
    funding_decision_ref,post_id,budget_version_ref,appropriation_ref,
    allocation_ref,commitment_ref,required_minor_units,authority_decision_ref,
    authority_actor_ref,effective_from_tick,source_watermark,policy_version,
    reason_code,source_domain_ref,source_ref
  ) VALUES (
    'TEST-BP34-FUNDING-AFTER-RELEASE',v_post,'TEST-BP34-BUDGET-V1',
    'TEST-BP34-APPROPRIATION-001','TEST-BP34-ALLOCATION-001',
    'TEST-BP34-COMMITMENT-AFTER-RELEASE',100000,'TEST-BP34-LIFECYCLE-FUND-DECISION',
    'TEST-LIFECYCLE-FUND-AUTHOR',1,'test-watermark-after-release','test-policy-1',
    'VALID_APPROPRIATION_AND_COMMITMENT','TEST-FINANCE-SOURCE','test:bp34:post-funding-after-release'
  );
  SELECT * INTO v_result FROM sw_finance.assess_police_post_funding(v_post,1);
  IF v_result.funding_state<>'funded' THEN
    RAISE EXCEPTION 'replacement commitment did not fund the post at its effective tick';
  END IF;

  IF (SELECT count(*) FROM sw_finance.commitment_event
      WHERE commitment_ref='TEST-BP34-COMMITMENT-001')<>1 THEN
    RAISE EXCEPTION 'release replay created duplicate lifecycle events';
  END IF;

  -- Effective-time appropriation expiry must preserve the historical result.
  SELECT post_id INTO v_expiring_post
  FROM sw_police.authorised_post
  WHERE post_status='vacant' AND post_id<>v_post
  ORDER BY post_id
  LIMIT 1;
  IF v_expiring_post IS NULL THEN
    RAISE EXCEPTION 'fixture requires a second vacant BP05 post for expiry acceptance';
  END IF;

  SELECT post_id INTO v_exception_only_post
  FROM sw_police.authorised_post
  WHERE post_status='vacant'
    AND post_id NOT IN (v_post,v_expiring_post)
  ORDER BY post_id
  LIMIT 1;
  IF v_exception_only_post IS NULL THEN
    RAISE EXCEPTION 'fixture requires a third vacant post to test an exception without a funding source';
  END IF;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXCEPTION-ONLY-GRANT','TEST-GOVERNOR','TEST-EXCEPTION-ONLY-AUTHOR',
    'POLICE_FUNDING_EXCEPTION','AUTHORISE_POLICE_POST_FUNDING_EXCEPTION',
    'POLICE_POST',v_exception_only_post,0,'TEST-BP34-EXCEPTION-ONLY-DECISION',
    'test:bp34:exception-only-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-EXCEPTION-ONLY-DECISION','AUTHORISE_POLICE_POST_FUNDING_EXCEPTION','approved',
    'TEST-EXCEPTION-ONLY-PROPOSER','TEST-EXCEPTION-ONLY-AUTHOR',
    'TEST-BP34-EXCEPTION-ONLY-GRANT','POLICE_POST',v_exception_only_post,0,
    'Disposable exception-only assessment','test:bp34:exception-only-decision',
    'test:bp34:exception-only-decision'
  );

  PERFORM sw_finance.record_funding_exception(
    'TEST-BP34-EXCEPTION-ONLY',v_exception_only_post,0,2,
    'Approved exception pending a separate funding source',
    'TEST-BP34-EXCEPTION-ONLY-DECISION','TEST-EXCEPTION-ONLY-AUTHOR',
    'test:bp34:exception-only-idempotency','test:bp34:exception-only'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_exception_only_post,1);
  IF v_result.funding_state<>'funding_exception'
     OR v_result.funding_decision_ref IS NOT NULL
     OR v_result.exception_ref<>'TEST-BP34-EXCEPTION-ONLY' THEN
    RAISE EXCEPTION 'authorised exception without a funding source was not surfaced distinctly';
  END IF;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXP-GRANT','TEST-GOVERNOR','TEST-EXP-FINANCE-AUTHOR',
    'POLICE_FINANCE_APPROVAL','APPROVE_POLICE_POST_FUNDING',
    'POLICE_POST',v_expiring_post,0,'TEST-BP34-EXP-DECISION','test:bp34:expiry-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-EXP-DECISION','APPROVE_POLICE_POST_FUNDING','approved',
    'TEST-EXP-PROPOSER','TEST-EXP-FINANCE-AUTHOR','TEST-BP34-EXP-GRANT',
    'POLICE_POST',v_expiring_post,0,'Disposable BP34 expiry acceptance authority',
    'test:bp34:expiry-decision','test:bp34:expiry-decision'
  );

  INSERT INTO sw_finance.budget_version(
    budget_version_ref,owner_institution_ref,version_no,currency_ref,
    effective_from_tick,approval_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXP-BUDGET','SWPS-DEP-001',2,'TEST-CURRENCY-REF',
    0,'TEST-BP34-EXP-DECISION','test:bp34:expiry-budget'
  );

  INSERT INTO sw_finance.appropriation(
    appropriation_ref,budget_version_ref,purpose_ref,ceiling_minor_units,
    effective_from_tick,effective_to_tick,authority_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXP-APPROPRIATION','TEST-BP34-EXP-BUDGET','EXPIRING_POLICE_ESTABLISHMENT',
    500000,0,5,'TEST-BP34-EXP-DECISION','test:bp34:expiry-appropriation'
  );

  INSERT INTO sw_finance.allocation(
    allocation_ref,appropriation_ref,cost_centre_ref,allocated_minor_units,
    effective_from_tick,effective_to_tick,authority_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXP-ALLOCATION','TEST-BP34-EXP-APPROPRIATION','SWPS-CMD-EXP',
    300000,0,5,'TEST-BP34-EXP-DECISION','test:bp34:expiry-allocation'
  );

  INSERT INTO sw_finance.commitment(
    commitment_ref,allocation_ref,obligation_kind,obligation_ref,
    amount_minor_units,effective_tick,authority_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXP-COMMITMENT','TEST-BP34-EXP-ALLOCATION','police_post',v_expiring_post,
    100000,0,'TEST-BP34-EXP-DECISION','test:bp34:expiry-commitment'
  );

  INSERT INTO sw_finance.police_post_funding(
    funding_decision_ref,post_id,budget_version_ref,appropriation_ref,
    allocation_ref,commitment_ref,required_minor_units,authority_decision_ref,
    authority_actor_ref,effective_from_tick,source_watermark,policy_version,
    reason_code,source_domain_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXP-FUNDING',v_expiring_post,'TEST-BP34-EXP-BUDGET',
    'TEST-BP34-EXP-APPROPRIATION','TEST-BP34-EXP-ALLOCATION',
    'TEST-BP34-EXP-COMMITMENT',100000,'TEST-BP34-EXP-DECISION',
    'TEST-EXP-FINANCE-AUTHOR',0,'test-expiry-watermark','test-policy-1',
    'TIME_BOUNDED_APPROPRIATION','TEST-FINANCE-SOURCE-EXP','test:bp34:expiry-funding'
  );

  PERFORM sw_finance.record_finance_source_status(
    'TEST-BP34-EXP-SOURCE-AVAILABLE-001','TEST-FINANCE-SOURCE-EXP','available',0,
    'test-exp-source-watermark-1','TEST-FINANCE-SOURCE-MONITOR',
    'test:bp34:exp-source-status-available-1','test:bp34:exp-source-status-available-1'
  );

  -- Expenditure recognition is authority-checked, idempotent and shares
  -- the allocation capacity lock with commitment creation.
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXPENDITURE-GRANT','TEST-GOVERNOR','TEST-EXPENDITURE-AUTHOR',
    'BUDGET_EXPENDITURE','RECORD_BUDGET_EXPENDITURE',
    'BUDGET_ALLOCATION','TEST-BP34-EXP-ALLOCATION',0,
    'TEST-BP34-EXPENDITURE-DECISION','test:bp34:expenditure-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-EXPENDITURE-DECISION','RECORD_BUDGET_EXPENDITURE','approved',
    'TEST-EXPENDITURE-PROPOSER','TEST-EXPENDITURE-AUTHOR',
    'TEST-BP34-EXPENDITURE-GRANT','BUDGET_ALLOCATION','TEST-BP34-EXP-ALLOCATION',0,
    'Disposable BP34 expenditure recognition authority','test:bp34:expenditure-decision',
    'test:bp34:expenditure-decision'
  );

  IF sw_finance.record_expenditure(
    'TEST-BP34-EXPENDITURE-001','TEST-BP34-EXP-ALLOCATION',
    'TEST-BP34-SOURCE-TXN-001',200000,0,
    'TEST-BP34-EXPENDITURE-DECISION','TEST-EXPENDITURE-AUTHOR',
    'test:bp34:expenditure-idempotency','test:bp34:expenditure'
  )<>'TEST-BP34-EXPENDITURE-001' THEN
    RAISE EXCEPTION 'authorised expenditure was not recognised';
  END IF;

  PERFORM sw_finance.record_expenditure(
    'TEST-BP34-EXPENDITURE-001','TEST-BP34-EXP-ALLOCATION',
    'TEST-BP34-SOURCE-TXN-001',200000,0,
    'TEST-BP34-EXPENDITURE-DECISION','TEST-EXPENDITURE-AUTHOR',
    'test:bp34:expenditure-idempotency','test:bp34:expenditure'
  );

  BEGIN
    PERFORM sw_finance.record_expenditure(
      'TEST-BP34-EXPENDITURE-OVER','TEST-BP34-EXP-ALLOCATION',
      'TEST-BP34-SOURCE-TXN-OVER',1,0,
      'TEST-BP34-EXPENDITURE-DECISION','TEST-EXPENDITURE-AUTHOR',
      'test:bp34:expenditure-over-idempotency','test:bp34:expenditure-over'
    );
    RAISE EXCEPTION 'expenditure beyond available allocation unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='expenditure beyond available allocation unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%exceeds available allocation capacity%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_expenditure(
      'TEST-BP34-EXPENDITURE-UNAUTH','TEST-BP34-EXP-ALLOCATION',
      'TEST-BP34-SOURCE-TXN-UNAUTH',1,0,
      'TEST-BP34-EXP-DECISION','TEST-EXP-FINANCE-AUTHOR',
      'test:bp34:expenditure-unauth-idempotency','test:bp34:expenditure-unauth'
    );
    RAISE EXCEPTION 'unauthorised expenditure unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unauthorised expenditure unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%does not permit this budget expenditure%' THEN RAISE; END IF;
  END;

  -- A partial reversal is a separate BP30-authorised immutable event.
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-REVERSAL-GRANT','TEST-GOVERNOR','TEST-REVERSAL-AUTHOR',
    'BUDGET_EXPENDITURE_REVERSAL','REVERSE_BUDGET_EXPENDITURE',
    'BUDGET_ALLOCATION','TEST-BP34-EXP-ALLOCATION',0,
    'TEST-BP34-REVERSAL-DECISION','test:bp34:reversal-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-REVERSAL-DECISION','REVERSE_BUDGET_EXPENDITURE','approved',
    'TEST-REVERSAL-PROPOSER','TEST-REVERSAL-AUTHOR',
    'TEST-BP34-REVERSAL-GRANT','BUDGET_ALLOCATION','TEST-BP34-EXP-ALLOCATION',0,
    'Disposable BP34 expenditure reversal authority','test:bp34:reversal-decision',
    'test:bp34:reversal-decision'
  );

  -- Capacity is still exhausted before the reversal's effective tick.
  BEGIN
    PERFORM sw_finance.record_expenditure(
      'TEST-BP34-EXPENDITURE-BEFORE-REVERSAL','TEST-BP34-EXP-ALLOCATION',
      'TEST-BP34-SOURCE-TXN-BEFORE-REVERSAL',1,2,
      'TEST-BP34-EXPENDITURE-DECISION','TEST-EXPENDITURE-AUTHOR',
      'test:bp34:expenditure-before-reversal','test:bp34:expenditure-before-reversal'
    );
    RAISE EXCEPTION 'capacity was released before the reversal effective tick';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='capacity was released before the reversal effective tick' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%exceeds available allocation capacity%' THEN RAISE; END IF;
  END;

  IF sw_finance.record_expenditure_reversal(
    'TEST-BP34-REVERSAL-001','TEST-BP34-EXPENDITURE-001',50000,3,
    'TEST-BP34-REVERSAL-DECISION','TEST-REVERSAL-AUTHOR',
    'Correct duplicate portion of recognised expenditure','test-reversal-watermark-1',
    'test:bp34:reversal-idempotency','test:bp34:reversal'
  )<>'TEST-BP34-REVERSAL-001' THEN
    RAISE EXCEPTION 'authorised expenditure reversal was not recorded';
  END IF;

  PERFORM sw_finance.record_expenditure_reversal(
    'TEST-BP34-REVERSAL-001','TEST-BP34-EXPENDITURE-001',50000,3,
    'TEST-BP34-REVERSAL-DECISION','TEST-REVERSAL-AUTHOR',
    'Correct duplicate portion of recognised expenditure','test-reversal-watermark-1',
    'test:bp34:reversal-idempotency','test:bp34:reversal'
  );

  IF (SELECT amount_minor_units FROM sw_finance.expenditure
      WHERE expenditure_ref='TEST-BP34-EXPENDITURE-001')<>200000
     OR (SELECT count(*) FROM sw_finance.expenditure_reversal_event
         WHERE expenditure_ref='TEST-BP34-EXPENDITURE-001')<>1 THEN
    RAISE EXCEPTION 'reversal changed the original expenditure or duplicated its event';
  END IF;

  -- Effective-time accounting preserves the original balance at tick 2 and
  -- releases 50,000 units only from tick 3 onward.
  BEGIN
    PERFORM sw_finance.record_expenditure_reversal(
      'TEST-BP34-REVERSAL-UNAUTH','TEST-BP34-EXPENDITURE-001',1,3,
      'TEST-BP34-EXPENDITURE-DECISION','TEST-EXPENDITURE-AUTHOR',
      'Unauthorised reversal','test-reversal-watermark-unauth',
      'test:bp34:reversal-unauth','test:bp34:reversal-unauth'
    );
    RAISE EXCEPTION 'unauthorised expenditure reversal unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unauthorised expenditure reversal unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%does not permit this expenditure reversal%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_expenditure_reversal(
      'TEST-BP34-REVERSAL-OVER','TEST-BP34-EXPENDITURE-001',150001,4,
      'TEST-BP34-REVERSAL-DECISION','TEST-REVERSAL-AUTHOR',
      'Over-reversal rejection','test-reversal-watermark-over',
      'test:bp34:reversal-over','test:bp34:reversal-over'
    );
    RAISE EXCEPTION 'cumulative expenditure reversal beyond original was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='cumulative expenditure reversal beyond original was accepted' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%cumulative expenditure reversals exceed the original%' THEN RAISE; END IF;
  END;

  BEGIN
    UPDATE sw_finance.expenditure_reversal_event
       SET reversed_amount_minor_units=1
     WHERE reversal_event_ref='TEST-BP34-REVERSAL-001';
    RAISE EXCEPTION 'append-only expenditure reversal unexpectedly allowed UPDATE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='append-only expenditure reversal unexpectedly allowed UPDATE' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;

  IF sw_finance.record_expenditure(
    'TEST-BP34-EXPENDITURE-AFTER-REVERSAL','TEST-BP34-EXP-ALLOCATION',
    'TEST-BP34-SOURCE-TXN-AFTER-REVERSAL',50000,3,
    'TEST-BP34-EXPENDITURE-DECISION','TEST-EXPENDITURE-AUTHOR',
    'test:bp34:expenditure-after-reversal','test:bp34:expenditure-after-reversal'
  )<>'TEST-BP34-EXPENDITURE-AFTER-REVERSAL' THEN
    RAISE EXCEPTION 'reversal did not restore allocation capacity at its effective tick';
  END IF;

  BEGIN
    UPDATE sw_finance.expenditure
       SET amount_minor_units=1
     WHERE expenditure_ref='TEST-BP34-EXPENDITURE-001';
    RAISE EXCEPTION 'append-only expenditure unexpectedly allowed UPDATE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='append-only expenditure unexpectedly allowed UPDATE' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,4);
  IF v_result.funding_state<>'funded' THEN
    RAISE EXCEPTION 'post should be funded immediately before appropriation expiry';
  END IF;

  -- Finance source outage/degradation is effective-time aware and fails closed.
  PERFORM sw_finance.record_finance_source_status(
    'TEST-BP34-EXP-SOURCE-UNAVAILABLE-002','TEST-FINANCE-SOURCE-EXP','unavailable',2,
    'test-exp-source-watermark-2','TEST-FINANCE-SOURCE-MONITOR',
    'test:bp34:exp-source-status-unavailable-2','test:bp34:exp-source-status-unavailable-2'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,2);
  IF v_result.funding_state<>'funding_pending'
     OR v_result.reason_code<>'FINANCE_SOURCE_UNAVAILABLE'
     OR v_result.source_status<>'unavailable' THEN
    RAISE EXCEPTION 'unavailable finance source did not fail closed with an explicit reason';
  END IF;

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,1);
  IF v_result.funding_state<>'funded'
     OR v_result.source_status<>'available' THEN
    RAISE EXCEPTION 'historical query did not retain the pre-outage available state';
  END IF;

  PERFORM sw_finance.record_finance_source_status(
    'TEST-BP34-EXP-SOURCE-DEGRADED-003','TEST-FINANCE-SOURCE-EXP','degraded',3,
    'test-exp-source-watermark-3','TEST-FINANCE-SOURCE-MONITOR',
    'test:bp34:exp-source-status-degraded-3','test:bp34:exp-source-status-degraded-3'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,3);
  IF v_result.funding_state<>'funding_pending'
     OR v_result.reason_code<>'FINANCE_SOURCE_DEGRADED'
     OR v_result.source_status<>'degraded' THEN
    RAISE EXCEPTION 'degraded finance source did not fail closed with an explicit reason';
  END IF;

  PERFORM sw_finance.record_finance_source_status(
    'TEST-BP34-EXP-SOURCE-AVAILABLE-004','TEST-FINANCE-SOURCE-EXP','available',4,
    'test-exp-source-watermark-4','TEST-FINANCE-SOURCE-MONITOR',
    'test:bp34:exp-source-status-available-4','test:bp34:exp-source-status-available-4'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,4);
  IF v_result.funding_state<>'funded'
     OR v_result.source_status<>'available'
     OR v_result.source_status_watermark<>'test-exp-source-watermark-4' THEN
    RAISE EXCEPTION 'available finance source recovery did not restore funded assessment';
  END IF;

  -- Recovery does not rewrite the outage interval in historical queries.
  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,2);
  IF v_result.funding_state<>'funding_pending'
     OR v_result.source_status<>'unavailable' THEN
    RAISE EXCEPTION 'later source recovery rewrote the historical outage interval';
  END IF;

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,5);
  IF v_result.funding_state<>'unfunded' THEN
    RAISE EXCEPTION 'expired appropriation incorrectly funds post at its exclusive end tick';
  END IF;

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,4);
  IF v_result.funding_state<>'funded'
     OR v_result.source_watermark<>'test-expiry-watermark' THEN
    RAISE EXCEPTION 'historical pre-expiry assessment did not preserve original funding evidence';
  END IF;


  -- Frozen posts suspend funding; abolition terminates the funded-post state.
  UPDATE sw_police.authorised_post
     SET post_status='frozen'
   WHERE post_id=v_post;
  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_post,0);
  IF v_result.funding_state<>'funding_suspended' THEN
    RAISE EXCEPTION 'frozen post did not resolve to funding_suspended';
  END IF;

  UPDATE sw_police.authorised_post
     SET post_status='abolished'
   WHERE post_id=v_post;
  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_post,0);
  IF v_result.funding_state<>'unfunded' THEN
    RAISE EXCEPTION 'abolished post did not resolve to unfunded';
  END IF;

  UPDATE sw_police.authorised_post
     SET post_status='vacant'
   WHERE post_id=v_post;


  -- BP30 grant suspension, reactivation and revocation must affect the resolver
  -- at their effective ticks, and suspended authority must fail closed.
  -- Exercise grant lifecycle on a dedicated authority record. The funding
  -- decision above remains independent so later balance tests retain valid authority.
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-AUTH-LIFECYCLE-GRANT','TEST-GOVERNOR','TEST-AUTH-LIFECYCLE-ACTOR',
    'POLICE_FINANCE_APPROVAL','APPROVE_POLICE_POST_FUNDING',
    'POLICE_POST',v_post,1,'TEST-BP34-AUTH-LIFECYCLE-DECISION','test:bp34:authority-lifecycle'
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-AUTH-LIFECYCLE-DECISION','APPROVE_POLICE_POST_FUNDING','approved',
    'TEST-AUTH-LIFECYCLE-PROPOSER','TEST-AUTH-LIFECYCLE-ACTOR',
    'TEST-BP34-AUTH-LIFECYCLE-GRANT','POLICE_POST',v_post,1,
    'Dedicated disposable BP30 grant lifecycle test',
    'test:bp34:authority-lifecycle-decision','test:bp34:authority-lifecycle-decision'
  );

  INSERT INTO sw_governance.authority_grant_event(
    authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    'TEST-BP34-AUTH-LIFECYCLE-GRANT','suspended',2,'TEST-GOVERNOR','TEST-BP30-SUSPEND-AUTH',
    'Disposable BP34 authority suspension test','test:bp34:authority-suspended'
  );

  IF sw_governance.decision_authorises(
    'TEST-BP34-AUTH-LIFECYCLE-DECISION','TEST-AUTH-LIFECYCLE-ACTOR',
    'APPROVE_POLICE_POST_FUNDING','POLICE_POST',v_post,2
  ) THEN
    RAISE EXCEPTION 'suspended BP30 grant still authorised funding at its effective tick';
  END IF;

  INSERT INTO sw_governance.authority_grant_event(
    authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    'TEST-BP34-AUTH-LIFECYCLE-GRANT','reactivated',3,'TEST-GOVERNOR','TEST-BP30-REACTIVATE-AUTH',
    'Disposable BP34 authority reactivation test','test:bp34:authority-reactivated'
  );

  IF NOT sw_governance.decision_authorises(
    'TEST-BP34-AUTH-LIFECYCLE-DECISION','TEST-AUTH-LIFECYCLE-ACTOR',
    'APPROVE_POLICE_POST_FUNDING','POLICE_POST',v_post,3
  ) THEN
    RAISE EXCEPTION 'reactivated BP30 grant did not restore decision authority';
  END IF;

  INSERT INTO sw_governance.authority_grant_event(
    authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    'TEST-BP34-AUTH-LIFECYCLE-GRANT','revoked',4,'TEST-GOVERNOR','TEST-BP30-REVOKE-AUTH',
    'Disposable BP34 authority revocation test','test:bp34:authority-revoked'
  );

  IF sw_governance.decision_authorises(
    'TEST-BP34-AUTH-LIFECYCLE-DECISION','TEST-AUTH-LIFECYCLE-ACTOR',
    'APPROVE_POLICE_POST_FUNDING','POLICE_POST',v_post,4
  ) THEN
    RAISE EXCEPTION 'revoked BP30 grant still authorised funding at its effective tick';
  END IF;

  -- A time-limited, separately authorised funding exception is visible as an
  -- exception state, never as funded; its exclusive end tick closes it.
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-EXCEPTION-GRANT','TEST-GOVERNOR','TEST-EXCEPTION-AUTHOR',
    'POLICE_FUNDING_EXCEPTION','AUTHORISE_POLICE_POST_FUNDING_EXCEPTION',
    'POLICE_POST',v_post,5,'TEST-BP34-EXCEPTION-DECISION','test:bp34:exception-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-EXCEPTION-DECISION','AUTHORISE_POLICE_POST_FUNDING_EXCEPTION','approved',
    'TEST-EXCEPTION-PROPOSER','TEST-EXCEPTION-AUTHOR','TEST-BP34-EXCEPTION-GRANT',
    'POLICE_POST',v_post,5,'Disposable time-limited funding exception authority',
    'test:bp34:exception-decision','test:bp34:exception-decision'
  );

  IF sw_finance.record_funding_exception(
    'TEST-BP34-EXCEPTION-001',v_post,5,7,
    'Temporary approved funding variance; does not waive appropriation controls',
    'TEST-BP34-EXCEPTION-DECISION','TEST-EXCEPTION-AUTHOR',
    'test:bp34:exception-idempotency','test:bp34:exception'
  )<>'TEST-BP34-EXCEPTION-001' THEN
    RAISE EXCEPTION 'authorised funding exception was not recorded';
  END IF;

  -- Exact replay returns the original exception without duplicating it.
  PERFORM sw_finance.record_funding_exception(
    'TEST-BP34-EXCEPTION-001',v_post,5,7,
    'Temporary approved funding variance; does not waive appropriation controls',
    'TEST-BP34-EXCEPTION-DECISION','TEST-EXCEPTION-AUTHOR',
    'test:bp34:exception-idempotency','test:bp34:exception'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_post,5);
  IF v_result.funding_state<>'funding_exception'
     OR v_result.exception_ref<>'TEST-BP34-EXCEPTION-001'
     OR v_result.exception_reason NOT LIKE 'Temporary approved funding variance%' THEN
    RAISE EXCEPTION 'active authorised funding exception was not exposed distinctly';
  END IF;

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_post,7);
  IF v_result.funding_state<>'funded'
     OR v_result.exception_ref IS NOT NULL THEN
    RAISE EXCEPTION 'expired funding exception did not close and restore the independently authorised funded state: %',row_to_json(v_result);
  END IF;

  BEGIN
    PERFORM sw_finance.record_funding_exception(
      'TEST-BP34-UNAUTH-EXCEPTION',v_post,8,10,
      'Unauthorised attempt','TEST-BP34-GOV-DECISION-001',
      'TEST-FINANCE-AUTHOR','test:bp34:unauthorised-exception',
      'test:bp34:unauthorised-exception'
    );
    RAISE EXCEPTION 'unauthorised funding exception unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unauthorised funding exception unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%does not permit this funding exception%' THEN RAISE; END IF;
  END;

  BEGIN
    UPDATE sw_finance.funding_exception
       SET exception_reason='tampered'
     WHERE exception_ref='TEST-BP34-EXCEPTION-001';
    RAISE EXCEPTION 'append-only funding exception unexpectedly allowed UPDATE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='append-only funding exception unexpectedly allowed UPDATE' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;

  -- A funding record with a decision actor other than the authorised approver
  -- must fail closed as pending, never funded.
  INSERT INTO sw_finance.police_post_funding(
    funding_decision_ref,post_id,budget_version_ref,appropriation_ref,
    allocation_ref,commitment_ref,required_minor_units,authority_decision_ref,
    authority_actor_ref,effective_from_tick,source_watermark,policy_version,
    reason_code,source_domain_ref,source_ref
  ) VALUES (
    'TEST-BP34-UNAUTH-FUNDING',v_expiring_post,'TEST-BP34-EXP-BUDGET',
    'TEST-BP34-EXP-APPROPRIATION','TEST-BP34-EXP-ALLOCATION',
    'TEST-BP34-EXP-COMMITMENT',100000,'TEST-BP34-EXP-DECISION',
    'TEST-UNAUTHORISED-ACTOR',6,'test-unauthorised-watermark','test-policy-1',
    'UNAUTHORISED_APPROVER','TEST-FINANCE-SOURCE-EXP','test:bp34:unauthorised-funding'
  );

  PERFORM sw_finance.record_finance_source_status(
    'TEST-BP34-EXP-SOURCE-AVAILABLE-006','TEST-FINANCE-SOURCE-EXP','available',6,
    'test-exp-source-watermark-6','TEST-FINANCE-SOURCE-MONITOR',
    'test:bp34:exp-source-status-available-6','test:bp34:exp-source-status-available-6'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,6);
  IF v_result.funding_state<>'funding_pending'
     OR v_result.reason_code<>'UNAUTHORISED_APPROVER' THEN
    RAISE EXCEPTION 'unauthorised funding decision did not fail closed as pending';
  END IF;

  -- Missing source-health evidence is distinct from an unavailable source.
  INSERT INTO sw_finance.police_post_funding(
    funding_decision_ref,post_id,budget_version_ref,appropriation_ref,
    allocation_ref,commitment_ref,required_minor_units,authority_decision_ref,
    authority_actor_ref,effective_from_tick,source_watermark,policy_version,
    reason_code,source_domain_ref,source_ref
  ) VALUES (
    'TEST-BP34-MISSING-STATUS',v_expiring_post,'TEST-BP34-EXP-BUDGET',
    'TEST-BP34-EXP-APPROPRIATION','TEST-BP34-EXP-ALLOCATION',
    'TEST-BP34-EXP-COMMITMENT',100000,'TEST-BP34-EXP-DECISION',
    'TEST-EXP-FINANCE-AUTHOR',7,'test-no-status-watermark','test-policy-1',
    'MISSING_SOURCE_STATUS','TEST-UNKNOWN-FINANCE-SOURCE','test:bp34:missing-source-status'
  );

  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding(v_expiring_post,7);
  IF v_result.funding_state<>'funding_pending'
     OR v_result.reason_code<>'FINANCE_SOURCE_STATUS_MISSING'
     OR v_result.source_status IS NOT NULL THEN
    RAISE EXCEPTION 'missing source-health evidence did not fail closed distinctly';
  END IF;

  -- Missing source record must resolve to pending, never funded.
  SELECT * INTO v_result
  FROM sw_finance.assess_police_post_funding('NONEXISTENT-POST',0);
  IF v_result.funding_state<>'funding_pending'
     OR v_result.reason_code<>'FUNDING_SOURCE_MISSING' THEN
    RAISE EXCEPTION 'missing funding source was not safely classified as pending';
  END IF;

  -- The funding decision cannot outlive the underlying appropriation.
  BEGIN
    UPDATE sw_finance.appropriation
      SET effective_to_tick=1
      WHERE appropriation_ref='TEST-BP34-APPROPRIATION-001';
    RAISE EXCEPTION 'append-only appropriation unexpectedly allowed UPDATE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='append-only appropriation unexpectedly allowed UPDATE' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
END
$test$;

-- Run the read-only STABLE assessment in its own SQL statement so it receives
-- a fresh statement snapshot after the authority-event writes above.
-- Use top-level SQL statements (not a DO block) so STABLE readers
-- receive a fresh statement snapshot after the preceding authority-event writes.
CREATE TEMP TABLE bp34_suspended_authority_guard (
  authorised boolean CHECK (authorised=false)
) ON COMMIT DROP;
INSERT INTO bp34_suspended_authority_guard(authorised)
SELECT sw_governance.decision_authorises(
  'TEST-BP34-AUTH-LIFECYCLE-DECISION','TEST-AUTH-LIFECYCLE-ACTOR',
  'APPROVE_POLICE_POST_FUNDING','POLICE_POST',post_id,2
)
FROM bp34_test_post;

-- Partial reduction and settlement preserve the remaining commitment balance
-- at each historical simulation tick; every event is authority checked and immutable.
DO $lifecycle$
DECLARE v text; v_post text; v_result record;
BEGIN
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES
   ('TEST-BP34-REDUCE-GRANT','TEST-GOVERNOR','TEST-REDUCE-AUTHOR',
    'BUDGET_COMMITMENT_REDUCTION','REDUCE_BUDGET_COMMITMENT',
    'BUDGET_COMMITMENT','TEST-BP34-COMMITMENT-AFTER-RELEASE',0,'TEST-ROOT','test:bp34:lifecycle'),
   ('TEST-BP34-SETTLE-GRANT','TEST-GOVERNOR','TEST-SETTLE-AUTHOR',
    'BUDGET_COMMITMENT_SETTLEMENT','SETTLE_BUDGET_COMMITMENT',
    'BUDGET_COMMITMENT','TEST-BP34-COMMITMENT-AFTER-RELEASE',0,'TEST-ROOT','test:bp34:lifecycle'),
   ('TEST-BP34-CANCEL-GRANT','TEST-GOVERNOR','TEST-CANCEL-AUTHOR',
    'BUDGET_COMMITMENT_CANCELLATION','CANCEL_BUDGET_COMMITMENT',
    'BUDGET_COMMITMENT','TEST-BP34-COMMITMENT-AFTER-RELEASE',0,'TEST-ROOT','test:bp34:lifecycle');

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,authority_grant_id,
    scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES
   ('TEST-BP34-REDUCE-DECISION','REDUCE_BUDGET_COMMITMENT','approved','TEST-PROP',
    'TEST-REDUCE-AUTHOR','TEST-BP34-REDUCE-GRANT','BUDGET_COMMITMENT',
    'TEST-BP34-COMMITMENT-AFTER-RELEASE',2,'test','test:bp34:lifecycle','test:bp34:reduce-decision'),
   ('TEST-BP34-SETTLE-DECISION','SETTLE_BUDGET_COMMITMENT','approved','TEST-PROP',
    'TEST-SETTLE-AUTHOR','TEST-BP34-SETTLE-GRANT','BUDGET_COMMITMENT',
    'TEST-BP34-COMMITMENT-AFTER-RELEASE',3,'test','test:bp34:lifecycle','test:bp34:settle-decision'),
   ('TEST-BP34-CANCEL-DECISION','CANCEL_BUDGET_COMMITMENT','approved','TEST-PROP',
    'TEST-CANCEL-AUTHOR','TEST-BP34-CANCEL-GRANT','BUDGET_COMMITMENT',
    'TEST-BP34-COMMITMENT-AFTER-RELEASE',4,'test','test:bp34:lifecycle','test:bp34:cancel-decision');

  IF sw_finance.commitment_outstanding_amount('TEST-BP34-COMMITMENT-AFTER-RELEASE',1)<>100000 THEN
    RAISE EXCEPTION 'opening commitment balance is incorrect';
  END IF;
  v:=sw_finance.record_commitment_lifecycle_event(
    'TEST-BP34-REDUCE-EVENT','TEST-BP34-COMMITMENT-AFTER-RELEASE','REDUCED',40000,2,
    'TEST-BP34-REDUCE-DECISION','TEST-REDUCE-AUTHOR',
    'test:bp34:reduce-event','test:bp34:reduce'
  );
  IF v<>'TEST-BP34-REDUCE-EVENT' THEN RAISE EXCEPTION 'partial reduction was not recorded'; END IF;
  PERFORM sw_finance.record_commitment_lifecycle_event(
    'TEST-BP34-REDUCE-EVENT','TEST-BP34-COMMITMENT-AFTER-RELEASE','REDUCED',40000,2,
    'TEST-BP34-REDUCE-DECISION','TEST-REDUCE-AUTHOR',
    'test:bp34:reduce-event','test:bp34:reduce'
  );
  IF sw_finance.commitment_outstanding_amount('TEST-BP34-COMMITMENT-AFTER-RELEASE',1)<>100000
     OR sw_finance.commitment_outstanding_amount('TEST-BP34-COMMITMENT-AFTER-RELEASE',2)<>60000 THEN
    RAISE EXCEPTION 'partial reduction corrupted historical or current balance';
  END IF;
  SELECT post_id INTO v_post FROM sw_finance.police_post_funding
   WHERE funding_decision_ref='TEST-BP34-FUNDING-AFTER-RELEASE';
  IF NOT sw_governance.decision_authorises(
    'TEST-BP34-LIFECYCLE-FUND-DECISION','TEST-LIFECYCLE-FUND-AUTHOR',
    'APPROVE_POLICE_POST_FUNDING','POLICE_POST',v_post,2
  ) THEN RAISE EXCEPTION 'independent lifecycle funding authority did not remain effective'; END IF;
  SELECT * INTO v_result FROM sw_finance.assess_police_post_funding(v_post,2);
  IF v_result.funding_state<>'unfunded'
     OR v_result.reason_code<>'COMMITMENT_BALANCE_INSUFFICIENT' THEN
    RAISE EXCEPTION 'partial reduction assessment mismatch: state=%, reason=%, remaining=%, required=%, source=%', v_result.funding_state, v_result.reason_code, sw_finance.commitment_outstanding_amount('TEST-BP34-COMMITMENT-AFTER-RELEASE',2), 100000, v_result.source_status;
  END IF;

  v:=sw_finance.record_commitment_lifecycle_event(
    'TEST-BP34-SETTLE-EVENT','TEST-BP34-COMMITMENT-AFTER-RELEASE','SETTLED',30000,3,
    'TEST-BP34-SETTLE-DECISION','TEST-SETTLE-AUTHOR',
    'test:bp34:settle-event','test:bp34:settle'
  );
  IF v<>'TEST-BP34-SETTLE-EVENT' THEN RAISE EXCEPTION 'settlement was not recorded'; END IF;
  IF sw_finance.commitment_outstanding_amount('TEST-BP34-COMMITMENT-AFTER-RELEASE',2)<>60000
     OR sw_finance.commitment_outstanding_amount('TEST-BP34-COMMITMENT-AFTER-RELEASE',3)<>30000 THEN
    RAISE EXCEPTION 'settlement did not release capacity at its effective tick';
  END IF;
  SELECT * INTO v_result FROM sw_finance.assess_police_post_funding(v_post,3);
  IF v_result.funding_state<>'unfunded'
     OR v_result.reason_code<>'COMMITMENT_BALANCE_INSUFFICIENT' THEN
    RAISE EXCEPTION 'partial settlement did not preserve the remaining funding shortfall';
  END IF;

  BEGIN
    PERFORM sw_finance.record_commitment_lifecycle_event(
      'TEST-BP34-OVERRELEASE','TEST-BP34-COMMITMENT-AFTER-RELEASE','SETTLED',40000,4,
      'TEST-BP34-SETTLE-DECISION','TEST-SETTLE-AUTHOR',
      'test:bp34:overrelease','test:bp34:overrelease'
    );
    RAISE EXCEPTION 'over-release of commitment succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='over-release of commitment succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%exceeds outstanding obligation%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_commitment_lifecycle_event(
      'TEST-BP34-UNAUTH-REDUCE','TEST-BP34-COMMITMENT-AFTER-RELEASE','REDUCED',1000,4,
      'TEST-BP34-SETTLE-DECISION','TEST-SETTLE-AUTHOR',
      'test:bp34:unauth-reduce','test:bp34:unauth-reduce'
    );
    RAISE EXCEPTION 'unauthorised commitment reduction succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unauthorised commitment reduction succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%does not permit%' THEN RAISE; END IF;
  END;

  IF sw_finance.record_commitment_lifecycle_event(
    'TEST-BP34-CANCEL-EVENT','TEST-BP34-COMMITMENT-AFTER-RELEASE','CANCELLED',30000,4,
    'TEST-BP34-CANCEL-DECISION','TEST-CANCEL-AUTHOR',
    'test:bp34:cancel-event','test:bp34:cancel'
  )<>'TEST-BP34-CANCEL-EVENT' THEN
    RAISE EXCEPTION 'cancellation event was not recorded';
  END IF;
  IF sw_finance.commitment_outstanding_amount('TEST-BP34-COMMITMENT-AFTER-RELEASE',3)<>30000
     OR sw_finance.commitment_outstanding_amount('TEST-BP34-COMMITMENT-AFTER-RELEASE',4)<>0 THEN
    RAISE EXCEPTION 'cancellation did not release only the remaining balance at its effective tick';
  END IF;
  SELECT * INTO v_result FROM sw_finance.assess_police_post_funding(v_post,4);
  IF v_result.funding_state<>'unfunded'
     OR v_result.reason_code<>'COMMITMENT_RELEASED' THEN
    RAISE EXCEPTION 'full cancellation did not close the funded-post commitment at its effective tick';
  END IF;

  BEGIN
    UPDATE sw_finance.commitment_event SET released_amount_minor_units=1
     WHERE commitment_event_ref='TEST-BP34-REDUCE-EVENT';
    RAISE EXCEPTION 'commitment lifecycle event allowed mutation';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='commitment lifecycle event allowed mutation' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
END
$lifecycle$;


-- Future-dated commitment events may be recorded before earlier-effective events.
-- Historical balances must remain effective-time correct and cumulative releases
-- must never exceed the original obligation, regardless of insertion order.
DO $future_chronology$
DECLARE
  v_commitment text := 'TEST-BP34-CHRONO-COMMITMENT';
  v_balance bigint;
BEGIN
  IF sw_finance.create_commitment(
    v_commitment,'TEST-BP34-ALLOCATION-001',
    'police_post','TEST-BP34-CHRONO-POST',50000,4,
    'TEST-BP34-COMMIT-DECISION','TEST-COMMIT-AUTHOR',
    'test:bp34:chronology-commitment'
  )<>v_commitment THEN
    RAISE EXCEPTION 'chronology commitment was not created';
  END IF;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-CHRONO-GRANT','TEST-GOVERNOR','TEST-CHRONO-AUTHOR',
    'BUDGET_COMMITMENT_SETTLEMENT','SETTLE_BUDGET_COMMITMENT',
    'BUDGET_COMMITMENT',v_commitment,0,'TEST-BP34-CHRONO-DECISION',
    'test:bp34:chronology-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-CHRONO-DECISION','SETTLE_BUDGET_COMMITMENT','approved',
    'TEST-CHRONO-PROPOSER','TEST-CHRONO-AUTHOR','TEST-BP34-CHRONO-GRANT',
    'BUDGET_COMMITMENT',v_commitment,0,
    'Disposable future-effective commitment chronology acceptance',
    'test:bp34:chronology-decision','test:bp34:chronology-decision'
  );

  -- Record a later-effective settlement first.
  PERFORM sw_finance.record_commitment_lifecycle_event(
    'TEST-BP34-CHRONO-FUTURE-EVENT',v_commitment,'SETTLED',30000,8,
    'TEST-BP34-CHRONO-DECISION','TEST-CHRONO-AUTHOR',
    'test:bp34:chrono-future-event','test:bp34:chrono-future'
  );

  -- A subsequently recorded earlier-effective settlement must fit the
  -- outstanding balance at every affected tick, including the future event.
  PERFORM sw_finance.record_commitment_lifecycle_event(
    'TEST-BP34-CHRONO-EARLIER-EVENT',v_commitment,'SETTLED',20000,6,
    'TEST-BP34-CHRONO-DECISION','TEST-CHRONO-AUTHOR',
    'test:bp34:chrono-earlier-event','test:bp34:chrono-earlier'
  );

  IF sw_finance.commitment_outstanding_amount(v_commitment,5)<>50000
     OR sw_finance.commitment_outstanding_amount(v_commitment,6)<>30000
     OR sw_finance.commitment_outstanding_amount(v_commitment,7)<>30000
     OR sw_finance.commitment_outstanding_amount(v_commitment,8)<>0 THEN
    RAISE EXCEPTION 'future-effective settlement chronology produced incorrect historical balances';
  END IF;

  -- Inserting another earlier-effective event would make the already-recorded
  -- tick-8 cumulative release exceed the original 50,000-unit obligation.
  BEGIN
    PERFORM sw_finance.record_commitment_lifecycle_event(
      'TEST-BP34-CHRONO-OVERRELEASE',v_commitment,'SETTLED',1,7,
      'TEST-BP34-CHRONO-DECISION','TEST-CHRONO-AUTHOR',
      'test:bp34:chrono-overrelease','test:bp34:chrono-overrelease'
    );
    RAISE EXCEPTION 'out-of-order event caused cumulative future over-release but was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='out-of-order event caused cumulative future over-release but was accepted' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%would release more than the original obligation%' THEN RAISE; END IF;
  END;

  IF (SELECT count(*) FROM sw_finance.commitment_event
      WHERE commitment_ref=v_commitment)<>2 THEN
    RAISE EXCEPTION 'rejected chronology event left a partial or duplicate record';
  END IF;
END
$future_chronology$;

-- Controlled budget/appropriation/allocation supersession preserves immutable
-- source rows and resolves the active lineage only from its effective tick.
DO $supersession$
DECLARE
  v_ref text;
  v_post text;
  v_result record;
BEGIN
  SELECT post_id INTO v_post FROM sw_finance.police_post_funding
   WHERE funding_decision_ref='TEST-BP34-FUNDING-001';
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES
    ('TEST-BP34-SUP-BUDGET-GRANT','TEST-GOVERNOR','TEST-SUP-AUTHOR','BUDGET_SUPERSESSION',
     'SUPERSEDE_BUDGET_VERSION','BUDGET_VERSION','TEST-BP34-BUDGET-V1',0,
     'TEST-BP34-SUP-BUDGET-DECISION','test:bp34:sup-budget-grant'),
    ('TEST-BP34-SUP-APP-GRANT','TEST-GOVERNOR','TEST-SUP-AUTHOR','APPROPRIATION_SUPERSESSION',
     'SUPERSEDE_BUDGET_APPROPRIATION','BUDGET_APPROPRIATION','TEST-BP34-APPROPRIATION-001',0,
     'TEST-BP34-SUP-APP-DECISION','test:bp34:sup-app-grant'),
    ('TEST-BP34-SUP-ALLOC-GRANT','TEST-GOVERNOR','TEST-SUP-AUTHOR','ALLOCATION_SUPERSESSION',
     'SUPERSEDE_BUDGET_ALLOCATION','BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-001',0,
     'TEST-BP34-SUP-ALLOC-DECISION','test:bp34:sup-alloc-grant');

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES
    ('TEST-BP34-SUP-BUDGET-DECISION','SUPERSEDE_BUDGET_VERSION','approved',
     'TEST-SUP-PROPOSER','TEST-SUP-AUTHOR','TEST-BP34-SUP-BUDGET-GRANT',
     'BUDGET_VERSION','TEST-BP34-BUDGET-V1',0,'Disposable budget supersession authority',
     'test:bp34:sup-budget-decision','test:bp34:sup-budget-decision'),
    ('TEST-BP34-SUP-APP-DECISION','SUPERSEDE_BUDGET_APPROPRIATION','approved',
     'TEST-SUP-PROPOSER','TEST-SUP-AUTHOR','TEST-BP34-SUP-APP-GRANT',
     'BUDGET_APPROPRIATION','TEST-BP34-APPROPRIATION-001',0,'Disposable appropriation supersession authority',
     'test:bp34:sup-app-decision','test:bp34:sup-app-decision'),
    ('TEST-BP34-SUP-ALLOC-DECISION','SUPERSEDE_BUDGET_ALLOCATION','approved',
     'TEST-SUP-PROPOSER','TEST-SUP-AUTHOR','TEST-BP34-SUP-ALLOC-GRANT',
     'BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-001',0,'Disposable allocation supersession authority',
     'test:bp34:sup-alloc-decision','test:bp34:sup-alloc-decision');

  INSERT INTO sw_finance.budget_version(
    budget_version_ref,owner_institution_ref,version_no,currency_ref,effective_from_tick,
    approval_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-BUDGET-V2','SWPS-DEP-001',99,'TEST-CURRENCY-REF',10,
    'TEST-BP34-GOV-DECISION-001','test:bp34:budget-v2'
  );
  INSERT INTO sw_finance.budget_version(
    budget_version_ref,owner_institution_ref,version_no,currency_ref,effective_from_tick,
    approval_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-BUDGET-V3','SWPS-DEP-001',100,'TEST-CURRENCY-REF',10,
    'TEST-BP34-GOV-DECISION-001','test:bp34:budget-v3'
  );
  INSERT INTO sw_finance.budget_version(
    budget_version_ref,owner_institution_ref,version_no,currency_ref,effective_from_tick,
    approval_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-BUDGET-V4','SWPS-DEP-001',101,'TEST-CURRENCY-REF',10,
    'TEST-BP34-GOV-DECISION-001','test:bp34:budget-v4'
  );
  INSERT INTO sw_finance.appropriation(
    appropriation_ref,budget_version_ref,purpose_ref,ceiling_minor_units,
    effective_from_tick,authority_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-APPROPRIATION-002','TEST-BP34-BUDGET-V2','POLICE_ESTABLISHMENT',
    1200000,10,'TEST-BP34-GOV-DECISION-001','test:bp34:appropriation-2'
  );
  INSERT INTO sw_finance.allocation(
    allocation_ref,appropriation_ref,cost_centre_ref,allocated_minor_units,
    effective_from_tick,authority_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-ALLOCATION-002','TEST-BP34-APPROPRIATION-002','SWPS-CMD-CORP',
    600000,10,'TEST-BP34-GOV-DECISION-001','test:bp34:allocation-2'
  );

  IF sw_finance.resolve_source_supersession('BUDGET_VERSION','TEST-BP34-BUDGET-V1',9)
       <>'TEST-BP34-BUDGET-V1' THEN
    RAISE EXCEPTION 'budget supersession changed historical pre-effective lookup';
  END IF;

  -- Negative parent-compatibility paths: these deliberately malformed
  -- replacement sources must be rejected before any lineage event is written.
  INSERT INTO sw_finance.budget_version(
    budget_version_ref,owner_institution_ref,version_no,currency_ref,effective_from_tick,
    approval_decision_ref,source_ref
  ) VALUES
    ('TEST-BP34-BUDGET-WRONG-OWNER','OTHER-INSTITUTION',102,'TEST-CURRENCY-REF',10,
     'TEST-BP34-GOV-DECISION-001','test:bp34:budget-wrong-owner'),
    ('TEST-BP34-BUDGET-WRONG-CURRENCY','SWPS-DEP-001',102,'OTHER-CURRENCY-REF',10,
     'TEST-BP34-GOV-DECISION-001','test:bp34:budget-wrong-currency');
  INSERT INTO sw_finance.appropriation(
    appropriation_ref,budget_version_ref,purpose_ref,ceiling_minor_units,
    effective_from_tick,effective_to_tick,authority_decision_ref,source_ref
  ) VALUES
    ('TEST-BP34-APPROPRIATION-WRONG-PURPOSE','TEST-BP34-BUDGET-V2','NON_POLICE_PURPOSE',
     1200000,10,NULL,'TEST-BP34-GOV-DECISION-001','test:bp34:app-wrong-purpose'),
    ('TEST-BP34-APPROPRIATION-SHORT-PERIOD','TEST-BP34-BUDGET-V2','POLICE_ESTABLISHMENT',
     1200000,10,15,'TEST-BP34-GOV-DECISION-001','test:bp34:app-short-period');
  INSERT INTO sw_finance.allocation(
    allocation_ref,appropriation_ref,cost_centre_ref,allocated_minor_units,
    effective_from_tick,effective_to_tick,authority_decision_ref,source_ref
  ) VALUES
    ('TEST-BP34-ALLOCATION-WRONG-COST-CENTRE','TEST-BP34-APPROPRIATION-002','OTHER-COST-CENTRE',
     600000,10,NULL,'TEST-BP34-GOV-DECISION-001','test:bp34:alloc-wrong-cost-centre'),
    ('TEST-BP34-ALLOCATION-OUTSIDE-PARENT','TEST-BP34-APPROPRIATION-SHORT-PERIOD','SWPS-CMD-CORP',
     600000,10,16,'TEST-BP34-GOV-DECISION-001','test:bp34:alloc-outside-parent');

  BEGIN
    PERFORM sw_finance.record_source_supersession(
      'TEST-BP34-SUP-WRONG-OWNER','BUDGET_VERSION','TEST-BP34-BUDGET-V1',
      'TEST-BP34-BUDGET-WRONG-OWNER',10,'TEST-BP34-SUP-BUDGET-DECISION','TEST-SUP-AUTHOR',
      'Reject replacement with different owner','test:sup:wrong-owner:watermark',
      'test:bp34:sup:wrong-owner','test:bp34:sup:wrong-owner'
    );
    RAISE EXCEPTION 'budget supersession accepted a replacement with a different owner';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='budget supersession accepted a replacement with a different owner' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%replacement budget version is incompatible%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_source_supersession(
      'TEST-BP34-SUP-WRONG-CURRENCY','BUDGET_VERSION','TEST-BP34-BUDGET-V1',
      'TEST-BP34-BUDGET-WRONG-CURRENCY',10,'TEST-BP34-SUP-BUDGET-DECISION','TEST-SUP-AUTHOR',
      'Reject replacement with different currency','test:sup:wrong-currency:watermark',
      'test:bp34:sup:wrong-currency','test:bp34:sup:wrong-currency'
    );
    RAISE EXCEPTION 'budget supersession accepted a replacement with a different currency';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='budget supersession accepted a replacement with a different currency' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%replacement budget version is incompatible%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_source_supersession(
      'TEST-BP34-SUP-WRONG-PURPOSE','BUDGET_APPROPRIATION','TEST-BP34-APPROPRIATION-001',
      'TEST-BP34-APPROPRIATION-WRONG-PURPOSE',10,'TEST-BP34-SUP-APP-DECISION','TEST-SUP-AUTHOR',
      'Reject replacement with different purpose','test:sup:wrong-purpose:watermark',
      'test:bp34:sup:wrong-purpose','test:bp34:sup:wrong-purpose'
    );
    RAISE EXCEPTION 'appropriation supersession accepted a different purpose';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='appropriation supersession accepted a different purpose' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%replacement appropriation is incompatible%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_source_supersession(
      'TEST-BP34-SUP-WRONG-COST-CENTRE','BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-001',
      'TEST-BP34-ALLOCATION-WRONG-COST-CENTRE',10,'TEST-BP34-SUP-ALLOC-DECISION','TEST-SUP-AUTHOR',
      'Reject replacement with different cost centre','test:sup:wrong-cost-centre:watermark',
      'test:bp34:sup:wrong-cost-centre','test:bp34:sup:wrong-cost-centre'
    );
    RAISE EXCEPTION 'allocation supersession accepted a different cost centre';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='allocation supersession accepted a different cost centre' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%replacement allocation is incompatible%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_source_supersession(
      'TEST-BP34-SUP-OUTSIDE-PARENT','BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-001',
      'TEST-BP34-ALLOCATION-OUTSIDE-PARENT',10,'TEST-BP34-SUP-ALLOC-DECISION','TEST-SUP-AUTHOR',
      'Reject replacement outside parent appropriation period','test:sup:outside-parent:watermark',
      'test:bp34:sup:outside-parent','test:bp34:sup:outside-parent'
    );
    RAISE EXCEPTION 'allocation supersession accepted a replacement outside its parent period';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='allocation supersession accepted a replacement outside its parent period' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%replacement allocation is incompatible%' THEN RAISE; END IF;
  END;

  IF EXISTS (
    SELECT 1 FROM sw_finance.source_supersession_event
    WHERE supersession_event_ref IN (
      'TEST-BP34-SUP-WRONG-OWNER','TEST-BP34-SUP-WRONG-CURRENCY',
      'TEST-BP34-SUP-WRONG-PURPOSE','TEST-BP34-SUP-WRONG-COST-CENTRE',
      'TEST-BP34-SUP-OUTSIDE-PARENT'
    )
  ) THEN
    RAISE EXCEPTION 'rejected source-compatibility attempts left supersession events';
  END IF;

  PERFORM sw_finance.record_source_supersession(
    'TEST-BP34-SUP-BUDGET-EVENT','BUDGET_VERSION','TEST-BP34-BUDGET-V1',
    'TEST-BP34-BUDGET-V2',10,'TEST-BP34-SUP-BUDGET-DECISION','TEST-SUP-AUTHOR',
    'Replace the approved budget version','test:sup:budget:watermark',
    'test:bp34:sup:budget:idempotency','test:bp34:sup:budget'
  );
  PERFORM sw_finance.record_source_supersession(
    'TEST-BP34-SUP-APP-EVENT','BUDGET_APPROPRIATION','TEST-BP34-APPROPRIATION-001',
    'TEST-BP34-APPROPRIATION-002',10,'TEST-BP34-SUP-APP-DECISION','TEST-SUP-AUTHOR',
    'Replace the approved appropriation','test:sup:app:watermark',
    'test:bp34:sup:app:idempotency','test:bp34:sup:app'
  );
  PERFORM sw_finance.record_source_supersession(
    'TEST-BP34-SUP-ALLOC-EVENT','BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-001',
    'TEST-BP34-ALLOCATION-002',10,'TEST-BP34-SUP-ALLOC-DECISION','TEST-SUP-AUTHOR',
    'Replace the approved allocation','test:sup:alloc:watermark',
    'test:bp34:sup:alloc:idempotency','test:bp34:sup:alloc'
  );

  -- Exact retries are idempotent; historical and current references differ.
  PERFORM sw_finance.record_source_supersession(
    'TEST-BP34-SUP-BUDGET-EVENT','BUDGET_VERSION','TEST-BP34-BUDGET-V1',
    'TEST-BP34-BUDGET-V2',10,'TEST-BP34-SUP-BUDGET-DECISION','TEST-SUP-AUTHOR',
    'Replace the approved budget version','test:sup:budget:watermark',
    'test:bp34:sup:budget:idempotency','test:bp34:sup:budget'
  );
  IF sw_finance.resolve_source_supersession('BUDGET_VERSION','TEST-BP34-BUDGET-V1',9)
       <>'TEST-BP34-BUDGET-V1'
     OR sw_finance.resolve_source_supersession('BUDGET_VERSION','TEST-BP34-BUDGET-V1',10)
       <>'TEST-BP34-BUDGET-V2'
     OR sw_finance.resolve_source_supersession('BUDGET_APPROPRIATION','TEST-BP34-APPROPRIATION-001',10)
       <>'TEST-BP34-APPROPRIATION-002'
     OR sw_finance.resolve_source_supersession('BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-001',10)
       <>'TEST-BP34-ALLOCATION-002' THEN
    RAISE EXCEPTION 'BP34 source supersession did not resolve the correct effective lineage';
  END IF;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-SUP-NEW-COMMIT-GRANT','TEST-GOVERNOR','TEST-SUP-NEW-COMMIT-AUTHOR',
    'BUDGET_COMMITMENT','CREATE_BUDGET_COMMITMENT','BUDGET_ALLOCATION',
    'TEST-BP34-ALLOCATION-002',10,'TEST-BP34-SUP-NEW-COMMIT-DECISION',
    'test:bp34:sup-new-commit-grant'
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-SUP-NEW-COMMIT-DECISION','CREATE_BUDGET_COMMITMENT','approved',
    'TEST-SUP-PROPOSER','TEST-SUP-NEW-COMMIT-AUTHOR','TEST-BP34-SUP-NEW-COMMIT-GRANT',
    'BUDGET_ALLOCATION','TEST-BP34-ALLOCATION-002',10,
    'Commitment on replacement allocation','test:bp34:sup-new-commit-decision',
    'test:bp34:sup-new-commit-decision'
  );
  PERFORM sw_finance.create_commitment(
    'TEST-BP34-SUP-NEW-COMMITMENT','TEST-BP34-ALLOCATION-002',
    'police_post',v_post,100000,10,'TEST-BP34-SUP-NEW-COMMIT-DECISION',
    'TEST-SUP-NEW-COMMIT-AUTHOR','test:bp34:sup-new-commitment'
  );
  INSERT INTO sw_finance.police_post_funding(
    funding_decision_ref,post_id,budget_version_ref,appropriation_ref,allocation_ref,
    commitment_ref,required_minor_units,authority_decision_ref,authority_actor_ref,
    effective_from_tick,source_watermark,policy_version,reason_code,source_domain_ref,source_ref
  ) VALUES (
    'TEST-BP34-FUNDING-SUPERSEDED-002',v_post,'TEST-BP34-BUDGET-V2',
    'TEST-BP34-APPROPRIATION-002','TEST-BP34-ALLOCATION-002',
    'TEST-BP34-SUP-NEW-COMMITMENT',100000,'TEST-BP34-GOV-DECISION-001',
    'TEST-FINANCE-AUTHOR',10,'test-watermark-superseded','test-policy-1',
    'VALID_SUPERSEDED_FINANCE_SOURCES','TEST-FINANCE-SOURCE','test:bp34:superseded-funding'
  );
  SELECT * INTO v_result FROM sw_finance.assess_police_post_funding(v_post,10);
  IF v_result.funding_state<>'funded'
     OR v_result.budget_version_ref<>'TEST-BP34-BUDGET-V2'
     OR v_result.appropriation_ref<>'TEST-BP34-APPROPRIATION-002'
     OR v_result.allocation_ref<>'TEST-BP34-ALLOCATION-002' THEN
    RAISE EXCEPTION 'funding assessment did not use the replacement source lineage: %',row_to_json(v_result);
  END IF;

  BEGIN
    PERFORM sw_finance.record_source_supersession(
      'TEST-BP34-SUP-UNAUTH','BUDGET_VERSION','TEST-BP34-BUDGET-V3',
      'TEST-BP34-BUDGET-V4',10,'TEST-BP34-SUP-BUDGET-DECISION','UNAUTHORISED-ACTOR',
      'Unauthorised supersession','test:sup:unauth:watermark',
      'test:bp34:sup:unauth','test:bp34:sup:unauth'
    );
    RAISE EXCEPTION 'unauthorised BP34 supersession unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unauthorised BP34 supersession unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%does not permit this source supersession%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_source_supersession(
      'TEST-BP34-SUP-CYCLE','BUDGET_VERSION','TEST-BP34-BUDGET-V2',
      'TEST-BP34-BUDGET-V1',10,'TEST-BP34-SUP-BUDGET-DECISION','TEST-SUP-AUTHOR',
      'Attempt a cycle','test:sup:cycle:watermark',
      'test:bp34:sup:cycle','test:bp34:sup:cycle'
    );
    RAISE EXCEPTION 'cyclic BP34 supersession unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='cyclic BP34 supersession unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%would create a lineage cycle%' THEN RAISE; END IF;
  END;

  BEGIN
    UPDATE sw_finance.source_supersession_event
       SET reason='mutated'
     WHERE supersession_event_ref='TEST-BP34-SUP-BUDGET-EVENT';
    RAISE EXCEPTION 'BP34 supersession event unexpectedly allowed mutation';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='BP34 supersession event unexpectedly allowed mutation' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
END
$supersession$;

-- Commitment restatement closes the old obligation before a separately
-- authorised replacement becomes effective, while preserving historical reads.
DO $commitment_replacement$
DECLARE
  v_post text;
  v_result record;
BEGIN
  SELECT post_id INTO v_post FROM sw_finance.police_post_funding
   WHERE funding_decision_ref='TEST-BP34-FUNDING-001';

  IF sw_finance.create_commitment(
    'TEST-BP34-RESTATED-ORIGINAL','TEST-BP34-ALLOCATION-002',
    'police_post',v_post,30000,11,'TEST-BP34-SUP-NEW-COMMIT-DECISION',
    'TEST-SUP-NEW-COMMIT-AUTHOR','test:bp34:restatement-original'
  )<>'TEST-BP34-RESTATED-ORIGINAL' THEN
    RAISE EXCEPTION 'original commitment for restatement fixture was not created';
  END IF;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES
    ('TEST-BP34-RESTATEMENT-CANCEL-GRANT','TEST-GOVERNOR','TEST-RESTATEMENT-AUTHOR',
     'BUDGET_COMMITMENT_CANCELLATION','CANCEL_BUDGET_COMMITMENT',
     'BUDGET_COMMITMENT','TEST-BP34-RESTATED-ORIGINAL',11,
     'TEST-BP34-RESTATEMENT-CANCEL-DECISION','test:bp34:restatement-cancel-grant'),
    ('TEST-BP34-RESTATEMENT-GRANT','TEST-GOVERNOR','TEST-RESTATEMENT-AUTHOR',
     'BUDGET_COMMITMENT_RESTATEMENT','RESTATEMENT_BUDGET_COMMITMENT',
     'BUDGET_COMMITMENT','TEST-BP34-RESTATED-ORIGINAL',12,
     'TEST-BP34-RESTATEMENT-DECISION','test:bp34:restatement-grant');

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES
    ('TEST-BP34-RESTATEMENT-CANCEL-DECISION','CANCEL_BUDGET_COMMITMENT','approved',
     'TEST-RESTATEMENT-PROPOSER','TEST-RESTATEMENT-AUTHOR',
     'TEST-BP34-RESTATEMENT-CANCEL-GRANT','BUDGET_COMMITMENT',
     'TEST-BP34-RESTATED-ORIGINAL',11,'Cancel original before commitment restatement',
     'test:bp34:restatement-cancel-decision','test:bp34:restatement-cancel-decision'),
    ('TEST-BP34-RESTATEMENT-DECISION','RESTATEMENT_BUDGET_COMMITMENT','approved',
     'TEST-RESTATEMENT-PROPOSER','TEST-RESTATEMENT-AUTHOR',
     'TEST-BP34-RESTATEMENT-GRANT','BUDGET_COMMITMENT',
     'TEST-BP34-RESTATED-ORIGINAL',12,'Authorise corrected replacement obligation',
     'test:bp34:restatement-decision','test:bp34:restatement-decision');

  INSERT INTO sw_finance.police_post_funding(
    funding_decision_ref,post_id,budget_version_ref,appropriation_ref,allocation_ref,
    commitment_ref,required_minor_units,authority_decision_ref,authority_actor_ref,
    effective_from_tick,source_watermark,policy_version,reason_code,source_domain_ref,source_ref
  ) VALUES (
    'TEST-BP34-FUNDING-RESTATEMENT-003',v_post,'TEST-BP34-BUDGET-V2',
    'TEST-BP34-APPROPRIATION-002','TEST-BP34-ALLOCATION-002',
    'TEST-BP34-RESTATED-ORIGINAL',30000,'TEST-BP34-GOV-DECISION-001',
    'TEST-FINANCE-AUTHOR',11,'test-watermark-restatement','test-policy-1',
    'VALID_ORIGINAL_COMMITMENT','TEST-FINANCE-SOURCE','test:bp34:restatement-funding'
  );

  SELECT * INTO v_result FROM sw_finance.assess_police_post_funding(v_post,11);
  IF v_result.funding_state<>'funded'
     OR v_result.commitment_ref<>'TEST-BP34-RESTATED-ORIGINAL' THEN
    RAISE EXCEPTION 'original commitment was not returned before restatement tick';
  END IF;

  PERFORM sw_finance.record_commitment_lifecycle_event(
    'TEST-BP34-RESTATEMENT-CANCEL-EVENT','TEST-BP34-RESTATED-ORIGINAL',
    'CANCELLED',30000,12,'TEST-BP34-RESTATEMENT-CANCEL-DECISION',
    'TEST-RESTATEMENT-AUTHOR','test:bp34:restatement-cancel-event',
    'test:bp34:restatement-cancel-event'
  );

  IF sw_finance.create_commitment(
    'TEST-BP34-RESTATED-REPLACEMENT','TEST-BP34-ALLOCATION-002',
    'police_post',v_post,35000,12,'TEST-BP34-SUP-NEW-COMMIT-DECISION',
    'TEST-SUP-NEW-COMMIT-AUTHOR','test:bp34:restatement-replacement'
  )<>'TEST-BP34-RESTATED-REPLACEMENT' THEN
    RAISE EXCEPTION 'replacement commitment for restatement fixture was not created';
  END IF;

  IF sw_finance.record_commitment_replacement(
    'TEST-BP34-RESTATEMENT-EVENT','TEST-BP34-RESTATED-ORIGINAL',
    'TEST-BP34-RESTATED-REPLACEMENT',12,'TEST-BP34-RESTATEMENT-DECISION',
    'TEST-RESTATEMENT-AUTHOR','Correct original obligation amount',
    'test:bp34:restatement-watermark','test:bp34:restatement-idempotency',
    'test:bp34:restatement-source'
  )<>'TEST-BP34-RESTATEMENT-EVENT' THEN
    RAISE EXCEPTION 'authorised commitment replacement was not recorded';
  END IF;
  PERFORM sw_finance.record_commitment_replacement(
    'TEST-BP34-RESTATEMENT-EVENT','TEST-BP34-RESTATED-ORIGINAL',
    'TEST-BP34-RESTATED-REPLACEMENT',12,'TEST-BP34-RESTATEMENT-DECISION',
    'TEST-RESTATEMENT-AUTHOR','Correct original obligation amount',
    'test:bp34:restatement-watermark','test:bp34:restatement-idempotency',
    'test:bp34:restatement-source'
  );

  IF sw_finance.resolve_commitment_replacement('TEST-BP34-RESTATED-ORIGINAL',11)
       <>'TEST-BP34-RESTATED-ORIGINAL'
     OR sw_finance.resolve_commitment_replacement('TEST-BP34-RESTATED-ORIGINAL',12)
       <>'TEST-BP34-RESTATED-REPLACEMENT'
     OR (SELECT amount_minor_units FROM sw_finance.commitment
         WHERE commitment_ref='TEST-BP34-RESTATED-ORIGINAL')<>30000
     OR sw_finance.commitment_outstanding_amount('TEST-BP34-RESTATED-ORIGINAL',12)<>0 THEN
    RAISE EXCEPTION 'commitment restatement changed the original record or historical balance';
  END IF;

  SELECT * INTO v_result FROM sw_finance.assess_police_post_funding(v_post,12);
  IF v_result.funding_state<>'funded'
     OR v_result.commitment_ref<>'TEST-BP34-RESTATED-REPLACEMENT' THEN
    RAISE EXCEPTION 'funding assessment did not resolve the replacement commitment: %',row_to_json(v_result);
  END IF;

  BEGIN
    UPDATE sw_finance.commitment_replacement_event
       SET reason='mutated'
     WHERE replacement_event_ref='TEST-BP34-RESTATEMENT-EVENT';
    RAISE EXCEPTION 'commitment replacement event unexpectedly allowed mutation';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='commitment replacement event unexpectedly allowed mutation' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
END
$commitment_replacement$;


-- Explicit caller-keyed commitment creation: replay under the same request key
-- returns the original source record, while conflicting reuse is rejected.
DO $commitment_idempotency$
DECLARE
  v_ref text;
BEGIN
  v_ref:=sw_finance.create_commitment(
    'TEST-BP34-IDEMP-COMMITMENT','TEST-BP34-ALLOCATION-002',
    'police_post','TEST-BP34-IDEMP-OBLIGATION',1000,13,
    'TEST-BP34-SUP-NEW-COMMIT-DECISION','TEST-SUP-NEW-COMMIT-AUTHOR',
    'test:bp34:idempotent-commitment-source','test:bp34:commitment-request-001'
  );
  IF v_ref<>'TEST-BP34-IDEMP-COMMITMENT' THEN
    RAISE EXCEPTION 'caller-keyed commitment was not created';
  END IF;

  IF sw_finance.create_commitment(
    'TEST-BP34-IDEMP-COMMITMENT','TEST-BP34-ALLOCATION-002',
    'police_post','TEST-BP34-IDEMP-OBLIGATION',1000,13,
    'TEST-BP34-SUP-NEW-COMMIT-DECISION','TEST-SUP-NEW-COMMIT-AUTHOR',
    'test:bp34:idempotent-commitment-source','test:bp34:commitment-request-001'
  )<>v_ref THEN
    RAISE EXCEPTION 'exact caller-keyed commitment replay did not return the original reference';
  END IF;

  BEGIN
    PERFORM sw_finance.create_commitment(
      'TEST-BP34-IDEMP-COMMITMENT-CONFLICT','TEST-BP34-ALLOCATION-002',
      'police_post','TEST-BP34-OTHER-OBLIGATION',1000,13,
      'TEST-BP34-SUP-NEW-COMMIT-DECISION','TEST-SUP-NEW-COMMIT-AUTHOR',
      'test:bp34:idempotent-commitment-conflict','test:bp34:commitment-request-001'
    );
    RAISE EXCEPTION 'conflicting reuse of a commitment idempotency key unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='conflicting reuse of a commitment idempotency key unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%idempotency key or reference conflicts%' THEN RAISE; END IF;
  END;

  IF (SELECT count(*) FROM sw_finance.commitment
      WHERE idempotency_key='test:bp34:commitment-request-001')<>1 THEN
    RAISE EXCEPTION 'caller-keyed commitment retry created duplicate financial records';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_finance.bp34_financial_audit_trace
    WHERE event_type='COMMITMENT_CREATED'
      AND event_ref='TEST-BP34-IDEMP-COMMITMENT'
      AND idempotency_key='test:bp34:commitment-request-001'
  ) THEN
    RAISE EXCEPTION 'commitment audit trace omitted caller-supplied idempotency key';
  END IF;
END
$commitment_idempotency$;

-- BP05 consumes funding through a read-only projection that keeps structural
-- post status distinct from finance state and preserves both source audit traces.
DO $bp05_funded_post_consumer$
DECLARE
  v_post text;
  v_filled_post text;
  v_projection record;
  v_finance record;
BEGIN
  SELECT post_id INTO v_post FROM bp34_test_post;
  SELECT * INTO v_projection
    FROM sw_police.read_post_funding_assessment(v_post,13);
  SELECT * INTO v_finance
    FROM sw_finance.assess_police_post_funding(v_post,13);

  IF v_projection.post_id IS DISTINCT FROM v_post
     OR v_projection.post_status IS DISTINCT FROM 'vacant'
     OR v_projection.as_of_tick<>13
     OR v_projection.funding_state IS DISTINCT FROM v_finance.funding_state
     OR v_projection.funding_state IS DISTINCT FROM 'funded'
     OR v_projection.funding_decision_ref IS DISTINCT FROM v_finance.funding_decision_ref
     OR v_projection.budget_version_ref IS DISTINCT FROM v_finance.budget_version_ref
     OR v_projection.appropriation_ref IS DISTINCT FROM v_finance.appropriation_ref
     OR v_projection.allocation_ref IS DISTINCT FROM v_finance.allocation_ref
     OR v_projection.commitment_ref IS DISTINCT FROM v_finance.commitment_ref THEN
    RAISE EXCEPTION 'BP05 consumer projection did not preserve vacant structural status separately from funded finance state';
  END IF;

  -- A filled post is a separate structural state, not proof of financial cover.
  SELECT post_id INTO v_filled_post
    FROM sw_police.authorised_post
   WHERE post_status='vacant' AND post_id<>v_post
   ORDER BY post_id
   LIMIT 1;
  IF v_filled_post IS NULL THEN
    RAISE EXCEPTION 'BP05 consumer acceptance requires a second vacant post for the filled-state distinction';
  END IF;
  UPDATE sw_police.authorised_post
     SET post_status='filled'
   WHERE post_id=v_filled_post;

  SELECT * INTO v_projection
    FROM sw_police.read_post_funding_assessment(v_filled_post,13);
  IF v_projection.post_status IS DISTINCT FROM 'filled'
     OR v_projection.funding_state IS DISTINCT FROM 'funding_pending' THEN
    RAISE EXCEPTION 'filled post was not kept structurally distinct from missing financial cover: %',row_to_json(v_projection);
  END IF;

  -- Frozen and abolished are also structural states, not finance aliases.
  UPDATE sw_police.authorised_post SET post_status='frozen'
   WHERE post_id=v_filled_post;
  SELECT * INTO v_projection
    FROM sw_police.read_post_funding_assessment(v_filled_post,13);
  IF v_projection.post_status IS DISTINCT FROM 'frozen'
     OR v_projection.funding_state IS DISTINCT FROM 'funding_suspended' THEN
    RAISE EXCEPTION 'frozen post status was not preserved separately from funding suspension: %',row_to_json(v_projection);
  END IF;

  UPDATE sw_police.authorised_post SET post_status='abolished'
   WHERE post_id=v_filled_post;
  SELECT * INTO v_projection
    FROM sw_police.read_post_funding_assessment(v_filled_post,13);
  IF v_projection.post_status IS DISTINCT FROM 'abolished'
     OR v_projection.funding_state IS DISTINCT FROM 'unfunded' THEN
    RAISE EXCEPTION 'abolished post status was not preserved separately from unfunded finance state: %',row_to_json(v_projection);
  END IF;

  IF v_projection.funding_decision_ref IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM sw_finance.bp34_financial_audit_trace t
       WHERE t.event_type='FUNDING_DECISION'
         AND t.event_ref=v_projection.funding_decision_ref
         AND t.actor_ref IS NOT DISTINCT FROM v_projection.funding_actor_ref
         AND t.authority_decision_ref IS NOT DISTINCT FROM v_projection.funding_authority_decision_ref
         AND t.source_ref IS NOT DISTINCT FROM v_projection.funding_source_ref
         AND t.idempotency_key IS NOT DISTINCT FROM v_projection.funding_idempotency_key
         AND t.correlation_id IS NOT DISTINCT FROM v_projection.funding_correlation_id
     ) THEN
    RAISE EXCEPTION 'BP05 consumer projection did not preserve funding decision provenance';
  END IF;

  IF v_projection.commitment_ref IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM sw_finance.bp34_financial_audit_trace t
       WHERE t.event_type='COMMITMENT_CREATED'
         AND t.event_ref=v_projection.commitment_ref
         AND t.actor_ref IS NOT DISTINCT FROM v_projection.commitment_actor_ref
         AND t.authority_decision_ref IS NOT DISTINCT FROM v_projection.commitment_authority_decision_ref
         AND t.source_ref IS NOT DISTINCT FROM v_projection.commitment_source_ref
         AND t.idempotency_key IS NOT DISTINCT FROM v_projection.commitment_idempotency_key
         AND t.correlation_id IS NOT DISTINCT FROM v_projection.commitment_correlation_id
     ) THEN
    RAISE EXCEPTION 'BP05 consumer projection did not preserve resolved commitment provenance';
  END IF;

  IF NOT has_function_privilege('sw_game_command',
       'sw_police.read_post_funding_assessment(text,bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.read_post_funding_assessment(text,bigint)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_finance.commitment','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_finance.commitment','SELECT')
     OR has_table_privilege('sw_game_command','sw_finance.commitment','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.authorised_post','UPDATE') THEN
    RAISE EXCEPTION 'BP05 funded-post consumer permissions expose source tables or omit read-only function access';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc
    WHERE oid='sw_police.read_post_funding_assessment(text,bigint)'::regprocedure
      AND provolatile='s' AND prosecdef
  ) THEN
    RAISE EXCEPTION 'BP05 funded-post consumer projection is not a stable security-definer reader';
  END IF;
END
$bp05_funded_post_consumer$;

-- Unified financial audit trace exposes all implemented BP34 correction and
-- lifecycle events without granting game roles mutation access.
DO $financial_audit_trace$
DECLARE
  v_count integer;
  v_actor text;
  v_correlation text;
BEGIN
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP34-CORRELATION-GRANT','TEST-GOVERNOR','TEST-CORRELATION-AUTHOR',
    'FINANCIAL_AUDIT_CORRELATION','CORRELATE_FINANCIAL_RECORDS',
    'FINANCIAL_CORRELATION','TEST-BP34-CORRELATION-001',0,
    'TEST-BP34-CORRELATION-DECISION','test:bp34:correlation-grant'
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP34-CORRELATION-DECISION','CORRELATE_FINANCIAL_RECORDS','approved',
    'TEST-CORRELATION-PROPOSER','TEST-CORRELATION-AUTHOR',
    'TEST-BP34-CORRELATION-GRANT','FINANCIAL_CORRELATION',
    'TEST-BP34-CORRELATION-001',0,
    'Disposable BP34 cross-domain correlation authority',
    'test:bp34:correlation-decision','test:bp34:correlation-decision'
  );

  IF sw_finance.record_financial_correlation_link(
    'TEST-BP34-CORR-LINK-REVERSAL','TEST-BP34-CORRELATION-001',
    'EXPENDITURE_REVERSAL','TEST-BP34-REVERSAL-001',3,
    'TEST-BP34-CORRELATION-DECISION','TEST-CORRELATION-AUTHOR',
    'test:bp34:corr-link-reversal','test:bp34:corr-link-reversal'
  )<>'TEST-BP34-CORR-LINK-REVERSAL' THEN
    RAISE EXCEPTION 'financial reversal correlation link was not recorded';
  END IF;
  PERFORM sw_finance.record_financial_correlation_link(
    'TEST-BP34-CORR-LINK-REVERSAL','TEST-BP34-CORRELATION-001',
    'EXPENDITURE_REVERSAL','TEST-BP34-REVERSAL-001',3,
    'TEST-BP34-CORRELATION-DECISION','TEST-CORRELATION-AUTHOR',
    'test:bp34:corr-link-reversal','test:bp34:corr-link-reversal'
  );
  PERFORM sw_finance.record_financial_correlation_link(
    'TEST-BP34-CORR-LINK-RESTATEMENT','TEST-BP34-CORRELATION-001',
    'COMMITMENT_REPLACEMENT','TEST-BP34-RESTATEMENT-EVENT',12,
    'TEST-BP34-CORRELATION-DECISION','TEST-CORRELATION-AUTHOR',
    'test:bp34:corr-link-restatement','test:bp34:corr-link-restatement'
  );

  BEGIN
    PERFORM sw_finance.record_financial_correlation_link(
      'TEST-BP34-CORR-LINK-UNAUTH','TEST-BP34-CORRELATION-001',
      'EXPENDITURE_REVERSAL','TEST-BP34-REVERSAL-001',3,
      'TEST-BP34-REVERSAL-DECISION','TEST-REVERSAL-AUTHOR',
      'test:bp34:corr-link-unauth','test:bp34:corr-link-unauth'
    );
    RAISE EXCEPTION 'unauthorised financial correlation link unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unauthorised financial correlation link unexpectedly succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%does not permit this financial correlation link%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.record_financial_correlation_link(
      'TEST-BP34-CORR-LINK-MISSING','TEST-BP34-CORRELATION-001',
      'EXPENDITURE_REVERSAL','TEST-BP34-MISSING-EVENT',3,
      'TEST-BP34-CORRELATION-DECISION','TEST-CORRELATION-AUTHOR',
      'test:bp34:corr-link-missing','test:bp34:corr-link-missing'
    );
    RAISE EXCEPTION 'missing financial event was accepted for correlation';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='missing financial event was accepted for correlation' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%target event does not exist%' THEN RAISE; END IF;
  END;

  -- Begin one authorised transaction context, then create two different
  -- source events. Their audit links must be inserted by AFTER INSERT triggers
  -- in this same transaction, not by a later manual linking call.
  IF sw_finance.begin_financial_correlation_context(
    'TEST-BP34-CORRELATION-001',
    'TEST-BP34-CORRELATION-DECISION','TEST-CORRELATION-AUTHOR',3,
    'test:bp34:atomic-context','test:bp34:atomic-context-source'
  )<>'TEST-BP34-CORRELATION-001' THEN
    RAISE EXCEPTION 'BP34 transaction correlation context was not opened';
  END IF;
  PERFORM sw_finance.begin_financial_correlation_context(
    'TEST-BP34-CORRELATION-001',
    'TEST-BP34-CORRELATION-DECISION','TEST-CORRELATION-AUTHOR',3,
    'test:bp34:atomic-context','test:bp34:atomic-context-source'
  );

  PERFORM sw_finance.record_finance_source_status(
    'TEST-BP34-ATOMIC-SOURCE-STATUS','TEST-BP34-ATOMIC-SOURCE',
    'available',3,'test:bp34:atomic-source-watermark',
    'TEST-CORRELATION-AUTHOR','test:bp34:atomic-source-status',
    'test:bp34:atomic-source-status'
  );
  PERFORM sw_finance.record_expenditure_reversal(
    'TEST-BP34-ATOMIC-REVERSAL','TEST-BP34-EXPENDITURE-001',
    10000,3,'TEST-BP34-REVERSAL-DECISION','TEST-REVERSAL-AUTHOR',
    'Atomic correction linked by transaction context',
    'test:bp34:atomic-reversal-watermark',
    'test:bp34:atomic-reversal','test:bp34:atomic-reversal'
  );

  IF (SELECT count(*) FROM sw_finance.bp34_financial_audit_trace
      WHERE correlation_id='TEST-BP34-CORRELATION-001'
        AND (event_type,event_ref) IN (
          ('SOURCE_HEALTH','TEST-BP34-ATOMIC-SOURCE-STATUS'),
          ('EXPENDITURE_REVERSAL','TEST-BP34-ATOMIC-REVERSAL')
        ))<>2 THEN
    RAISE EXCEPTION 'BP34 source events were not atomically correlated by insert triggers';
  END IF;

  BEGIN
    PERFORM sw_finance.begin_financial_correlation_context(
      'TEST-BP34-OTHER-CORRELATION',
      'TEST-BP34-CORRELATION-DECISION','TEST-CORRELATION-AUTHOR',4,
      'test:bp34:other-context','test:bp34:other-context-source'
    );
    RAISE EXCEPTION 'second correlation context unexpectedly replaced the first in one transaction';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='second correlation context unexpectedly replaced the first in one transaction' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%already has a different correlation context%' THEN RAISE; END IF;
  END;

  SELECT count(*) INTO v_count
  FROM sw_finance.bp34_financial_audit_trace
  WHERE event_type IN (
    'COMMITMENT_CREATED','COMMITMENT_LIFECYCLE','COMMITMENT_REPLACEMENT',
    'EXPENDITURE_RECOGNISED','EXPENDITURE_REVERSAL','SOURCE_SUPERSESSION',
    'FUNDING_DECISION','SOURCE_HEALTH'
  );
  IF v_count<8 THEN
    RAISE EXCEPTION 'BP34 audit trace omitted one or more implemented source/event classes: %',v_count;
  END IF;

  SELECT actor_ref INTO v_actor
  FROM sw_finance.bp34_financial_audit_trace
  WHERE event_type='COMMITMENT_CREATED'
    AND event_ref='TEST-BP34-RESTATED-REPLACEMENT';
  IF v_actor IS DISTINCT FROM 'TEST-SUP-NEW-COMMIT-AUTHOR' THEN
    RAISE EXCEPTION 'commitment creator provenance did not resolve from its BP30 decision: %',v_actor;
  END IF;

  SELECT count(DISTINCT correlation_id) INTO v_count
  FROM sw_finance.bp34_financial_audit_trace
  WHERE correlation_id='TEST-BP34-CORRELATION-001'
    AND (event_type,event_ref) IN (
      ('EXPENDITURE_REVERSAL','TEST-BP34-REVERSAL-001'),
      ('COMMITMENT_REPLACEMENT','TEST-BP34-RESTATEMENT-EVENT')
    );
  IF v_count<>1 OR (
    SELECT count(*) FROM sw_finance.bp34_financial_audit_trace
    WHERE correlation_id='TEST-BP34-CORRELATION-001'
      AND (event_type,event_ref) IN (
        ('EXPENDITURE_REVERSAL','TEST-BP34-REVERSAL-001'),
        ('COMMITMENT_REPLACEMENT','TEST-BP34-RESTATEMENT-EVENT')
      )
  )<>2 THEN
    RAISE EXCEPTION 'cross-domain correlation group did not resolve both linked financial events';
  END IF;

  IF NOT has_table_privilege('sw_game_readonly',
       'sw_finance.bp34_financial_audit_trace','SELECT')
     OR has_table_privilege('sw_game_readonly',
       'sw_finance.bp34_financial_audit_trace','INSERT')
     OR has_table_privilege('sw_game_command',
       'sw_finance.bp34_financial_audit_trace','SELECT')
     OR has_table_privilege('sw_game_command',
       'sw_finance.financial_correlation_link','SELECT') THEN
    RAISE EXCEPTION 'BP34 audit trace or correlation-link role boundary is not read-only';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_finance.bp34_financial_audit_trace
    WHERE event_type='COMMITMENT_REPLACEMENT'
      AND event_ref='TEST-BP34-RESTATEMENT-EVENT'
      AND actor_ref='TEST-RESTATEMENT-AUTHOR'
      AND source_watermark='test:bp34:restatement-watermark'
      AND idempotency_key='test:bp34:restatement-idempotency'
      AND correlation_id='TEST-BP34-CORRELATION-001'
  ) THEN
    RAISE EXCEPTION 'commitment replacement trace lost actor, watermark, idempotency or correlation provenance';
  END IF;

  BEGIN
    UPDATE sw_finance.financial_correlation_link
       SET correlation_id='TEST-BP34-CORRELATION-MUTATED'
     WHERE correlation_link_ref='TEST-BP34-CORR-LINK-REVERSAL';
    RAISE EXCEPTION 'financial correlation link unexpectedly allowed mutation';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='financial correlation link unexpectedly allowed mutation' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
END
$financial_audit_trace$;



ROLLBACK;
