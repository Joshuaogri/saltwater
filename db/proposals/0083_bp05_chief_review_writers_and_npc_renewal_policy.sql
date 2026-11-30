-- BP05 controlled incumbent-review and NPC-intention writers plus deterministic NPC renewal evaluation.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('BP05_CHIEF_TERM_REVIEW_RECORDED','Evidence-backed incumbent Police Chief term review recorded'),
 ('BP05_NPC_CHIEF_INTENTION_RECORDED','NPC Police Chief career intention recorded'),
 ('BP05_NPC_CHIEF_RENEWAL_EVALUATED','Versioned deterministic NPC Chief renewal decision evaluated')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.npc_chief_renewal_decision (
  decision_id uuid PRIMARY KEY,
  term_id uuid NOT NULL UNIQUE REFERENCES sw_police.chief_term(term_id),
  review_id uuid NOT NULL REFERENCES sw_police.chief_term_review(review_id),
  intention_id uuid NOT NULL REFERENCES sw_police.npc_career_intention(intention_id),
  policy_version integer NOT NULL CHECK(policy_version=1),
  evaluated_tick bigint NOT NULL CHECK(evaluated_tick>=0),
  evidence_score integer NOT NULL,
  outcome text NOT NULL CHECK(outcome IN ('renewal_accepted','renewal_rejected')),
  rationale text NOT NULL CHECK(length(btrim(rationale)) BETWEEN 1 AND 1000),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX npc_chief_renewal_decision_history_idx
  ON sw_police.npc_chief_renewal_decision(evaluated_tick,term_id);

CREATE FUNCTION sw_police.record_chief_term_review(
  p_term_id uuid,
  p_reviewer_ref text,
  p_source_ref text,
  p_dimensions jsonb
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp05$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_term sw_police.chief_term%ROWTYPE;
  v_review_id uuid;
  v_event_type smallint;
  v_event_id bigint;
  v_input jsonb;
  v_existing jsonb;
  v_count integer;
BEGIN
  IF p_term_id IS NULL OR length(btrim(coalesce(p_reviewer_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR jsonb_typeof(p_dimensions)<>'array' THEN
    RAISE EXCEPTION 'Chief review requires a term, reviewer, source reference and six evidence dimensions';
  END IF;
  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'Chief reviews require a running, player-present game';
  END IF;
  SELECT * INTO STRICT v_term FROM sw_police.chief_term WHERE term_id=p_term_id FOR SHARE;
  IF v_runtime.world_tick<v_term.starts_at_tick OR v_runtime.world_tick>=v_term.ends_at_tick_exclusive THEN
    RAISE EXCEPTION 'Chief review must be recorded during the incumbent term';
  END IF;

  SELECT count(*),count(DISTINCT x->>'dimension_code')
    INTO v_count,v_event_id
  FROM jsonb_array_elements(p_dimensions) x;
  IF v_count<>6 OR v_event_id<>6
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_dimensions) x
       WHERE x->>'dimension_code' NOT IN (
         'command_leadership','operational_delivery','integrity_conduct',
         'decision_quality','staff_development_welfare','strategic_administrative_delivery'
       )
       OR x->>'assessment' NOT IN ('strong','satisfactory','needs_improvement','insufficient_evidence','not_applicable')
       OR NULLIF(x->>'evidence_event_id','') IS NULL
       OR NULLIF(btrim(x->>'evidence_note'),'') IS NULL
       OR length(x->>'evidence_note')>1000
     ) THEN
    RAISE EXCEPTION 'Chief review must contain exactly six valid, evidence-backed dimensions';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_dimensions) x
    WHERE x->>'dimension_code'='integrity_conduct'
      AND x->>'assessment' NOT IN ('insufficient_evidence','not_applicable')
  ) THEN
    RAISE EXCEPTION 'Integrity/conduct cannot be rated until BP31 final findings are authoritative';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_dimensions) x
    LEFT JOIN sw_core.simulation_event e ON e.event_id=(x->>'evidence_event_id')::bigint
    WHERE e.event_id IS NULL OR e.world_tick>v_runtime.world_tick
  ) THEN
    RAISE EXCEPTION 'Chief review evidence must reference existing events no later than the review tick';
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'dimension_code',x->>'dimension_code','assessment',x->>'assessment',
    'evidence_event_id',(x->>'evidence_event_id')::bigint,'evidence_note',x->>'evidence_note'
  ) ORDER BY x->>'dimension_code') INTO v_input
  FROM jsonb_array_elements(p_dimensions) x;

  SELECT review_id INTO v_review_id FROM sw_police.chief_term_review WHERE source_ref=p_source_ref;
  IF FOUND THEN
    SELECT jsonb_agg(jsonb_build_object(
      'dimension_code',d.dimension_code,'assessment',d.assessment,
      'evidence_event_id',d.evidence_event_id,'evidence_note',d.evidence_note
    ) ORDER BY d.dimension_code) INTO v_existing
    FROM sw_police.chief_term_review_dimension d WHERE d.review_id=v_review_id;
    IF NOT EXISTS (SELECT 1 FROM sw_police.chief_term_review r
                   WHERE r.review_id=v_review_id AND r.term_id=p_term_id
                     AND r.personnel_id=v_term.personnel_id
                     AND r.reviewed_at_tick=v_runtime.world_tick
                     AND r.reviewer_ref=p_reviewer_ref)
       OR v_existing IS DISTINCT FROM v_input THEN
      RAISE EXCEPTION 'Chief review source reference is already bound to different content';
    END IF;
    RETURN v_review_id;
  END IF;

  v_review_id:=gen_random_uuid();
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='BP05_CHIEF_TERM_REVIEW_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'personnel',p_source_ref,
    jsonb_build_object('term_id',p_term_id,'personnel_id',v_term.personnel_id,
                       'reviewer_ref',p_reviewer_ref,'dimensions',v_input),
    'SW-BP05:CHIEF-REVIEW:'||p_source_ref
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.chief_term_review(
    review_id,term_id,personnel_id,reviewed_at_tick,reviewer_ref,source_event_id,source_ref
  ) VALUES (
    v_review_id,p_term_id,v_term.personnel_id,v_runtime.world_tick,p_reviewer_ref,v_event_id,p_source_ref
  );
  INSERT INTO sw_police.chief_term_review_dimension(
    review_id,dimension_code,assessment,evidence_event_id,evidence_note
  )
  SELECT v_review_id,x->>'dimension_code',x->>'assessment',
         (x->>'evidence_event_id')::bigint,x->>'evidence_note'
  FROM jsonb_array_elements(p_dimensions) x;
  RETURN v_review_id;
