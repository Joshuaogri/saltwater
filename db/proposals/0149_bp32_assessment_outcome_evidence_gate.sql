-- BP32 structured assessment-outcome evidence required before a qualification award.
-- This records sourced NPC assessment outcomes; it does not seed standards, assessors or awards.
BEGIN;

CREATE TABLE sw_training.qualification_assessment_outcome (
  assessment_ref text PRIMARY KEY CHECK(assessment_ref ~ '^BP32:ASSESS:[A-Z0-9:_-]{2,140}$'),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  outcome text NOT NULL CHECK(outcome IN ('pass','fail','deferred')),
  assessed_tick bigint NOT NULL CHECK(assessed_tick>=0),
  assessor_ref text NOT NULL CHECK(length(btrim(assessor_ref)) BETWEEN 3 AND 160),
  assessment_method_ref text NOT NULL CHECK(length(btrim(assessment_method_ref)) BETWEEN 3 AND 160),
  evidence_source_ref text NOT NULL CHECK(length(btrim(evidence_source_ref)) BETWEEN 3 AND 200),
  assessment_summary text NOT NULL CHECK(length(btrim(assessment_summary)) BETWEEN 20 AND 2000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 160),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY(qualification_ref,qualification_version)
    REFERENCES sw_training.qualification_definition(qualification_ref,qualification_version)
);

CREATE FUNCTION sw_training.reject_assessment_outcome_mutation()
RETURNS trigger LANGUAGE plpgsql
AS $bp32_assessment_immutable$
BEGIN
  RAISE EXCEPTION 'BP32 assessment outcomes are append-only';
END
$bp32_assessment_immutable$;

CREATE TRIGGER qualification_assessment_outcome_immutable
BEFORE UPDATE OR DELETE ON sw_training.qualification_assessment_outcome
FOR EACH ROW EXECUTE FUNCTION sw_training.reject_assessment_outcome_mutation();
CREATE TRIGGER qualification_assessment_outcome_no_truncate
BEFORE TRUNCATE ON sw_training.qualification_assessment_outcome
FOR EACH STATEMENT EXECUTE FUNCTION sw_training.reject_assessment_outcome_mutation();

CREATE FUNCTION sw_training.record_qualification_assessment_outcome(
 p_assessment_ref text,p_personnel_id uuid,p_qualification_ref text,
 p_qualification_version text,p_outcome text,p_assessed_tick bigint,
 p_assessor_ref text,p_assessment_method_ref text,p_evidence_source_ref text,
 p_assessment_summary text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_runtime,sw_police
AS $bp32_assessment$
DECLARE v_tick bigint; v_old sw_training.qualification_assessment_outcome%ROWTYPE;
BEGIN
 IF p_assessment_ref !~ '^BP32:ASSESS:[A-Z0-9:_-]{2,140}$'
 OR p_personnel_id IS NULL OR p_outcome NOT IN ('pass','fail','deferred')
 OR p_assessed_tick IS NULL OR p_assessed_tick<0
 OR length(btrim(coalesce(p_assessor_ref,''))) NOT BETWEEN 3 AND 160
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
     v_old.assessment_method_ref,v_old.evidence_source_ref,v_old.assessment_summary,
     v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_assessment_ref,p_personnel_id,p_qualification_ref,
     p_qualification_version,p_outcome,p_assessed_tick,p_assessor_ref,
     p_assessment_method_ref,p_evidence_source_ref,p_assessment_summary,
     p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 assessment idempotency replay conflicts with original';
   END IF;
   RETURN v_old.assessment_ref;
 END IF;
 INSERT INTO sw_training.qualification_assessment_outcome(
  assessment_ref,personnel_id,qualification_ref,qualification_version,outcome,
  assessed_tick,assessor_ref,assessment_method_ref,evidence_source_ref,
  assessment_summary,source_ref,idempotency_key
 ) VALUES(p_assessment_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
  p_outcome,p_assessed_tick,p_assessor_ref,p_assessment_method_ref,
  p_evidence_source_ref,p_assessment_summary,p_source_ref,p_idempotency_key);
 RETURN p_assessment_ref;
END
$bp32_assessment$;

CREATE FUNCTION sw_training.require_passing_bp32_assessment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_assessment_gate$
BEGIN
 IF NOT EXISTS(
   SELECT 1 FROM sw_training.qualification_assessment_outcome a
   WHERE a.assessment_ref=NEW.evidence_ref
     AND a.personnel_id=NEW.personnel_id
     AND a.qualification_ref=NEW.qualification_ref
     AND a.qualification_version=NEW.qualification_version
     AND a.outcome='pass'
     AND a.assessed_tick<=NEW.effective_from_tick
 ) THEN
   RAISE EXCEPTION 'BP32 award requires a matching passing assessment outcome; evidence_ref must be its BP32 assessment reference';
 END IF;
 RETURN NEW;
END
$bp32_assessment_gate$;

CREATE TRIGGER qualification_award_requires_passing_assessment
BEFORE INSERT ON sw_training.qualification_award_authority
FOR EACH ROW EXECUTE FUNCTION sw_training.require_passing_bp32_assessment();

REVOKE ALL ON sw_training.qualification_assessment_outcome FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_qualification_assessment_outcome(
 text,uuid,text,text,text,bigint,text,text,text,text,text,text
) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_qualification_assessment_outcome(
 text,uuid,text,text,text,bigint,text,text,text,text,text,text
) TO sw_game_command;

COMMIT;
