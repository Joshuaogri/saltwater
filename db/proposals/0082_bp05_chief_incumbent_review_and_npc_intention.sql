-- BP05 incumbent Chief term review and NPC career-intention evidence ledgers.
-- Append-only schema foundation. Controlled record writers are added in the next slice.
BEGIN;

CREATE TABLE sw_police.chief_term_review (
  review_id uuid PRIMARY KEY,
  term_id uuid NOT NULL REFERENCES sw_police.chief_term(term_id),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  reviewed_at_tick bigint NOT NULL CHECK (reviewed_at_tick >= 0),
  reviewer_ref text NOT NULL CHECK (length(btrim(reviewer_ref)) BETWEEN 1 AND 160),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX chief_term_review_history_idx
  ON sw_police.chief_term_review(term_id, reviewed_at_tick, review_id);

CREATE FUNCTION sw_police.guard_chief_term_review()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp05$
DECLARE
  v_term sw_police.chief_term%ROWTYPE;
BEGIN
  SELECT * INTO STRICT v_term
  FROM sw_police.chief_term
  WHERE term_id=NEW.term_id
  FOR SHARE;
  IF v_term.personnel_id<>NEW.personnel_id
     OR NEW.reviewed_at_tick<v_term.starts_at_tick
     OR NEW.reviewed_at_tick>=v_term.ends_at_tick_exclusive THEN
    RAISE EXCEPTION 'Chief review must belong to the term incumbent and fall inside that term';
  END IF;
  RETURN NEW;
END
$bp05$;
CREATE TRIGGER chief_term_review_guard
BEFORE INSERT ON sw_police.chief_term_review
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_chief_term_review();

CREATE TABLE sw_police.chief_term_review_dimension (
  review_id uuid NOT NULL REFERENCES sw_police.chief_term_review(review_id),
  dimension_code text NOT NULL CHECK (dimension_code IN (
    'command_leadership','operational_delivery','integrity_conduct',
    'decision_quality','staff_development_welfare','strategic_administrative_delivery'
  )),
  assessment text NOT NULL CHECK (assessment IN (
    'strong','satisfactory','needs_improvement','insufficient_evidence','not_applicable'
  )),
  evidence_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  evidence_note text NOT NULL CHECK (length(btrim(evidence_note)) BETWEEN 1 AND 1000),
  PRIMARY KEY (review_id, dimension_code),
  CHECK (dimension_code<>'integrity_conduct'
    OR assessment IN ('insufficient_evidence','not_applicable'))
);
CREATE INDEX chief_term_review_evidence_idx
  ON sw_police.chief_term_review_dimension(evidence_event_id);

CREATE TABLE sw_police.npc_career_intention (
  intention_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  intention text NOT NULL CHECK (intention IN (
    'willing_to_continue','intends_retirement','undecided'
  )),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick >= 0),
  effective_to_tick bigint,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (effective_to_tick IS NULL OR effective_to_tick>effective_from_tick)
);
CREATE INDEX npc_career_intention_history_idx
  ON sw_police.npc_career_intention(personnel_id,effective_from_tick,effective_to_tick);

CREATE FUNCTION sw_police.guard_npc_career_intention()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police,sw_player
AS $bp05$
DECLARE
  v_person_id integer;
BEGIN
  SELECT person_id INTO STRICT v_person_id
  FROM sw_police.personnel
  WHERE personnel_id=NEW.personnel_id
  FOR UPDATE;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_person_id) THEN
    RAISE EXCEPTION 'NPC career intention cannot be recorded for player-bound personnel';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.npc_career_intention prior
    WHERE prior.personnel_id=NEW.personnel_id
      AND int8range(prior.effective_from_tick,prior.effective_to_tick,'[)')
          && int8range(NEW.effective_from_tick,NEW.effective_to_tick,'[)')
  ) THEN
    RAISE EXCEPTION 'NPC career intention intervals cannot overlap';
  END IF;
  RETURN NEW;
END
$bp05$;
CREATE TRIGGER npc_career_intention_guard
BEFORE INSERT ON sw_police.npc_career_intention
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_npc_career_intention();

CREATE FUNCTION sw_police.reject_bp05_evidence_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog
AS $bp05$
BEGIN
  RAISE EXCEPTION '% is append-only; add a new review or intention record',TG_TABLE_NAME;
END
$bp05$;
CREATE TRIGGER chief_term_review_immutable
BEFORE UPDATE OR DELETE ON sw_police.chief_term_review
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp05_evidence_mutation();
CREATE TRIGGER chief_term_review_dimension_immutable
BEFORE UPDATE OR DELETE ON sw_police.chief_term_review_dimension
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp05_evidence_mutation();
CREATE TRIGGER npc_career_intention_immutable
BEFORE UPDATE OR DELETE ON sw_police.npc_career_intention
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp05_evidence_mutation();

CREATE VIEW sw_police.chief_term_review_completeness AS
SELECT r.review_id,r.term_id,r.personnel_id,r.reviewed_at_tick,
       count(d.dimension_code) AS recorded_dimensions,
       count(d.dimension_code)=6 AS is_complete
FROM sw_police.chief_term_review r
LEFT JOIN sw_police.chief_term_review_dimension d USING(review_id)
GROUP BY r.review_id,r.term_id,r.personnel_id,r.reviewed_at_tick;

CREATE VIEW sw_police.npc_career_intention_current AS
SELECT i.*
FROM sw_police.npc_career_intention i
CROSS JOIN sw_runtime.state runtime
WHERE runtime.singleton=1
  AND i.effective_from_tick<=runtime.world_tick
  AND (i.effective_to_tick IS NULL OR runtime.world_tick<i.effective_to_tick);

REVOKE ALL ON sw_police.chief_term_review,
  sw_police.chief_term_review_dimension,
  sw_police.npc_career_intention
FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON sw_police.chief_term_review_completeness,
  sw_police.npc_career_intention_current FROM PUBLIC;
GRANT SELECT ON sw_police.chief_term_review_completeness,
  sw_police.npc_career_intention_current TO sw_game_command;

COMMENT ON TABLE sw_police.chief_term_review IS
  'Append-only, term-specific incumbent review header. Each of six evidence dimensions is stored separately; incomplete reviews remain explicitly incomplete.';
COMMENT ON TABLE sw_police.chief_term_review_dimension IS
  'Evidence-backed categorical assessment for one Chief term-review dimension. Integrity/conduct remains insufficient_evidence or not_applicable until BP31 final findings are authoritative.';
COMMENT ON TABLE sw_police.npc_career_intention IS
  'Append-only effective-dated NPC career intention. Player-bound personnel are excluded and overlapping intention intervals are rejected.';
COMMIT;
