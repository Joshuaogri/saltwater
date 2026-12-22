-- BP07 append-only substantive-rank transition boundary.
-- Rank assignments remain immutable; an independent closure ledger ends an
-- assignment at an exclusive simulation tick so the next rank can be recorded.
-- No promotion eligibility or specialist qualification policy is invented here.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CAREER_RANK_CHANGED','Substantive career rank assignment ended at an effective tick')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.career_rank_assignment_closure (
  rank_assignment_id uuid PRIMARY KEY
    REFERENCES sw_police.career_rank_assignment(rank_assignment_id),
  career_id uuid NOT NULL REFERENCES sw_police.career_episode(career_id),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  effective_to_tick bigint NOT NULL CHECK(effective_to_tick>=0),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 120),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  decision_ref text NOT NULL CHECK(length(btrim(decision_ref)) BETWEEN 1 AND 200),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 1 AND 200),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX career_rank_closure_person_tick_idx
  ON sw_police.career_rank_assignment_closure(personnel_id,effective_to_tick);

CREATE FUNCTION sw_police.reject_career_rank_closure_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog
AS $bp07$
BEGIN
  RAISE EXCEPTION 'career_rank_assignment_closure is append-only';
END
$bp07$;
CREATE TRIGGER career_rank_assignment_closure_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_rank_assignment_closure
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_career_rank_closure_mutation();

-- Replace the old partial unique index with an effective-tick guard. The
-- closure ledger, not mutation of the original rank row, defines the end date.
DROP INDEX sw_police.career_one_active_substantive_rank;

CREATE FUNCTION sw_police.guard_substantive_rank_interval()
RETURNS trigger LANGUAGE plpgsql
AS $bp07$
BEGIN
  IF NEW.assignment_type='substantive' THEN
    PERFORM 1 FROM sw_police.personnel
    WHERE personnel_id=NEW.personnel_id FOR UPDATE;
    IF EXISTS (
      SELECT 1
      FROM sw_police.career_rank_assignment prior
      LEFT JOIN sw_police.career_rank_assignment_closure closed
        ON closed.rank_assignment_id=prior.rank_assignment_id
      WHERE prior.personnel_id=NEW.personnel_id
        AND prior.assignment_type='substantive'
        AND prior.effective_from_tick
            < coalesce(NEW.effective_to_tick,9223372036854775807)
        AND NEW.effective_from_tick
            < coalesce(closed.effective_to_tick,prior.effective_to_tick,9223372036854775807)
        AND prior.rank_assignment_id<>NEW.rank_assignment_id
    ) THEN
      RAISE EXCEPTION 'substantive rank assignment overlaps an existing effective rank interval';
    END IF;
  END IF;
  RETURN NEW;
END
$bp07$;
CREATE TRIGGER career_rank_assignment_interval_guard
BEFORE INSERT ON sw_police.career_rank_assignment
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_substantive_rank_interval();

CREATE OR REPLACE VIEW sw_police.career_current_rank AS
SELECT DISTINCT ON (cra.career_id)
       cra.career_id,cra.personnel_id,cra.rank_code,cra.assignment_type,
       cra.effective_from_tick,cra.source_event_id,cra.decision_ref
FROM sw_police.career_rank_assignment cra
CROSS JOIN sw_runtime.state runtime
LEFT JOIN sw_police.career_rank_assignment_closure closed
  ON closed.rank_assignment_id=cra.rank_assignment_id
WHERE runtime.singleton=1
  AND cra.effective_from_tick<=runtime.world_tick
  AND coalesce(closed.effective_to_tick,cra.effective_to_tick,9223372036854775807)
      > runtime.world_tick
ORDER BY cra.career_id,cra.effective_from_tick DESC,cra.rank_assignment_id;

CREATE OR REPLACE FUNCTION sw_police.validate_career_post_rank_eligibility()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
DECLARE
  v_position sw_police.position_definition%ROWTYPE;
  v_rank_count integer;
  v_rank_order smallint;
BEGIN
  SELECT * INTO v_position
  FROM sw_police.position_definition
  WHERE position_id=NEW.position_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'post appointment requires a defined position';
  END IF;

  IF v_position.position_type IN ('sworn','mixed') THEN
    SELECT count(*),min(rd.rank_order)
      INTO v_rank_count,v_rank_order
    FROM sw_police.career_rank_assignment cra
    JOIN sw_police.rank_definition rd ON rd.rank_code=cra.rank_code
    LEFT JOIN sw_police.career_rank_assignment_closure closed
      ON closed.rank_assignment_id=cra.rank_assignment_id
    WHERE cra.career_id=NEW.career_id
      AND cra.personnel_id=NEW.personnel_id
      AND cra.assignment_type='substantive'
      AND cra.effective_from_tick<=NEW.effective_from_tick
      AND coalesce(closed.effective_to_tick,cra.effective_to_tick,9223372036854775807)
          > NEW.effective_from_tick;

    IF v_position.position_type='sworn' AND v_rank_count<>1 THEN
      RAISE EXCEPTION 'sworn post appointment requires exactly one effective substantive rank';
    END IF;
    IF v_position.position_type='mixed' AND v_rank_count>1 THEN
      RAISE EXCEPTION 'mixed post appointment has ambiguous substantive rank at appointment tick';
    END IF;
    IF v_rank_count=1
       AND v_rank_order NOT BETWEEN v_position.minimum_rank_order
                                AND v_position.maximum_rank_order THEN
      RAISE EXCEPTION 'substantive rank is outside the authorised position range';
    END IF;
  END IF;
  RETURN NEW;
