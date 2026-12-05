-- BP32 assessment recording requires a current BP30 assessor authorisation.
-- The authority decision is scoped to the exact qualification; no assessor standards are invented.
BEGIN;

ALTER TABLE sw_training.qualification_assessment_outcome
  ADD COLUMN assessment_authority_decision_ref text NOT NULL
  REFERENCES sw_governance.governance_decision(decision_id);

DROP FUNCTION sw_training.record_qualification_assessment_outcome(
 text,uuid,text,text,text,bigint,text,text,text,text,text,text
);

CREATE FUNCTION sw_training.record_qualification_assessment_outcome(
 p_assessment_ref text,p_personnel_id uuid,p_qualification_ref text,
 p_qualification_version text,p_outcome text,p_assessed_tick bigint,
 p_assessor_ref text,p_assessment_authority_decision_ref text,
 p_assessment_method_ref text,p_evidence_source_ref text,
 p_assessment_summary text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_runtime,sw_police,sw_governance
AS $bp32_assessment$
DECLARE v_tick bigint; v_old sw_training.qualification_assessment_outcome%ROWTYPE;
BEGIN
 IF p_assessment_ref IS NULL OR p_assessment_ref !~ '^BP32:ASSESS:[A-Z0-9:_-]{2,140}$'
 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR p_outcome NOT IN ('pass','fail','deferred')
 OR p_assessed_tick IS NULL OR p_assessed_tick<0
 OR length(btrim(coalesce(p_assessor_ref,''))) NOT BETWEEN 3 AND 160
 OR length(btrim(coalesce(p_assessment_authority_decision_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_assessment_method_ref,''))) NOT BETWEEN 3 AND 160
 OR length(btrim(coalesce(p_evidence_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_assessment_summary,''))) NOT BETWEEN 20 AND 2000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification assessment outcome';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present;
 IF p_assessed_tick<>v_tick THEN
   RAISE EXCEPTION 'BP32 assessment must be recorded at the current simulation tick';
 END IF;
 IF NOT sw_governance.decision_authorises(
   p_assessment_authority_decision_ref,p_assessor_ref,'qualification_assessment',
   'qualification',p_qualification_ref,p_assessed_tick
 ) THEN
   RAISE EXCEPTION 'BP32 assessment requires effective BP30 qualification_assessment authority for this qualification';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 assessment subject is not canonical police personnel'; END IF;
 PERFORM 1 FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND effective_from_tick<=p_assessed_tick
 AND (effective_to_tick IS NULL OR p_assessed_tick<effective_to_tick);
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 assessment requires an effective qualification definition'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:ASSESS:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_assessment_outcome
 WHERE assessment_ref=p_assessment_ref OR idempotency_key=p_idempotency_key;
 IF FOUND THEN
   IF ROW(v_old.assessment_ref,v_old.personnel_id,v_old.qualification_ref,
     v_old.qualification_version,v_old.outcome,v_old.assessed_tick,v_old.assessor_ref,
     v_old.assessment_authority_decision_ref,v_old.assessment_method_ref,
     v_old.evidence_source_ref,v_old.assessment_summary,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_assessment_ref,p_personnel_id,p_qualification_ref,
     p_qualification_version,p_outcome,p_assessed_tick,p_assessor_ref,
     p_assessment_authority_decision_ref,p_assessment_method_ref,p_evidence_source_ref,
     p_assessment_summary,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 assessment idempotency replay conflicts with original';
   END IF;
   RETURN v_old.assessment_ref;
 END IF;
 INSERT INTO sw_training.qualification_assessment_outcome(
  assessment_ref,personnel_id,qualification_ref,qualification_version,outcome,
  assessed_tick,assessor_ref,assessment_authority_decision_ref,assessment_method_ref,
  evidence_source_ref,assessment_summary,source_ref,idempotency_key
 ) VALUES(p_assessment_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
  p_outcome,p_assessed_tick,p_assessor_ref,p_assessment_authority_decision_ref,
  p_assessment_method_ref,p_evidence_source_ref,p_assessment_summary,p_source_ref,p_idempotency_key);
 RETURN p_assessment_ref;
END
$bp32_assessment$;

REVOKE ALL ON FUNCTION sw_training.record_qualification_assessment_outcome(
 text,uuid,text,text,text,bigint,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_qualification_assessment_outcome(
 text,uuid,text,text,text,bigint,text,text,text,text,text,text,text
) TO sw_game_command;

COMMIT;
