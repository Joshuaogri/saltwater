-- BP32 controlled, versioned qualification definitions and evidence-backed awards.
-- No definitions or awards are seeded; each requires an effective BP30 decision.
BEGIN;

CREATE TABLE sw_training.qualification_definition (
  qualification_ref text NOT NULL CHECK(qualification_ref ~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'),
  qualification_version text NOT NULL CHECK(length(btrim(qualification_version)) BETWEEN 1 AND 40),
  qualification_title text NOT NULL CHECK(length(btrim(qualification_title)) BETWEEN 3 AND 160),
  issuer_ref text NOT NULL CHECK(length(btrim(issuer_ref)) BETWEEN 1 AND 160),
  standard_payload jsonb NOT NULL CHECK(jsonb_typeof(standard_payload)='object'),
  approval_decision_ref text NOT NULL REFERENCES sw_governance.governance_decision(decision_id),
  approver_ref text NOT NULL,
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(qualification_ref,qualification_version),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(btrim(approver_ref)) BETWEEN 1 AND 120)
);

CREATE TRIGGER qualification_definition_immutable
BEFORE UPDATE OR DELETE ON sw_training.qualification_definition
FOR EACH ROW EXECUTE FUNCTION sw_training.reject_qualification_award_authority_mutation();
CREATE TRIGGER qualification_definition_no_truncate
BEFORE TRUNCATE ON sw_training.qualification_definition
FOR EACH STATEMENT EXECUTE FUNCTION sw_training.reject_qualification_award_authority_mutation();