END
$bp05$;

CREATE FUNCTION sw_police.record_npc_chief_career_intention(
  p_personnel_id uuid,
  p_intention text,
  p_effective_from_tick bigint,
  p_effective_to_tick bigint,
  p_reason text,
  p_source_ref text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core
AS $bp05$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_person_id integer;
  v_intention_id uuid;
  v_event_type smallint;
  v_event_id bigint;
  v_existing sw_police.npc_career_intention%ROWTYPE;
BEGIN
  IF p_personnel_id IS NULL
     OR p_intention NOT IN ('willing_to_continue','intends_retirement','undecided')
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'NPC Chief intention requires valid personnel, intention, interval, reason and provenance';
  END IF;
  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_from_tick>v_runtime.world_tick THEN
    RAISE EXCEPTION 'NPC intention must be recorded for the current or a past tick in a running game';
  END IF;
  SELECT person_id INTO STRICT v_person_id FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_person_id) THEN
    RAISE EXCEPTION 'NPC intention cannot be recorded for player-bound personnel';
  END IF;
  SELECT * INTO v_existing FROM sw_police.npc_career_intention WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF v_existing.personnel_id<>p_personnel_id OR v_existing.intention<>p_intention
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.effective_to_tick IS DISTINCT FROM p_effective_to_tick
       OR v_existing.reason<>p_reason THEN
      RAISE EXCEPTION 'NPC intention source reference is already bound to different content';
    END IF;
    RETURN v_existing.intention_id;
  END IF;

  v_intention_id:=gen_random_uuid();
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='BP05_NPC_CHIEF_INTENTION_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'personnel',p_source_ref,
    jsonb_build_object('personnel_id',p_personnel_id,'intention',p_intention,
      'effective_from_tick',p_effective_from_tick,'effective_to_tick',p_effective_to_tick,
      'reason',p_reason),
    'SW-BP05:NPC-CHIEF-INTENTION:'||p_source_ref
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.npc_career_intention(
    intention_id,personnel_id,intention,effective_from_tick,effective_to_tick,
    source_event_id,source_ref,reason
  ) VALUES (
    v_intention_id,p_personnel_id,p_intention,p_effective_from_tick,p_effective_to_tick,
    v_event_id,p_source_ref,p_reason
  );
  RETURN v_intention_id;
END
$bp05$;

