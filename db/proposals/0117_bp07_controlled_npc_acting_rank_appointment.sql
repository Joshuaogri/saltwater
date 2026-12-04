-- BP07 controlled NPC acting-rank appointment and expiry.
-- Reuses immutable career_rank_assignment and career_event; no parallel ledger.
-- Acting rank is time-bounded and does not alter the substantive-rank record,
-- BP05 authority catalogues, BP42 access, clearance or operational powers.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('CAREER_ACTING_ENDED','Time-bounded acting career appointment ended')
ON CONFLICT(event_code) DO NOTHING;

CREATE OR REPLACE FUNCTION sw_police.record_career_rank_assignment()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
DECLARE
  v_career sw_police.career_episode%ROWTYPE;
  v_kind text;
  v_event sw_core.simulation_event%ROWTYPE;
BEGIN
  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE career_id=NEW.career_id FOR SHARE;
  IF NOT FOUND OR v_career.personnel_id<>NEW.personnel_id OR v_career.career_status<>'active' THEN
    RAISE EXCEPTION 'rank assignment requires the matching active career episode';
  END IF;
  SELECT * INTO STRICT v_event FROM sw_core.simulation_event
  WHERE event_id=NEW.source_event_id;
  v_kind:=CASE WHEN NEW.assignment_type='acting' THEN 'acting_appointed' ELSE 'rank_assigned' END;
  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,resulting_stage,resulting_status,
    effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    NEW.source_event_id,NEW.career_id,NEW.personnel_id,v_kind,
    v_career.career_stage,v_career.career_status,NEW.effective_from_tick,
    coalesce(v_event.attributes->>'actor_ref',
             coalesce(NEW.authorised_by_principal_id::text,'system:career-service')),
    coalesce(v_event.attributes->>'authority_ref',NEW.decision_ref),
    'BP07:rank-assignment:'||NEW.rank_assignment_id::text,
    coalesce(v_event.attributes->>'reason',
             CASE WHEN NEW.assignment_type='acting'
               THEN 'Time-bounded acting rank appointment recorded'
               ELSE 'Substantive rank assignment recorded' END)
  );
  RETURN NEW;
END
$bp07$;

CREATE OR REPLACE VIEW sw_police.career_current_substantive_rank AS
SELECT DISTINCT ON (cra.career_id)
       cra.career_id,cra.personnel_id,cra.rank_code,
       cra.effective_from_tick,cra.source_event_id,cra.decision_ref
FROM sw_police.career_rank_assignment cra
CROSS JOIN sw_runtime.state runtime
LEFT JOIN sw_police.career_rank_assignment_closure closed
  ON closed.rank_assignment_id=cra.rank_assignment_id
WHERE runtime.singleton=1
  AND cra.assignment_type='substantive'
  AND cra.effective_from_tick<=runtime.world_tick
  AND coalesce(closed.effective_to_tick,cra.effective_to_tick,9223372036854775807)
      > runtime.world_tick
ORDER BY cra.career_id,cra.effective_from_tick DESC,cra.rank_assignment_id;

CREATE OR REPLACE VIEW sw_police.career_current_acting_rank AS
SELECT DISTINCT ON (cra.career_id)
       cra.career_id,cra.personnel_id,cra.rank_code,
       cra.effective_from_tick,cra.effective_to_tick,
       cra.source_event_id,cra.decision_ref
FROM sw_police.career_rank_assignment cra
CROSS JOIN sw_runtime.state runtime
WHERE runtime.singleton=1
  AND cra.assignment_type='acting'
  AND cra.effective_from_tick<=runtime.world_tick
  AND cra.effective_to_tick>runtime.world_tick
ORDER BY cra.career_id,cra.effective_from_tick DESC,cra.rank_assignment_id;

