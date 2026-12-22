-- Tighten BP06-to-BP32 binding: exact award, approval, approver and definition must match.
BEGIN;

CREATE OR REPLACE FUNCTION sw_training.require_authorised_bp32_award_for_bp06()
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
  JOIN sw_training.qualification_definition d
    ON d.qualification_ref=a.qualification_ref
   AND d.qualification_version=a.qualification_version
   AND d.issuer_ref=a.issuer_ref
  WHERE a.award_ref=NEW.source_ref
    AND a.personnel_id=NEW.personnel_id
    AND a.qualification_ref=NEW.qualification_ref
    AND a.qualification_version=NEW.qualification_version
    AND a.issuer_ref=NEW.issuer_ref
    AND a.approver_ref=NEW.actor_ref
    AND a.authority_decision_ref=NEW.authority_ref
    AND a.effective_from_tick=NEW.effective_from_tick
    AND a.valid_to_tick IS NOT DISTINCT FROM NEW.valid_to_tick
    AND d.effective_from_tick<=NEW.effective_from_tick
    AND (d.effective_to_tick IS NULL OR NEW.effective_from_tick<d.effective_to_tick);

  IF NOT FOUND
     OR NOT sw_governance.decision_authorises(
       v_award.authority_decision_ref,v_award.approver_ref,'qualification_award',
       'qualification',v_award.qualification_ref,NEW.effective_from_tick
     ) THEN
    RAISE EXCEPTION 'BP06 cannot accept a verified qualification without an exact matching BP32 award, definition and BP30 approval';
  END IF;
  RETURN NEW;
END
$bp32$;

REVOKE ALL ON FUNCTION sw_training.require_authorised_bp32_award_for_bp06()
 FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMIT;