CREATE FUNCTION sw_police.evaluate_npc_chief_renewal(p_term_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core
AS $bp05$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_term sw_police.chief_term%ROWTYPE;
  v_person_id integer;
  v_review_id uuid;
  v_intention_id uuid;
  v_intention text;
  v_score integer;
  v_positive integer;
  v_outcome text;
  v_reason text;
  v_decision_id uuid;
  v_event_type smallint;
  v_event_id bigint;
  v_source_ref text;
BEGIN
  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC Chief renewal requires a running, player-present game';
  END IF;
  SELECT * INTO STRICT v_term FROM sw_police.chief_term WHERE term_id=p_term_id FOR UPDATE;
  IF v_runtime.world_tick<>v_term.ends_at_tick_exclusive-1 THEN
    RAISE EXCEPTION 'NPC renewal evaluation must run on the final tick of the Chief term';
  END IF;
  SELECT person_id INTO STRICT v_person_id FROM sw_police.personnel
  WHERE personnel_id=v_term.personnel_id FOR SHARE;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_person_id) THEN
    RAISE EXCEPTION 'NPC renewal policy cannot decide for a player-bound incumbent';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_police.chief_term_event
                 WHERE term_id=p_term_id AND event_kind='renewal_offered') THEN
    RAISE EXCEPTION 'NPC renewal evaluation requires the recorded renewal offer';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_police.npc_chief_renewal_decision WHERE term_id=p_term_id) THEN
    RETURN (SELECT outcome FROM sw_police.npc_chief_renewal_decision WHERE term_id=p_term_id);
  END IF;
  SELECT review_id INTO v_review_id
  FROM sw_police.chief_term_review_completeness
  WHERE term_id=p_term_id AND is_complete
  ORDER BY reviewed_at_tick DESC,review_id DESC LIMIT 1;
  IF v_review_id IS NULL THEN
    RAISE EXCEPTION 'NPC Chief renewal is held: a complete incumbent review is missing';
  END IF;
  SELECT intention_id,intention INTO v_intention_id,v_intention
  FROM sw_police.npc_career_intention_current
  WHERE personnel_id=v_term.personnel_id;
  IF v_intention_id IS NULL THEN
    RAISE EXCEPTION 'NPC Chief renewal is held: current career intention is missing';
  END IF;

  SELECT COALESCE(sum(CASE assessment
    WHEN 'strong' THEN 2 WHEN 'satisfactory' THEN 1 WHEN 'needs_improvement' THEN -1 ELSE 0 END),0),
    count(*) FILTER (WHERE assessment IN ('strong','satisfactory'))
  INTO v_score,v_positive
  FROM sw_police.chief_term_review_dimension
  WHERE review_id=v_review_id AND dimension_code<>'integrity_conduct';
  IF EXISTS (
    SELECT 1 FROM sw_police.chief_term_review_dimension
    WHERE review_id=v_review_id AND dimension_code<>'integrity_conduct'
      AND assessment IN ('insufficient_evidence','not_applicable')
  ) THEN
    RAISE EXCEPTION 'NPC Chief renewal is held: a required performance dimension lacks usable evidence';
  END IF;

  IF v_intention='willing_to_continue' AND v_score>=3 AND v_positive>=3 THEN
    v_outcome:='renewal_accepted';
    v_reason:='Policy v1: incumbent wishes to continue and the five assessable review dimensions meet the published threshold; integrity/conduct was not scored.';
  ELSE
    v_outcome:='renewal_rejected';
    v_reason:=CASE
      WHEN v_intention='intends_retirement' THEN 'Policy v1: incumbent intention is retirement.'
      WHEN v_intention='undecided' THEN 'Policy v1: incumbent intention is undecided; renewal is not presumed.'
      ELSE 'Policy v1: review evidence does not meet the renewal threshold.'
    END;
  END IF;

  v_decision_id:=gen_random_uuid();
  v_source_ref:='bp05:npc-chief-renewal-policy:v1:'||p_term_id::text;
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='BP05_NPC_CHIEF_RENEWAL_EVALUATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'personnel',v_source_ref,
    jsonb_build_object('term_id',p_term_id,'review_id',v_review_id,
      'intention_id',v_intention_id,'policy_version',1,'score',v_score,
      'positive_dimensions',v_positive,'outcome',v_outcome,'rationale',v_reason),
    'SW-BP05:NPC-CHIEF-RENEWAL:'||p_term_id::text
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.npc_chief_renewal_decision(
    decision_id,term_id,review_id,intention_id,policy_version,evaluated_tick,
    evidence_score,outcome,rationale,source_event_id,source_ref
  ) VALUES (
    v_decision_id,p_term_id,v_review_id,v_intention_id,1,v_runtime.world_tick,
    v_score,v_outcome,v_reason,v_event_id,v_source_ref
  );
  PERFORM sw_police.record_chief_term_event(
    p_term_id,v_outcome,v_term.personnel_id::text,
    v_source_ref||':lifecycle',v_reason,v_source_ref
  );
  RETURN v_outcome;
END
$bp05$;

REVOKE ALL ON FUNCTION sw_police.record_chief_term_review(uuid,text,text,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.record_npc_chief_career_intention(uuid,text,bigint,bigint,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.evaluate_npc_chief_renewal(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.record_chief_term_review(uuid,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_npc_chief_career_intention(uuid,text,bigint,bigint,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.evaluate_npc_chief_renewal(uuid) TO sw_game_command;

COMMENT ON FUNCTION sw_police.evaluate_npc_chief_renewal(uuid) IS
 'Deterministic BP05 NPC renewal policy v1. Missing evidence holds the final tick; player-bound incumbents are excluded; only five non-integrity dimensions are scored until BP31 final findings exist.';

COMMIT;
