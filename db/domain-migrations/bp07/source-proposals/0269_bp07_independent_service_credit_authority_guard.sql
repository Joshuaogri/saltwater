-- BP07 prior-service credit requires independent evidence attestation and live BP30 authority.
-- Additive guard on the existing append-only writer; no production execution is implied.
BEGIN;

CREATE TABLE sw_police.service_credit_verification (
  verification_ref text PRIMARY KEY
    CHECK(length(btrim(verification_ref)) BETWEEN 1 AND 160),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  appointment_id uuid NOT NULL REFERENCES sw_police.personnel_service_engagement(appointment_id),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  verifier_ref text NOT NULL CHECK(length(btrim(verifier_ref)) BETWEEN 1 AND 160),
  evidence_ref text NOT NULL CHECK(length(btrim(evidence_ref)) BETWEEN 1 AND 240),
  policy_ref text NOT NULL CHECK(length(btrim(policy_ref)) BETWEEN 1 AND 160),
  policy_version text NOT NULL CHECK(length(btrim(policy_version)) BETWEEN 1 AND 80),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 160),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 1 AND 180),
  verified_tick bigint NOT NULL CHECK(verified_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick)
);

CREATE FUNCTION sw_police.reject_service_credit_verification_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog
AS $verify$
BEGIN
  RAISE EXCEPTION 'service-credit verification is append-only';
END
$verify$;
CREATE TRIGGER service_credit_verification_immutable
BEFORE UPDATE OR DELETE ON sw_police.service_credit_verification
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_service_credit_verification_mutation();
CREATE TRIGGER service_credit_verification_no_truncate
BEFORE TRUNCATE ON sw_police.service_credit_verification
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_service_credit_verification_mutation();

CREATE FUNCTION sw_police.record_service_credit_verification(
  p_verification_ref text,
  p_personnel_id uuid,
  p_appointment_id uuid,
  p_effective_from_tick bigint,
  p_effective_to_tick bigint,
  p_verifier_ref text,
  p_evidence_ref text,
  p_policy_ref text,
  p_policy_version text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $verify$
DECLARE
  v_tick bigint;
  v_existing sw_police.service_credit_verification%ROWTYPE;
BEGIN
  IF length(btrim(coalesce(p_verification_ref,''))) NOT BETWEEN 1 AND 160
     OR p_personnel_id IS NULL OR p_appointment_id IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
     OR length(btrim(coalesce(p_verifier_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 1 AND 240
     OR length(btrim(coalesce(p_policy_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_policy_version,''))) NOT BETWEEN 1 AND 80
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 180 THEN
    RAISE EXCEPTION 'independent service verification requires complete identity, interval, verifier, evidence, policy and provenance';
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT * INTO v_existing FROM sw_police.service_credit_verification
   WHERE idempotency_key=p_idempotency_key OR verification_ref=p_verification_ref;
  IF FOUND THEN
    IF v_existing.verification_ref<>p_verification_ref
       OR v_existing.personnel_id<>p_personnel_id
       OR v_existing.appointment_id<>p_appointment_id
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.effective_to_tick IS DISTINCT FROM p_effective_to_tick
       OR v_existing.verifier_ref<>p_verifier_ref
       OR v_existing.evidence_ref<>p_evidence_ref
       OR v_existing.policy_ref<>p_policy_ref
       OR v_existing.policy_version<>p_policy_version
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'verification replay conflicts with its original attestation';
    END IF;
    RETURN v_existing.verification_ref;
  END IF;
  INSERT INTO sw_police.service_credit_verification(
    verification_ref,personnel_id,appointment_id,effective_from_tick,effective_to_tick,
    verifier_ref,evidence_ref,policy_ref,policy_version,source_ref,idempotency_key,verified_tick
  ) VALUES (
    p_verification_ref,p_personnel_id,p_appointment_id,p_effective_from_tick,p_effective_to_tick,
    p_verifier_ref,p_evidence_ref,p_policy_ref,p_policy_version,p_source_ref,p_idempotency_key,v_tick
  );
  RETURN p_verification_ref;
END
$verify$;

CREATE FUNCTION sw_police.enforce_service_credit_authority()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance
AS $guard$
DECLARE
  v_tick bigint;
  v_approver_ref text;
  v_proposer_ref text;
  v_decision_status text;
  v_verification sw_police.service_credit_verification%ROWTYPE;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT approver_ref,proposer_ref,decision_status
    INTO v_approver_ref,v_proposer_ref,v_decision_status
  FROM sw_governance.governance_decision
  WHERE decision_id=NEW.authority_ref;

  IF NOT FOUND OR v_decision_status NOT IN ('approved','approved_with_conditions')
     OR NOT sw_governance.decision_authorises(
       NEW.authority_ref,v_approver_ref,'BP07_SERVICE_CREDIT',
       'service_credit_decision',NEW.decision_id::text,v_tick
     ) THEN
    RAISE EXCEPTION 'BP07 service-credit decision lacks current BP30 authorisation for this exact decision and scope';
  END IF;
  IF v_approver_ref=v_proposer_ref THEN
    RAISE EXCEPTION 'BP30 service-credit proposer and approver must be independent';
  END IF;

  IF NEW.decision_kind='credit' THEN
    SELECT * INTO v_verification
    FROM sw_police.service_credit_verification
    WHERE verification_ref=NEW.decision_ref;
    IF NOT FOUND
       OR v_verification.personnel_id<>NEW.personnel_id
       OR v_verification.appointment_id<>NEW.appointment_id
       OR v_verification.effective_from_tick<>NEW.effective_from_tick
       OR v_verification.effective_to_tick IS DISTINCT FROM NEW.effective_to_tick
       OR v_verification.evidence_ref<>NEW.evidence_ref
       OR v_verification.policy_ref<>NEW.policy_ref
       OR v_verification.policy_version<>NEW.policy_version
       OR v_verification.verifier_ref IN (v_approver_ref,v_proposer_ref)
       OR v_verification.verifier_ref='personnel:'||NEW.personnel_id::text
       OR v_verification.verifier_ref=NEW.personnel_id::text THEN
      RAISE EXCEPTION 'service-credit award requires matching independent verification by a person separate from applicant, proposer and approver';
    END IF;
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER service_credit_decision_authority_guard
BEFORE INSERT ON sw_police.service_credit_decision
FOR EACH ROW EXECUTE FUNCTION sw_police.enforce_service_credit_authority();

REVOKE ALL ON sw_police.service_credit_verification FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_service_credit_verification(text,uuid,uuid,bigint,bigint,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.enforce_service_credit_authority(),
  sw_police.reject_service_credit_verification_mutation()
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_service_credit_verification(text,uuid,uuid,bigint,bigint,text,text,text,text,text,text)
  TO sw_game_command;

COMMENT ON TABLE sw_police.service_credit_verification IS
  'Append-only independent verification attestations. Credit decisions must match the person, engagement, interval, evidence and policy exactly.';
COMMENT ON FUNCTION sw_police.enforce_service_credit_authority() IS
  'Rejects every BP07 service-credit ledger insert without a live BP30 approval scoped to that exact decision; credit awards additionally require an independent matching verification attestation.';

COMMIT;