CREATE FUNCTION sw_police.appoint_npc_acting_rank(
  p_personnel_id uuid,
  p_rank_code text,
  p_effective_from_tick bigint,
  p_effective_to_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_decision_ref text,
  p_scope text,
  p_delegated_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_rank_assignment%ROWTYPE;
  v_event sw_core.simulation_event%ROWTYPE;
  v_person_id integer;
  v_event_type smallint;
  v_event_id bigint;
  v_assignment_id uuid;
  v_substantive_count integer;
BEGIN
  IF p_personnel_id IS NULL OR length(btrim(coalesce(p_rank_code,''))) NOT BETWEEN 1 AND 80
     OR p_effective_from_tick IS NULL OR p_effective_to_tick IS NULL
     OR p_effective_from_tick<0 OR p_effective_to_tick<=p_effective_from_tick
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_scope,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_delegated_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'acting appointment requires a finite effective interval, explicit scope, delegated-authority reference and complete provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp07:acting-rank:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_police.career_rank_assignment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    SELECT * INTO v_event FROM sw_core.simulation_event
    WHERE event_id=v_existing.source_event_id;
    IF v_existing.personnel_id<>p_personnel_id
       OR v_existing.rank_code<>p_rank_code
       OR v_existing.assignment_type<>'acting'
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.effective_to_tick<>p_effective_to_tick
       OR v_existing.decision_ref<>p_decision_ref
       OR NOT FOUND
       OR v_event.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_event.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_event.attributes->>'scope' IS DISTINCT FROM p_scope
       OR v_event.attributes->>'delegated_authority_ref' IS DISTINCT FROM p_delegated_authority_ref
       OR v_event.attributes->>'reason' IS DISTINCT FROM p_reason
       OR v_event.source_ref IS DISTINCT FROM p_source_ref THEN
      RAISE EXCEPTION 'acting appointment idempotency key conflicts with a different decision';
    END IF;
    RETURN v_existing.rank_assignment_id;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC acting appointments require a running, player-present simulation';
  END IF;
  IF p_effective_from_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'acting appointment cannot be backdated before the committed simulation tick';
  END IF;

  SELECT * INTO v_personnel FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id FOR UPDATE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'established'
     OR v_personnel.personnel_category<>'sworn_officer' THEN
    RAISE EXCEPTION 'acting rank requires active established sworn NPC personnel';
  END IF;
  v_person_id:=v_personnel.person_id;
  IF EXISTS(SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_person_id) THEN
    RAISE EXCEPTION 'player-bound identities cannot use the NPC acting-rank pathway';
  END IF;

  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id AND player_id IS NULL AND career_status='active'
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'acting rank requires one active non-player career episode'; END IF;

  IF NOT EXISTS(SELECT 1 FROM sw_police.rank_definition WHERE rank_code=p_rank_code) THEN
    RAISE EXCEPTION 'acting rank code is not present in the BP05 rank catalogue';
  END IF;

  SELECT count(*) INTO v_substantive_count
  FROM sw_police.career_rank_assignment cra
  LEFT JOIN sw_police.career_rank_assignment_closure closed
    ON closed.rank_assignment_id=cra.rank_assignment_id
  WHERE cra.career_id=v_career.career_id
    AND cra.personnel_id=p_personnel_id
    AND cra.assignment_type='substantive'
    AND cra.effective_from_tick<=p_effective_from_tick
    AND coalesce(closed.effective_to_tick,cra.effective_to_tick,9223372036854775807)
        > p_effective_to_tick;
  IF v_substantive_count<>1 THEN
    RAISE EXCEPTION 'acting rank must preserve exactly one substantive rank for the full acting interval';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_police.career_rank_assignment acting
    WHERE acting.personnel_id=p_personnel_id
      AND acting.assignment_type='acting'
      AND acting.effective_from_tick<p_effective_to_tick
      AND coalesce(acting.effective_to_tick,9223372036854775807)>p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'acting rank intervals for one officer cannot overlap; record a separately authorised later appointment';
  END IF;

  IF EXISTS(
    SELECT 1
    FROM sw_police.career_rank_assignment prior
    JOIN sw_core.simulation_event prior_event
      ON prior_event.event_id=prior.source_event_id
    WHERE prior.personnel_id=p_personnel_id
      AND prior.rank_code=p_rank_code
      AND prior.assignment_type='acting'
      AND prior.effective_to_tick=p_effective_from_tick
      AND (prior.decision_ref=p_decision_ref
           OR prior_event.attributes->>'authority_ref'=p_authority_ref)
  ) THEN
    RAISE EXCEPTION 'acting extension requires a fresh authority reference and a new decision reference';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_engagement e
    WHERE e.personnel_id=p_personnel_id AND e.is_primary
      AND e.service_state='active'
      AND e.effective_from_tick<=p_effective_from_tick
      AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_effective_to_tick)
  ) THEN
    RAISE EXCEPTION 'acting appointment requires continuous active primary BP06 service for its full interval';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_ACTING_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_acting_rank_appointed',
      'personnel_id',p_personnel_id,'career_id',v_career.career_id,
      'rank_code',p_rank_code,'effective_from_tick',p_effective_from_tick,
      'effective_to_tick',p_effective_to_tick,'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,'decision_ref',p_decision_ref,
      'scope',p_scope,'delegated_authority_ref',p_delegated_authority_ref,
      'reason',p_reason,'player_controlled',false,
      'substantive_rank_unchanged',true
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_assignment_id:=gen_random_uuid();
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,effective_to_tick,source_event_id,decision_ref,
    authorised_by_principal_id,idempotency_key
  ) VALUES (
    v_assignment_id,v_career.career_id,p_personnel_id,p_rank_code,'acting',
    p_effective_from_tick,p_effective_to_tick,v_event_id,p_decision_ref,
    NULL,p_idempotency_key
  );
  RETURN v_assignment_id;
