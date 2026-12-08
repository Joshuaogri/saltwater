\set ON_ERROR_STOP on
BEGIN;

-- Test-only helpers. All NPC identities and decisions below are synthetic and
-- the enclosing transaction is rolled back after acceptance.
CREATE FUNCTION pg_temp.bp07_test_authority(
  p_decision_id text,
  p_proposer_ref text,
  p_approver_ref text,
  p_expiry_tick bigint DEFAULT NULL,
  p_revoke boolean DEFAULT false
) RETURNS text
LANGUAGE plpgsql
AS $helper$
DECLARE
  v_tick bigint;
  v_grant_id text := 'BP07-TEST-GRANT-'||gen_random_uuid()::text;
  v_effective_tick bigint;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  v_effective_tick := CASE
    WHEN p_expiry_tick IS NOT NULL AND p_expiry_tick<=v_tick THEN greatest(0,v_tick-1)
    ELSE v_tick
  END;
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,effective_to_tick,
    source_decision_ref,source_ref
  ) VALUES (
    v_grant_id,'npc:director:governance','npc:director:governance-approver',
    'CAREER-GOVERNANCE','BP07_SERVICE_CREDIT','service_credit_decision',
    p_decision_id,v_effective_tick,NULL,'NPC-DIRECTOR:BP07-TEST',
    'BP07-TEST:GRANT:'||v_grant_id
  );
  UPDATE sw_governance.authority_grant
    SET recipient_ref=p_approver_ref
    WHERE authority_grant_id=v_grant_id;
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
    rationale,source_ref,idempotency_key
  ) VALUES (
    p_decision_id,'BP07_SERVICE_CREDIT','approved',p_proposer_ref,p_approver_ref,
    v_grant_id,'service_credit_decision',p_decision_id,v_effective_tick,p_expiry_tick,
    'Synthetic NPC approval for disposable BP07 acceptance',
    'BP07-TEST:DECISION:'||p_decision_id,'BP07-TEST:'||p_decision_id
  );
  IF p_revoke THEN
    INSERT INTO sw_governance.authority_grant_event(
      authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
    ) VALUES (
      v_grant_id,'revoked',v_tick,'npc:director:governance',
      'NPC-DIRECTOR:BP30','Synthetic revocation test',
      'BP07-TEST:REVOKE:'||v_grant_id
    );
  END IF;
  RETURN p_decision_id;
END
$helper$;

CREATE FUNCTION pg_temp.bp07_expect_credit_rejection(
  p_decision_id uuid,
  p_personnel_id uuid,
  p_appointment_id uuid,
  p_career_id uuid,
  p_from_tick bigint,
  p_to_tick bigint,
  p_verification_ref text,
  p_authority_ref text,
  p_evidence_ref text,
  p_source_ref text,
  p_idempotency_key text,
  p_expected_error text
) RETURNS void
LANGUAGE plpgsql
AS $helper$
BEGIN
  PERFORM sw_police.record_service_credit_decision(
    p_decision_id,p_personnel_id,p_appointment_id,p_career_id,'credit',
    p_from_tick,p_to_tick,p_to_tick-p_from_tick,NULL,
    'SW-POL-001','1.0',p_verification_ref,p_authority_ref,p_evidence_ref,
    p_source_ref,'Disposable negative acceptance case',p_idempotency_key
  );
  RAISE EXCEPTION 'BP07_TEST_EXPECTED_REJECTION: credit unexpectedly succeeded';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM LIKE 'BP07_TEST_EXPECTED_REJECTION:%' THEN RAISE; END IF;
  IF position(p_expected_error IN SQLERRM)=0 THEN RAISE; END IF;
END
$helper$;

DO $bp07_service_credit_e2e$
DECLARE
  v_personnel uuid;
  v_appointment uuid;
  v_career uuid;
  v_from bigint;
  v_to bigint;
  v_tick bigint;
  v_verification text;
  v_authority text;
  v_decision uuid;
  v_proposer text := 'npc:bp07:proposer';
  v_approver text := 'npc:bp30:approver';
  v_ok boolean;
  v_conflicts integer;
  v_expiry bigint;
