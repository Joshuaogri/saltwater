-- CAREER-006: an NPC cannot complete probation without an explicit,
-- evidence-referenced NPC Director review recorded at the current simulation tick.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_police.career_episode') IS NULL
     OR to_regclass('sw_police.career_event') IS NULL
     OR to_regclass('sw_police.personnel') IS NULL
     OR to_regclass('sw_police.personnel_service_current') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL THEN
    RAISE EXCEPTION 'CAREER-006 requires the existing BP06/BP07 career and event records';
  END IF;
END
$preflight$;

INSERT INTO sw_core.event_type(event_code,description)
VALUES('CAREER_PROBATION_REVIEW_RECORDED','NPC Director records an evidence-referenced probation review')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.career_probation_review (
  probation_review_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  career_id uuid NOT NULL REFERENCES sw_police.career_episode(career_id),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  review_outcome text NOT NULL CHECK(review_outcome='confirm'),
  review_tick bigint NOT NULL CHECK(review_tick>=0),
  reviewer_ref text NOT NULL CHECK(reviewer_ref='npc:director'),
  authority_ref text NOT NULL CHECK(authority_ref='NPC-DIRECTOR:CAREER-REVIEW'),
  evidence_ref text NOT NULL CHECK(length(btrim(evidence_ref)) BETWEEN 5 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX career_probation_review_current_idx
  ON sw_police.career_probation_review(career_id,review_tick DESC,probation_review_id DESC);

CREATE FUNCTION sw_police.reject_probation_review_mutation()
RETURNS trigger LANGUAGE plpgsql AS $review$
BEGIN
  RAISE EXCEPTION 'career probation reviews are append-only; record a new review event';
END
$review$;
CREATE TRIGGER career_probation_review_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_probation_review
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_probation_review_mutation();

CREATE FUNCTION sw_police.record_npc_probation_review(
  p_career_id uuid,
  p_review_tick bigint,
  p_evidence_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $record_review$
DECLARE
  v_career sw_police.career_episode%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_probation_review%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_review_id bigint;
BEGIN
  IF p_career_id IS NULL
     OR p_review_tick IS NULL OR p_review_tick<0
     OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 5 AND 200
     OR p_evidence_ref !~ '^(BP07|BP32):'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 8 AND 180
     OR p_source_ref NOT LIKE 'BP07:PROBATION-REVIEW:%'
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'probation review requires an evidence reference and complete bounded provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp07:probation-review:'||p_idempotency_key,0)
  );
  SELECT * INTO v_existing FROM sw_police.career_probation_review
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.career_id<>p_career_id
       OR v_existing.review_tick<>p_review_tick
       OR v_existing.evidence_ref<>p_evidence_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'probation review idempotency key conflicts with a different review';
    END IF;
    RETURN v_existing.probation_review_id;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'probation review requires a running, player-present simulation';
  END IF;
  IF p_review_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'probation review must be recorded at the current simulation tick';
  END IF;

  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE career_id=p_career_id AND player_id IS NULL
    AND career_status='active' AND career_stage='probationary'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'probation review requires an active NPC probationary career';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_career.personnel_id
      AND service_state='probationary'
  ) THEN
    RAISE EXCEPTION 'probation review requires matching active BP06 probationary service';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_PROBATION_REVIEW_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',
    (SELECT person_id FROM sw_police.personnel WHERE personnel_id=v_career.personnel_id),
    p_source_ref,
    jsonb_build_object(
      'operation','npc_probation_review_recorded',
      'career_id',p_career_id,
      'personnel_id',v_career.personnel_id,
      'review_outcome','confirm',
      'review_tick',p_review_tick,
      'reviewer_ref','npc:director',
      'authority_ref','NPC-DIRECTOR:CAREER-REVIEW',
      'evidence_ref',p_evidence_ref,
      'reason',p_reason
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_probation_review(
    career_id,personnel_id,review_outcome,review_tick,reviewer_ref,
    authority_ref,evidence_ref,reason,source_event_id,source_ref,idempotency_key
  ) VALUES (
    p_career_id,v_career.personnel_id,'confirm',p_review_tick,'npc:director',
    'NPC-DIRECTOR:CAREER-REVIEW',p_evidence_ref,p_reason,v_event_id,p_source_ref,p_idempotency_key
  ) RETURNING probation_review_id INTO v_review_id;

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,prior_stage,resulting_stage,
    prior_status,resulting_status,effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    v_event_id,p_career_id,v_career.personnel_id,'probation_reviewed',
    'probationary','probationary','active','active',p_review_tick,
    'npc:director','NPC-DIRECTOR:CAREER-REVIEW',p_source_ref,p_reason
  );

  RETURN v_review_id;
END
$record_review$;

CREATE FUNCTION sw_police.guard_probation_confirmation_review()
RETURNS trigger LANGUAGE plpgsql AS $confirmation$
DECLARE
  v_review sw_police.career_probation_review%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
BEGIN
  IF OLD.career_stage='probationary' AND NEW.career_stage='established' THEN
    SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
    SELECT * INTO v_review FROM sw_police.career_probation_review
    WHERE career_id=NEW.career_id
    ORDER BY review_tick DESC,probation_review_id DESC LIMIT 1;
    IF NOT FOUND
       OR v_review.review_outcome<>'confirm'
       OR v_review.personnel_id<>NEW.personnel_id
       OR v_review.review_tick>v_runtime.world_tick
       OR v_review.reviewer_ref<>'npc:director'
       OR v_review.authority_ref<>'NPC-DIRECTOR:CAREER-REVIEW'
       OR nullif(btrim(v_review.evidence_ref),'') IS NULL THEN
      RAISE EXCEPTION 'NPC probation confirmation requires an authorised, evidence-referenced probation review';
    END IF;
  END IF;
  RETURN NEW;
END
$confirmation$;
CREATE TRIGGER career_probation_confirmation_review_gate
BEFORE UPDATE OF career_stage ON sw_police.career_episode
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_probation_confirmation_review();

REVOKE ALL ON FUNCTION sw_police.record_npc_probation_review(uuid,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_npc_probation_review(uuid,bigint,text,text,text,text)
  TO sw_game_command;
REVOKE ALL ON TABLE sw_police.career_probation_review FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMIT;