CREATE FUNCTION sw_training.register_qualification_definition(
 p_qualification_ref text,p_qualification_version text,p_title text,p_issuer_ref text,
 p_standard_payload jsonb,p_approval_decision_ref text,p_approver_ref text,
 p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $bp32_definition$
DECLARE v_existing sw_training.qualification_definition%ROWTYPE;
BEGIN
 IF p_qualification_ref !~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_title,''))) NOT BETWEEN 3 AND 160
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR jsonb_typeof(p_standard_payload) IS DISTINCT FROM 'object'
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200 THEN
   RAISE EXCEPTION 'invalid BP32 qualification definition request';
 END IF;
 IF NOT sw_governance.decision_authorises(
   p_approval_decision_ref,p_approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN
   RAISE EXCEPTION 'BP32 definition requires effective BP30 qualification_definition approval';
 END IF;
 SELECT * INTO v_existing FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version;
 IF FOUND THEN
   IF ROW(v_existing.qualification_title,v_existing.issuer_ref,v_existing.standard_payload,
     v_existing.approval_decision_ref,v_existing.approver_ref,v_existing.effective_from_tick,
     v_existing.effective_to_tick,v_existing.source_ref)
    IS DISTINCT FROM ROW(p_title,p_issuer_ref,p_standard_payload,p_approval_decision_ref,
     p_approver_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref) THEN
     RAISE EXCEPTION 'BP32 qualification definition version conflicts with existing record';
   END IF;
   RETURN p_qualification_ref||':'||p_qualification_version;
 END IF;
 INSERT INTO sw_training.qualification_definition(
  qualification_ref,qualification_version,qualification_title,issuer_ref,standard_payload,
  approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
 ) VALUES(p_qualification_ref,p_qualification_version,p_title,p_issuer_ref,p_standard_payload,
  p_approval_decision_ref,p_approver_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref);
 RETURN p_qualification_ref||':'||p_qualification_version;
END
$bp32_definition$;

CREATE FUNCTION sw_training.record_qualification_award(
 p_award_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
 p_issuer_ref text,p_award_decision_ref text,p_approver_ref text,p_effective_from_tick bigint,
 p_valid_to_tick bigint,p_evidence_ref text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance,sw_runtime,sw_police
AS $bp32_award$
DECLARE v_def sw_training.qualification_definition%ROWTYPE;
 v_old sw_training.qualification_award_authority%ROWTYPE;
 v_tick bigint;
BEGIN
 IF p_award_ref IS NULL OR p_award_ref !~ '^BP32:[A-Z0-9:_-]{2,150}$'
 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$bp32_award$;

CREATE VIEW sw_training.qualification_definition_read
WITH (security_barrier=true) AS
SELECT qualification_ref,qualification_version,qualification_title,issuer_ref,
 standard_payload,approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
FROM sw_training.qualification_definition;

REVOKE ALL ON sw_training.qualification_definition FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT SELECT ON sw_training.qualification_definition_read TO sw_game_readonly,sw_game_command;

COMMIT;

 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$bp32_award$;

CREATE VIEW sw_training.qualification_definition_read
WITH (security_barrier=true) AS
SELECT qualification_ref,qualification_version,qualification_title,issuer_ref,
 standard_payload,approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
FROM sw_training.qualification_definition;

REVOKE ALL ON sw_training.qualification_definition FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT SELECT ON sw_training.qualification_definition_read TO sw_game_readonly,sw_game_command;

COMMIT;

 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$bp32_award$;

CREATE VIEW sw_training.qualification_definition_read
WITH (security_barrier=true) AS
SELECT qualification_ref,qualification_version,qualification_title,issuer_ref,
 standard_payload,approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
FROM sw_training.qualification_definition;

REVOKE ALL ON sw_training.qualification_definition FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT SELECT ON sw_training.qualification_definition_read TO sw_game_readonly,sw_game_command;

COMMIT;

 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$bp32_award$;

CREATE VIEW sw_training.qualification_definition_read
WITH (security_barrier=true) AS
SELECT qualification_ref,qualification_version,qualification_title,issuer_ref,
 standard_payload,approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
FROM sw_training.qualification_definition;

REVOKE ALL ON sw_training.qualification_definition FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT SELECT ON sw_training.qualification_definition_read TO sw_game_readonly,sw_game_command;

COMMIT;

 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$bp32_award$;

CREATE VIEW sw_training.qualification_definition_read
WITH (security_barrier=true) AS
SELECT qualification_ref,qualification_version,qualification_title,issuer_ref,
 standard_payload,approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
FROM sw_training.qualification_definition;

REVOKE ALL ON sw_training.qualification_definition FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT SELECT ON sw_training.qualification_definition_read TO sw_game_readonly,sw_game_command;

COMMIT;

 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$bp32_award$;

CREATE VIEW sw_training.qualification_definition_read
WITH (security_barrier=true) AS
SELECT qualification_ref,qualification_version,qualification_title,issuer_ref,
 standard_payload,approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
FROM sw_training.qualification_definition;

REVOKE ALL ON sw_training.qualification_definition FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT SELECT ON sw_training.qualification_definition_read TO sw_game_readonly,sw_game_command;

COMMIT;

 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$bp32_award$;

CREATE VIEW sw_training.qualification_definition_read
WITH (security_barrier=true) AS
SELECT qualification_ref,qualification_version,qualification_title,issuer_ref,
 standard_payload,approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
FROM sw_training.qualification_definition;

REVOKE ALL ON sw_training.qualification_definition FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT SELECT ON sw_training.qualification_definition_read TO sw_game_readonly,sw_game_command;

COMMIT;

 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$bp32_award$;

CREATE VIEW sw_training.qualification_definition_read
WITH (security_barrier=true) AS
SELECT qualification_ref,qualification_version,qualification_title,issuer_ref,
 standard_payload,approval_decision_ref,approver_ref,effective_from_tick,effective_to_tick,source_ref
FROM sw_training.qualification_definition;

REVOKE ALL ON sw_training.qualification_definition FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
 sw_training.record_qualification_award(text,uuid,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT SELECT ON sw_training.qualification_definition_read TO sw_game_readonly,sw_game_command;

COMMIT;
