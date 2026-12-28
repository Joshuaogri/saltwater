-- BP33 owner migration 0015 (promoted from 0288_bp33_civilian_candidate_evidence.sql).
-- One register covers verified occupation experience and civilian qualifications.
-- Proposal only; disposable PostgreSQL verification is required before any deployment.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_hr.employment') IS NULL OR to_regclass('sw_people.person') IS NULL THEN
    RAISE EXCEPTION 'BP33 candidate evidence requires canonical BP03 people and BP33 HR';
  END IF;
  IF to_regclass('sw_hr.civilian_candidate_evidence') IS NOT NULL THEN
    RAISE EXCEPTION 'BP33 candidate evidence register already exists; reconcile first';
  END IF;
END
$preflight$;

CREATE TABLE sw_hr.civilian_candidate_evidence (
  evidence_id text PRIMARY KEY CHECK (length(btrim(evidence_id)) BETWEEN 1 AND 120),
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  occupation_id text NOT NULL CHECK (occupation_id ~ '^OCC-[A-Z]{3}-[0-9]{3}$'),
  evidence_kind text NOT NULL CHECK (evidence_kind IN ('experience','qualification')),
  years_experience numeric(6,2),
  qualification_ref text,
  verification_status text NOT NULL CHECK (verification_status IN ('pending','verified','rejected')),
  evidence_ref text NOT NULL CHECK (length(btrim(evidence_ref)) BETWEEN 1 AND 240),
  evidence_class text NOT NULL CHECK (evidence_class IN (
    'source_documented','generated_fictional_canon','gameplay_action'
  )),
  recorded_tick bigint NOT NULL CHECK (recorded_tick >= 0),
  recorded_by text NOT NULL CHECK (recorded_by LIKE 'npc-director:%'),
  decision_tick bigint,
  decided_by text,
  decision_reason text,
  supersedes_evidence_id text REFERENCES sw_hr.civilian_candidate_evidence(evidence_id),
  idempotency_key text NOT NULL UNIQUE CHECK (length(btrim(idempotency_key)) BETWEEN 1 AND 160),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (
    (evidence_kind='experience' AND years_experience IS NOT NULL
      AND years_experience >= 0 AND years_experience <= 80
      AND qualification_ref IS NULL)
    OR
    (evidence_kind='qualification' AND years_experience IS NULL
      AND qualification_ref IS NOT NULL
      AND length(btrim(qualification_ref)) BETWEEN 1 AND 160)
  ),
  CHECK (
    (verification_status='pending' AND decision_tick IS NULL AND decided_by IS NULL
      AND decision_reason IS NULL)
    OR
    (verification_status IN ('verified','rejected') AND decision_tick IS NOT NULL
      AND decision_tick >= recorded_tick AND decided_by LIKE 'npc-director:%'
      AND decision_reason IS NOT NULL AND length(btrim(decision_reason)) BETWEEN 1 AND 240)
  )
);

CREATE INDEX civilian_candidate_evidence_lookup_idx
 ON sw_hr.civilian_candidate_evidence(person_id,occupation_id,evidence_kind,verification_status);

CREATE FUNCTION sw_hr.reject_civilian_candidate_evidence_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr AS $immutable$
BEGIN
  RAISE EXCEPTION 'BP33 candidate evidence is append-only; submit a sourced superseding record';
END
$immutable$;

CREATE TRIGGER civilian_candidate_evidence_immutable
 BEFORE UPDATE OR DELETE ON sw_hr.civilian_candidate_evidence
 FOR EACH ROW EXECUTE FUNCTION sw_hr.reject_civilian_candidate_evidence_mutation();