END
$bp07$;

CREATE FUNCTION sw_police.expire_npc_acting_rank(
  p_rank_assignment_id uuid,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_rank sw_police.career_rank_assignment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event sw_core.simulation_event%ROWTYPE;
  v_existing sw_core.simulation_event%ROWTYPE;
  v_person sw_people.person%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
BEGIN
  IF p_rank_assignment_id IS NULL
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'acting expiry requires an assignment and complete bounded provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp07:acting-expiry:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.attributes->>'rank_assignment_id' IS DISTINCT FROM p_rank_assignment_id::text
       OR v_existing.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_existing.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_existing.attributes->>'reason' IS DISTINCT FROM p_reason
       OR v_existing.source_ref IS DISTINCT FROM p_source_ref THEN
      RAISE EXCEPTION 'acting expiry idempotency key conflicts with a different decision';
    END IF;
    RETURN v_existing.event_id;
  END IF;

  SELECT * INTO v_rank FROM sw_police.career_rank_assignment
  WHERE rank_assignment_id=p_rank_assignment_id FOR UPDATE;
  IF NOT FOUND OR v_rank.assignment_type<>'acting' OR v_rank.effective_to_tick IS NULL THEN
    RAISE EXCEPTION 'expiry requires a finite acting-rank assignment';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'acting expiry is processed only while the simulation is running and player-present';
  END IF;
  IF v_runtime.world_tick<v_rank.effective_to_tick THEN
    RAISE EXCEPTION 'acting appointment cannot expire before its effective end tick';
  END IF;

  SELECT * INTO v_person FROM sw_people.person
  WHERE person_id=(SELECT person_id FROM sw_police.personnel WHERE personnel_id=v_rank.personnel_id);
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_ACTING_ENDED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_person.person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_acting_rank_expired',
      'rank_assignment_id',p_rank_assignment_id,
      'personnel_id',v_rank.personnel_id,'career_id',v_rank.career_id,
      'rank_code',v_rank.rank_code,'effective_to_tick',v_rank.effective_to_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'reason',p_reason,'player_controlled',false,
      'substantive_rank_restored_by_projection',true
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,
    resulting_stage,resulting_status,effective_tick,
    actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    v_event_id,v_rank.career_id,v_rank.personnel_id,'acting_ended',
    (SELECT career_stage FROM sw_police.career_episode WHERE career_id=v_rank.career_id),
    'active',v_rank.effective_to_tick,p_actor_ref,p_authority_ref,
    p_source_ref,p_reason
  );
  RETURN v_event_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.appoint_npc_acting_rank(uuid,text,bigint,bigint,text,text,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.appoint_npc_acting_rank(uuid,text,bigint,bigint,text,text,text,text,text,text,text,text)
  TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.expire_npc_acting_rank(uuid,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.expire_npc_acting_rank(uuid,text,text,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.appoint_npc_acting_rank(uuid,text,bigint,bigint,text,text,text,text,text,text,text,text) IS
  'Records a finite, authorised NPC acting-rank interval on the immutable BP07 rank ledger. It preserves the substantive rank and records scope/delegated-authority references without changing BP42 permissions or clearance.';
COMMENT ON FUNCTION sw_police.expire_npc_acting_rank(uuid,text,text,text,text,text) IS
  'Appends the acting-ended event at or after the finite acting interval. Expiry is derived from the immutable effective interval; no rank row is mutated.';

COMMIT;
