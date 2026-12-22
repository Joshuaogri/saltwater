-- Publish an already-authorised BP32 award into BP06 without caller-supplied qualification claims.
BEGIN;

CREATE FUNCTION sw_training.publish_qualification_award_to_bp06(
 p_award_ref text,
 p_reason text,
 p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance,sw_police
AS $bp32_publish$
DECLARE
 v_award sw_training.qualification_award_authority%ROWTYPE;
 v_definition sw_training.qualification_definition%ROWTYPE;
 v_record_id bigint;
BEGIN
 IF p_award_ref IS NULL OR p_award_ref !~ '^BP32:[A-Z0-9:_-]{2,150}$'
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
   RAISE EXCEPTION 'BP32 award publication requires a valid award reference, reason and idempotency key';
 END IF;

 SELECT * INTO STRICT v_award
 FROM sw_training.qualification_award_authority
 WHERE award_ref=p_award_ref;

 SELECT * INTO STRICT v_definition
 FROM sw_training.qualification_definition
 WHERE qualification_ref=v_award.qualification_ref
 AND qualification_version=v_award.qualification_version
 AND issuer_ref=v_award.issuer_ref
 AND effective_from_tick<=v_award.effective_from_tick
 AND (effective_to_tick IS NULL OR v_award.effective_from_tick<effective_to_tick);

 IF NOT sw_governance.decision_authorises(
   v_definition.approval_decision_ref,v_definition.approver_ref,
   'qualification_definition','qualification',v_award.qualification_ref,
   v_award.effective_from_tick
 ) OR NOT sw_governance.decision_authorises(
   v_award.authority_decision_ref,v_award.approver_ref,
   'qualification_award','qualification',v_award.qualification_ref,
   v_award.effective_from_tick
 ) THEN
   RAISE EXCEPTION 'BP32 award or its qualification definition lacks current BP30 approval';
 END IF;

 v_record_id:=sw_police.record_personnel_qualification_reference(
   v_award.personnel_id,
   v_award.qualification_ref,
   v_award.qualification_version,
   v_award.issuer_ref,
   'verified',
   v_award.effective_from_tick,
   v_award.valid_to_tick,
   v_award.approver_ref,
   v_award.authority_decision_ref,
   p_reason,
   v_award.award_ref,
   p_idempotency_key
 );
 RETURN v_record_id;
END
$bp32_publish$;

REVOKE ALL ON FUNCTION sw_training.publish_qualification_award_to_bp06(text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.publish_qualification_award_to_bp06(text,text,text)
 TO sw_game_command;

COMMIT;