BEGIN
  SELECT e.personnel_id,e.appointment_id,c.career_id,e.effective_from_tick,
         coalesce(e.effective_to_tick,e.effective_from_tick+1),r.world_tick
    INTO STRICT v_personnel,v_appointment,v_career,v_from,v_to,v_tick
  FROM sw_police.personnel_service_engagement e
  JOIN sw_police.career_episode c ON c.personnel_id=e.personnel_id
  CROSS JOIN sw_runtime.state r
  WHERE e.personnel_category='sworn_officer'
    AND e.is_primary
    AND e.service_state IN ('active','probationary')
    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>e.effective_from_tick)
    AND c.career_status='active'
    AND r.singleton=1
  ORDER BY e.effective_from_tick,e.personnel_id
  LIMIT 1;
  IF v_to<=v_from THEN RAISE EXCEPTION 'test fixture has no positive service interval'; END IF;

  -- Positive: independent NPC verifier + separately authorised NPC approver.
  v_verification := 'BP07-TEST-VERIFICATION-'||gen_random_uuid()::text;
  PERFORM sw_police.record_service_credit_verification(
    v_verification,v_personnel,v_appointment,v_from,v_to,
    'npc:bp07:independent-verifier','BP07-TEST:EVIDENCE:POSITIVE',
    'SW-POL-001','1.0','BP07-TEST:SOURCE:POSITIVE',
    'BP07-TEST:VERIFY:'||v_verification
  );
  v_decision := gen_random_uuid();
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_proposer,v_approver);
  PERFORM sw_police.record_service_credit_decision(
    v_decision,v_personnel,v_appointment,v_career,'credit',
    v_from,v_to,v_to-v_from,NULL,'SW-POL-001','1.0',
    v_verification,v_authority,'BP07-TEST:EVIDENCE:POSITIVE',
    'BP07-TEST:SOURCE:DECISION:POSITIVE',
    'Independently verified synthetic prior service',
    'BP07-TEST:DECISION:POSITIVE:'||v_decision
  );
  IF NOT EXISTS(SELECT 1 FROM sw_police.service_credit_decision WHERE decision_id=v_decision) THEN
    RAISE EXCEPTION 'valid independently verified and authorised NPC credit was not recorded';
  END IF;

  -- Missing BP30 approval: a caller-supplied reference is not authority.
  v_decision := gen_random_uuid();
  PERFORM pg_temp.bp07_expect_credit_rejection(
    v_decision,v_personnel,v_appointment,v_career,v_from,v_to,
    v_verification,'BP07-TEST:NO-SUCH-AUTHORITY','BP07-TEST:EVIDENCE:POSITIVE',
    'BP07-TEST:SOURCE:MISSING:'||v_decision,'BP07-TEST:MISSING:'||v_decision,
    'lacks current BP30 authorisation'
  );

  -- Revoked BP30 grant: reject the actual service-credit writer call.
  v_decision := gen_random_uuid();
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_proposer,v_approver,NULL,true);
  PERFORM pg_temp.bp07_expect_credit_rejection(
    v_decision,v_personnel,v_appointment,v_career,v_from,v_to,
    v_verification,v_authority,'BP07-TEST:EVIDENCE:POSITIVE',
    'BP07-TEST:SOURCE:REVOKED:'||v_decision,'BP07-TEST:REVOKED:'||v_decision,
    'lacks current BP30 authorisation'
  );

  -- Expiry is checked at the effective simulation tick by BP30. If this fixture
  -- is already beyond tick zero, exercise the expired decision through the writer;
  -- at tick zero, exercise the same expiry boundary directly at the future tick.
  v_decision := gen_random_uuid();
  v_expiry := v_tick+1;
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_proposer,v_approver,v_expiry,false);
  SELECT sw_governance.decision_authorises(
    v_authority,v_approver,'BP07_SERVICE_CREDIT','service_credit_decision',
    v_decision::text,v_expiry
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'expired BP30 approval remained authorised'; END IF;
  IF v_tick>0 THEN
    PERFORM pg_temp.bp07_expect_credit_rejection(
      v_decision,v_personnel,v_appointment,v_career,v_from,v_to,
      v_verification,v_authority,'BP07-TEST:EVIDENCE:POSITIVE',
      'BP07-TEST:SOURCE:EXPIRED:'||v_decision,'BP07-TEST:EXPIRED:'||v_decision,
      'lacks current BP30 authorisation'
    );
  END IF;

  -- Missing verification, and verifier colliding with proposer, approver or subject.
  v_decision := gen_random_uuid();
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_proposer,v_approver);
  PERFORM pg_temp.bp07_expect_credit_rejection(
    v_decision,v_personnel,v_appointment,v_career,v_from,v_to,
    'BP07-TEST:NO-VERIFICATION',v_authority,'BP07-TEST:EVIDENCE:POSITIVE',
    'BP07-TEST:SOURCE:NOVERIFY:'||v_decision,'BP07-TEST:NOVERIFY:'||v_decision,
    'requires matching independent verification'
  );

  v_decision := gen_random_uuid();
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_proposer,v_approver);
  v_verification := 'BP07-TEST-VERIFICATION-PROPOSER-'||gen_random_uuid()::text;
  PERFORM sw_police.record_service_credit_verification(
    v_verification,v_personnel,v_appointment,v_from,v_to,v_proposer,
    'BP07-TEST:EVIDENCE:PROPOSER','SW-POL-001','1.0',
    'BP07-TEST:SOURCE:PROPOSER','BP07-TEST:VERIFY:'||v_verification
  );
  PERFORM pg_temp.bp07_expect_credit_rejection(
    gen_random_uuid(),v_personnel,v_appointment,v_career,v_from,v_to,
    v_verification,v_authority,'BP07-TEST:EVIDENCE:PROPOSER',
    'BP07-TEST:SOURCE:VERIFIER-PROPOSER','BP07-TEST:VERIFIER-PROPOSER',
    'separate from applicant, proposer and approver'
  );

  v_decision := gen_random_uuid();
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_proposer,v_approver);
  v_verification := 'BP07-TEST-VERIFICATION-APPROVER-'||gen_random_uuid()::text;
  PERFORM sw_police.record_service_credit_verification(
    v_verification,v_personnel,v_appointment,v_from,v_to,v_approver,
    'BP07-TEST:EVIDENCE:APPROVER','SW-POL-001','1.0',
    'BP07-TEST:SOURCE:APPROVER','BP07-TEST:VERIFY:'||v_verification
  );
  PERFORM pg_temp.bp07_expect_credit_rejection(
    gen_random_uuid(),v_personnel,v_appointment,v_career,v_from,v_to,
    v_verification,v_authority,'BP07-TEST:EVIDENCE:APPROVER',
    'BP07-TEST:SOURCE:VERIFIER-APPROVER','BP07-TEST:VERIFIER-APPROVER',
    'separate from applicant, proposer and approver'
  );

  v_decision := gen_random_uuid();
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_proposer,v_approver);
  v_verification := 'BP07-TEST-VERIFICATION-SUBJECT-'||gen_random_uuid()::text;
  PERFORM sw_police.record_service_credit_verification(
    v_verification,v_personnel,v_appointment,v_from,v_to,
    'personnel:'||v_personnel::text,'BP07-TEST:EVIDENCE:SUBJECT',
    'SW-POL-001','1.0','BP07-TEST:SOURCE:SUBJECT',
    'BP07-TEST:VERIFY:'||v_verification
  );
  PERFORM pg_temp.bp07_expect_credit_rejection(
    gen_random_uuid(),v_personnel,v_appointment,v_career,v_from,v_to,
    v_verification,v_authority,'BP07-TEST:EVIDENCE:SUBJECT',
    'BP07-TEST:SOURCE:VERIFIER-SUBJECT','BP07-TEST:VERIFIER-SUBJECT',
    'separate from applicant, proposer and approver'
  );

  -- The approver cannot approve their own proposal.
  v_decision := gen_random_uuid();
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_approver,v_approver);
  v_verification := 'BP07-TEST-VERIFICATION-SELF-'||gen_random_uuid()::text;
  PERFORM sw_police.record_service_credit_verification(
    v_verification,v_personnel,v_appointment,v_from,v_to,
    'npc:bp07:independent-verifier','BP07-TEST:EVIDENCE:SELF',
    'SW-POL-001','1.0','BP07-TEST:SOURCE:SELF',
    'BP07-TEST:VERIFY:'||v_verification
  );
  PERFORM pg_temp.bp07_expect_credit_rejection(
    gen_random_uuid(),v_personnel,v_appointment,v_career,v_from,v_to,
    v_verification,v_authority,'BP07-TEST:EVIDENCE:SELF',
    'BP07-TEST:SOURCE:SELF-APPROVAL','BP07-TEST:SELF-APPROVAL',
    'proposer and approver must be independent'
  );

  -- A conflicting overlapping exclusion is recorded, surfaced by the existing
  -- conflict view, and therefore forces the service-year reader to unresolved.
  v_decision := gen_random_uuid();
  v_authority := pg_temp.bp07_test_authority(v_decision::text,v_proposer,v_approver);
  PERFORM sw_police.record_service_credit_decision(
    v_decision,v_personnel,v_appointment,v_career,'exclude',
    v_from,v_to,NULL,NULL,'SW-POL-001','1.0',
    'BP07-TEST:EXCLUSION:OVERLAP',v_authority,'BP07-TEST:EVIDENCE:OVERLAP',
    'BP07-TEST:SOURCE:OVERLAP:'||v_decision,
    'Conflicting overlapping NPC adjudication for fail-closed acceptance',
    'BP07-TEST:OVERLAP:'||v_decision
  );
  SELECT count(*) INTO v_conflicts
  FROM sw_police.service_credit_decision_conflict
  WHERE personnel_id=v_personnel AND appointment_id=v_appointment
    AND decision_a IS NOT NULL AND decision_b IS NOT NULL;
  IF v_conflicts=0 THEN
    RAISE EXCEPTION 'overlapping credit/exclusion decisions were not surfaced as a conflict';
  END IF;

  RAISE NOTICE 'BP07 E2E passed: valid NPC credit; missing and revoked BP30 rejection; expiry boundary; missing verification; verifier/proposer/approver/subject separation; self-approval rejection; overlapping contradiction fail-closed';
END
$bp07_service_credit_e2e$;

ROLLBACK;