END
$bp07$;

CREATE FUNCTION sw_police.close_npc_substantive_rank(
  p_rank_assignment_id uuid,
  p_effective_to_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_decision_ref text,
  p_source_ref text,
  p_reason text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_rank sw_police.career_rank_assignment%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_rank_assignment_closure%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_person_id integer;
  v_service_count integer;
BEGIN
  IF p_rank_assignment_id IS NULL OR p_effective_to_tick IS NULL OR p_effective_to_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'rank closure requires an assignment, effective tick and complete decision provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp07:npc-rank-close:'||p_idempotency_key,0)
  );
  SELECT * INTO v_existing
  FROM sw_police.career_rank_assignment_closure
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.rank_assignment_id<>p_rank_assignment_id
       OR v_existing.effective_to_tick<>p_effective_to_tick
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.decision_ref<>p_decision_ref
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.reason<>p_reason THEN
      RAISE EXCEPTION 'rank closure idempotency key conflicts with a different decision';
    END IF;
    RETURN v_existing.rank_assignment_id;
  END IF;

  SELECT * INTO v_rank
  FROM sw_police.career_rank_assignment
  WHERE rank_assignment_id=p_rank_assignment_id
  FOR UPDATE;
  IF NOT FOUND OR v_rank.assignment_type<>'substantive' THEN
    RAISE EXCEPTION 'NPC rank closure requires an existing substantive rank assignment';
  END IF;
  IF p_effective_to_tick<=v_rank.effective_from_tick THEN
    RAISE EXCEPTION 'rank closure must occur after the assignment start tick';
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=v_rank.personnel_id
  FOR UPDATE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'established' THEN
    RAISE EXCEPTION 'rank closure requires active established NPC personnel';
  END IF;
  v_person_id:=v_personnel.person_id;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_person_id) THEN
    RAISE EXCEPTION 'player-bound identities cannot use the NPC rank pathway';
  END IF;

  SELECT * INTO v_career
  FROM sw_police.career_episode
  WHERE career_id=v_rank.career_id AND personnel_id=v_rank.personnel_id
    AND player_id IS NULL AND career_status='active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NPC rank closure requires the matching active non-player career';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.career_rank_assignment_closure
    WHERE rank_assignment_id=p_rank_assignment_id
  ) THEN
    RAISE EXCEPTION 'substantive rank assignment has already been closed';
  END IF;

  SELECT * INTO v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC rank decisions require a running, player-present simulation';
  END IF;
  IF p_effective_to_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'rank closure cannot be backdated before the committed simulation tick';
  END IF;

  SELECT count(*) INTO v_service_count
  FROM sw_police.personnel_service_engagement engagement
  WHERE engagement.personnel_id=v_rank.personnel_id
    AND engagement.is_primary
    AND engagement.personnel_category=v_personnel.personnel_category
    AND engagement.service_state='active'
    AND engagement.effective_from_tick<=p_effective_to_tick
    AND (engagement.effective_to_tick IS NULL
         OR engagement.effective_to_tick>=p_effective_to_tick);
  IF v_service_count<>1 THEN
    RAISE EXCEPTION 'rank closure requires exactly one active primary BP06 service engagement at its effective tick';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_CHANGED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_substantive_rank_closed',
      'personnel_id',v_rank.personnel_id,
      'career_id',v_rank.career_id,
      'rank_assignment_id',v_rank.rank_assignment_id,
      'rank_code',v_rank.rank_code,
      'effective_to_tick',p_effective_to_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'decision_ref',p_decision_ref,'reason',p_reason,
      'player_controlled',false
    ),
    'SW-BP07:NPC-RANK-CLOSE:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_rank_assignment_closure(
    rank_assignment_id,career_id,personnel_id,effective_to_tick,source_event_id,
    actor_ref,authority_ref,decision_ref,source_ref,reason,idempotency_key,recorded_tick
  ) VALUES (
    v_rank.rank_assignment_id,v_rank.career_id,v_rank.personnel_id,p_effective_to_tick,
    v_event_id,p_actor_ref,p_authority_ref,p_decision_ref,p_source_ref,p_reason,
    p_idempotency_key,v_runtime.world_tick
  );

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,resulting_stage,resulting_status,
    effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    v_event_id,v_rank.career_id,v_rank.personnel_id,'rank_changed',
    v_career.career_stage,v_career.career_status,p_effective_to_tick,
    p_actor_ref,p_authority_ref,p_source_ref,p_reason
  );
  RETURN v_rank.rank_assignment_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.close_npc_substantive_rank(
  uuid,bigint,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.close_npc_substantive_rank(
  uuid,bigint,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON sw_police.career_rank_assignment_closure FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.career_rank_assignment_closure TO sw_game_command;

COMMIT;