CREATE FUNCTION sw_hr.record_civilian_candidate_evidence(
 p_evidence_id text,p_person_id integer,p_occupation_id text,p_evidence_kind text,
 p_years_experience numeric,p_qualification_ref text,p_verification_status text,
 p_evidence_ref text,p_evidence_class text,p_recorded_tick bigint,p_recorded_by text,
 p_decision_tick bigint,p_decided_by text,p_decision_reason text,
 p_supersedes_evidence_id text,p_idempotency_key text
) RETURNS TABLE(evidence_id text,verification_status text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_people
AS $record$
DECLARE v_prior sw_hr.civilian_candidate_evidence%ROWTYPE;
BEGIN
 IF p_evidence_id IS NULL OR length(btrim(p_evidence_id)) NOT BETWEEN 1 AND 120
  OR p_person_id IS NULL OR p_person_id<=0
  OR p_occupation_id IS NULL OR p_occupation_id !~ '^OCC-[A-Z]{3}-[0-9]{3}$'
  OR p_evidence_kind IS NULL OR p_evidence_kind NOT IN ('experience','qualification')
  OR p_verification_status IS NULL OR p_verification_status NOT IN ('pending','verified','rejected')
  OR p_evidence_ref IS NULL OR length(btrim(p_evidence_ref)) NOT BETWEEN 1 AND 240
  OR p_evidence_class IS NULL OR p_evidence_class NOT IN ('source_documented','generated_fictional_canon','gameplay_action')
  OR p_recorded_tick IS NULL OR p_recorded_tick<0
  OR p_recorded_by IS NULL OR p_recorded_by NOT LIKE 'npc-director:%'
  OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 1 AND 160
 THEN RAISE EXCEPTION 'BP33 candidate evidence payload is invalid'; END IF;

 IF p_evidence_kind='experience' THEN
  IF p_years_experience IS NULL OR p_years_experience<0 OR p_years_experience>80
    OR p_qualification_ref IS NOT NULL THEN
   RAISE EXCEPTION 'experience evidence requires bounded years and no qualification reference';
  END IF;
 ELSE
  IF p_years_experience IS NOT NULL OR p_qualification_ref IS NULL
    OR length(btrim(p_qualification_ref)) NOT BETWEEN 1 AND 160 THEN
   RAISE EXCEPTION 'qualification evidence requires a qualification reference and no years';
  END IF;
 END IF;

 IF p_verification_status='pending' THEN
  IF p_decision_tick IS NOT NULL OR p_decided_by IS NOT NULL OR p_decision_reason IS NOT NULL THEN
   RAISE EXCEPTION 'pending evidence cannot contain a verification decision';
  END IF;
 ELSE
  IF p_decision_tick IS NULL OR p_decision_tick<p_recorded_tick
    OR p_decided_by IS NULL OR p_decided_by NOT LIKE 'npc-director:%'
    OR p_decision_reason IS NULL OR length(btrim(p_decision_reason)) NOT BETWEEN 1 AND 240 THEN
   RAISE EXCEPTION 'verified or rejected evidence requires a dated NPC Director decision';
  END IF;
 END IF;

 PERFORM 1 FROM sw_people.person WHERE person_id=p_person_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'candidate evidence person must already exist in BP03'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('bp33-candidate-evidence:'||p_idempotency_key,0));
 SELECT * INTO v_prior FROM sw_hr.civilian_candidate_evidence WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF ROW(v_prior.evidence_id,v_prior.person_id,v_prior.occupation_id,v_prior.evidence_kind,
    v_prior.years_experience,v_prior.qualification_ref,v_prior.verification_status,
    v_prior.evidence_ref,v_prior.evidence_class,v_prior.recorded_tick,v_prior.recorded_by,
    v_prior.decision_tick,v_prior.decided_by,v_prior.decision_reason,v_prior.supersedes_evidence_id)
   IS DISTINCT FROM
   ROW(p_evidence_id,p_person_id,p_occupation_id,p_evidence_kind,p_years_experience,
    p_qualification_ref,p_verification_status,p_evidence_ref,p_evidence_class,
    p_recorded_tick,p_recorded_by,p_decision_tick,p_decided_by,p_decision_reason,p_supersedes_evidence_id)
  THEN RAISE EXCEPTION 'candidate evidence idempotency replay conflicts with original'; END IF;
  RETURN QUERY SELECT v_prior.evidence_id,v_prior.verification_status,true;
  RETURN;
 END IF;

 IF p_supersedes_evidence_id IS NOT NULL AND NOT EXISTS (
   SELECT 1 FROM sw_hr.civilian_candidate_evidence old
   WHERE old.evidence_id=p_supersedes_evidence_id
     AND old.person_id=p_person_id AND old.occupation_id=p_occupation_id
     AND old.evidence_kind=p_evidence_kind
 ) THEN RAISE EXCEPTION 'superseded evidence must belong to the same person, occupation and evidence kind'; END IF;

 INSERT INTO sw_hr.civilian_candidate_evidence(
  evidence_id,person_id,occupation_id,evidence_kind,years_experience,qualification_ref,
  verification_status,evidence_ref,evidence_class,recorded_tick,recorded_by,
  decision_tick,decided_by,decision_reason,supersedes_evidence_id,idempotency_key
 ) VALUES (
  p_evidence_id,p_person_id,p_occupation_id,p_evidence_kind,p_years_experience,p_qualification_ref,
  p_verification_status,p_evidence_ref,p_evidence_class,p_recorded_tick,p_recorded_by,
  p_decision_tick,p_decided_by,p_decision_reason,p_supersedes_evidence_id,p_idempotency_key
 );
 RETURN QUERY SELECT p_evidence_id,p_verification_status,false;
END
$record$;

REVOKE ALL ON sw_hr.civilian_candidate_evidence FROM PUBLIC;
GRANT SELECT ON sw_hr.civilian_candidate_evidence TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_hr.reject_civilian_candidate_evidence_mutation() FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_hr.record_civilian_candidate_evidence(
 text,integer,text,text,numeric,text,text,text,text,bigint,text,bigint,text,text,text,text
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_hr.record_civilian_candidate_evidence(
 text,integer,text,text,numeric,text,text,text,text,bigint,text,bigint,text,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_hr.civilian_candidate_evidence IS
 'BP33 sourced civilian experience and qualification evidence for existing BP03 people. Pending and rejected records never satisfy hiring requirements; records are append-only.';
COMMIT;
