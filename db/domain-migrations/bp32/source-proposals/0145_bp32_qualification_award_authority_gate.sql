-- BP32 award-authority contract required before BP06 may accept a verified qualification.
-- Deliberately creates no qualification definitions or awards: the approved BP32 catalogue remains unresolved.
BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_training;
GRANT USAGE ON SCHEMA sw_training TO sw_game_command,sw_game_readonly;

CREATE TABLE sw_training.qualification_award_authority (
  award_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  qualification_ref text NOT NULL CHECK(qualification_ref ~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'),
  qualification_version text NOT NULL CHECK(length(btrim(qualification_version)) BETWEEN 1 AND 40),
  issuer_ref text NOT NULL CHECK(length(btrim(issuer_ref)) BETWEEN 1 AND 160),
  authority_decision_ref text NOT NULL
    REFERENCES sw_governance.governance_decision(decision_id),
  approver_ref text NOT NULL CHECK(length(btrim(approver_ref)) BETWEEN 1 AND 120),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  valid_to_tick bigint,
  evidence_ref text NOT NULL CHECK(length(btrim(evidence_ref)) BETWEEN 1 AND 200),
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(valid_to_tick IS NULL OR valid_to_tick>=effective_from_tick),
  CHECK(length(btrim(award_ref)) BETWEEN 1 AND 160)
);

CREATE FUNCTION sw_training.validate_qualification_award_authority()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $bp32$
BEGIN
  IF NOT sw_governance.decision_authorises(
    NEW.authority_decision_ref,NEW.approver_ref,'qualification_award',
    'qualification',NEW.qualification_ref,NEW.effective_from_tick
  ) THEN
    RAISE EXCEPTION 'BP32 qualification award requires an effective, matching BP30 approval decision';
  END IF;
  RETURN NEW;
END
$bp32$;

CREATE TRIGGER qualification_award_authority_validate
BEFORE INSERT ON sw_training.qualification_award_authority
FOR EACH ROW EXECUTE FUNCTION sw_training.validate_qualification_award_authority();

CREATE FUNCTION sw_training.reject_qualification_award_authority_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $bp32$
BEGIN
  RAISE EXCEPTION 'BP32 qualification award authority is append-only';
END
$bp32$;

CREATE TRIGGER qualification_award_authority_immutable
BEFORE UPDATE OR DELETE ON sw_training.qualification_award_authority
FOR EACH ROW EXECUTE FUNCTION sw_training.reject_qualification_award_authority_mutation();
CREATE TRIGGER qualification_award_authority_no_truncate
BEFORE TRUNCATE ON sw_training.qualification_award_authority
FOR EACH STATEMENT EXECUTE FUNCTION sw_training.reject_qualification_award_authority_mutation();

CREATE FUNCTION sw_training.require_authorised_bp32_award_for_bp06()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $bp32$
DECLARE
  v_award sw_training.qualification_award_authority%ROWTYPE;
BEGIN
  IF NEW.verification_status<>'verified' THEN
    RETURN NEW;
  END IF;

  SELECT a.* INTO v_award
  FROM sw_training.qualification_award_authority a
  WHERE a.award_ref=NEW.source_ref
    AND a.personnel_id=NEW.personnel_id
    AND a.qualification_ref=NEW.qualification_ref
    AND a.qualification_version=NEW.qualification_version
    AND a.issuer_ref=NEW.issuer_ref
    AND a.effective_from_tick=NEW.effective_from_tick
    AND a.valid_to_tick IS NOT DISTINCT FROM NEW.valid_to_tick;

  IF NOT FOUND OR NOT sw_governance.decision_authorises(
    v_award.authority_decision_ref,v_award.approver_ref,'qualification_award',
    'qualification',v_award.qualification_ref,NEW.effective_from_tick
  ) THEN
    RAISE EXCEPTION 'BP06 cannot accept a verified qualification without a matching BP32 award and effective BP30 approval';
  END IF;
  RETURN NEW;
END
$bp32$;

CREATE TRIGGER personnel_qualification_requires_bp32_award
BEFORE INSERT ON sw_police.personnel_qualification_reference
FOR EACH ROW EXECUTE FUNCTION sw_training.require_authorised_bp32_award_for_bp06();

REVOKE ALL ON sw_training.qualification_award_authority
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_training.validate_qualification_award_authority(),
  sw_training.reject_qualification_award_authority_mutation(),
  sw_training.require_authorised_bp32_award_for_bp06()
  FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMIT;
