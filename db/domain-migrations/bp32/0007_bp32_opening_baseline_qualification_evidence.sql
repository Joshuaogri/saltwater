-- BP32 one-time opening-baseline evidence path.
-- It records fictional pre-game establishment evidence, never a fabricated assessment pass.
-- Ordinary gameplay awards remain gated by the existing passing-assessment record.
BEGIN;

CREATE TABLE sw_training.opening_baseline_qualification_evidence (
  evidence_ref text PRIMARY KEY
    CHECK(evidence_ref ~ '^BP32:OPENING-BASELINE:EVIDENCE:[A-Z0-9:_-]{2,160}$'),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  qualification_ref text NOT NULL
    CHECK(qualification_ref ~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'),
  qualification_version text NOT NULL
    CHECK(length(btrim(qualification_version)) BETWEEN 1 AND 40),
  award_decision_ref text NOT NULL
    REFERENCES sw_governance.governance_decision(decision_id),
  provenance text NOT NULL DEFAULT 'opening_baseline'
    CHECK(provenance='opening_baseline'),
  effective_tick bigint NOT NULL CHECK(effective_tick=0),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 160),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 180),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(personnel_id,qualification_ref,qualification_version,effective_tick)
);

CREATE FUNCTION sw_training.reject_opening_baseline_qualification_evidence_mutation()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'opening-baseline qualification evidence is append-only';
END
$guard$;

CREATE TRIGGER opening_baseline_qualification_evidence_immutable
BEFORE UPDATE OR DELETE ON sw_training.opening_baseline_qualification_evidence
FOR EACH ROW EXECUTE FUNCTION sw_training.reject_opening_baseline_qualification_evidence_mutation();

CREATE TRIGGER opening_baseline_qualification_evidence_no_truncate
BEFORE TRUNCATE ON sw_training.opening_baseline_qualification_evidence
FOR EACH STATEMENT EXECUTE FUNCTION sw_training.reject_opening_baseline_qualification_evidence_mutation();

CREATE FUNCTION sw_training.record_opening_baseline_qualification_evidence(
  p_evidence_ref text,
  p_personnel_id uuid,
  p_qualification_ref text,
  p_qualification_version text,
  p_award_decision_ref text,
  p_actor_ref text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance,sw_runtime,sw_police
AS $opening_evidence$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_old sw_training.opening_baseline_qualification_evidence%ROWTYPE;
BEGIN
  IF p_evidence_ref IS NULL
     OR p_evidence_ref !~ '^BP32:OPENING-BASELINE:EVIDENCE:[A-Z0-9:_-]{2,160}$'
     OR p_personnel_id IS NULL
     OR p_qualification_ref IS NULL
     OR p_qualification_ref !~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'
     OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
     OR p_award_decision_ref IS NULL
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 160
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 3 AND 200
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 8 AND 180
  THEN
    RAISE EXCEPTION 'invalid BP32 opening-baseline qualification evidence request';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.world_tick<>0 THEN
    RAISE EXCEPTION 'opening-baseline qualification evidence is permitted only at running player-present tick zero';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel p WHERE p.personnel_id=p_personnel_id
  ) THEN
    RAISE EXCEPTION 'opening-baseline qualification evidence recipient is not canonical personnel';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_definition d
    WHERE d.qualification_ref=p_qualification_ref
      AND d.qualification_version=p_qualification_version
      AND d.effective_from_tick=0
      AND d.approval_decision_ref IS NOT NULL
      AND sw_governance.decision_authorises(
        d.approval_decision_ref,d.approver_ref,'qualification_definition',
        'qualification',p_qualification_ref,0
      )
  ) THEN
    RAISE EXCEPTION 'opening-baseline evidence requires a current BP30-approved qualification definition';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_award_decision_ref,p_actor_ref,'qualification_award',
    'qualification',p_qualification_ref,0
  ) THEN
    RAISE EXCEPTION 'opening-baseline evidence requires the matching BP30 qualification-award decision';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP32:OPENING-EVIDENCE:'||p_idempotency_key,0));
  SELECT * INTO v_old
  FROM sw_training.opening_baseline_qualification_evidence
  WHERE evidence_ref=p_evidence_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_old.evidence_ref,v_old.personnel_id,v_old.qualification_ref,
           v_old.qualification_version,v_old.award_decision_ref,v_old.actor_ref,
           v_old.source_ref,v_old.idempotency_key)
       IS DISTINCT FROM
       ROW(p_evidence_ref,p_personnel_id,p_qualification_ref,
           p_qualification_version,p_award_decision_ref,p_actor_ref,
           p_source_ref,p_idempotency_key) THEN
      RAISE EXCEPTION 'opening-baseline qualification evidence replay conflicts with original evidence';
    END IF;
    RETURN v_old.evidence_ref;
  END IF;

  INSERT INTO sw_training.opening_baseline_qualification_evidence(
    evidence_ref,personnel_id,qualification_ref,qualification_version,
    award_decision_ref,provenance,effective_tick,actor_ref,source_ref,idempotency_key
  ) VALUES(
    p_evidence_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
    p_award_decision_ref,'opening_baseline',0,p_actor_ref,p_source_ref,p_idempotency_key
  );
  RETURN p_evidence_ref;
END
$opening_evidence$;

CREATE OR REPLACE FUNCTION sw_training.require_passing_bp32_assessment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $bp32_assessment_gate$
BEGIN
  IF EXISTS(
    SELECT 1 FROM sw_training.qualification_assessment_outcome a
    WHERE a.assessment_ref=NEW.evidence_ref
      AND a.personnel_id=NEW.personnel_id
      AND a.qualification_ref=NEW.qualification_ref
      AND a.qualification_version=NEW.qualification_version
      AND a.outcome='pass'
      AND a.assessed_tick<=NEW.effective_from_tick
  ) THEN
    RETURN NEW;
  END IF;

  IF NEW.effective_from_tick=0 AND EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence e
    WHERE e.evidence_ref=NEW.evidence_ref
      AND e.personnel_id=NEW.personnel_id
      AND e.qualification_ref=NEW.qualification_ref
      AND e.qualification_version=NEW.qualification_version
      AND e.award_decision_ref=NEW.authority_decision_ref
      AND e.provenance='opening_baseline'
      AND e.effective_tick=0
      AND sw_governance.decision_authorises(
        e.award_decision_ref,NEW.approver_ref,'qualification_award',
        'qualification',NEW.qualification_ref,0
      )
  ) THEN
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'BP32 award requires either a matching passing assessment or a separately approved tick-zero opening-baseline evidence record';
END
$bp32_assessment_gate$;

REVOKE ALL ON sw_training.opening_baseline_qualification_evidence
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_training.reject_opening_baseline_qualification_evidence_mutation(),
  sw_training.record_opening_baseline_qualification_evidence(text,uuid,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_training.opening_baseline_qualification_evidence
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.record_opening_baseline_qualification_evidence(
  text,uuid,text,text,text,text,text,text
) TO sw_game_command;

COMMIT;
