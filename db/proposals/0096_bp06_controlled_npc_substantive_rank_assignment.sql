-- BP06/BP07 interface: controlled initial substantive rank assignment for NPC careers.
-- Complements the immutable rank-closure writer; no promotion policy is inferred.
-- Disposable CI/source proposal only until separately approved for production.
BEGIN;

CREATE FUNCTION sw_police.assign_npc_substantive_rank(
  p_personnel_id uuid,
  p_rank_code text,
  p_effective_from_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_decision_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp06$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_rank sw_police.rank_definition%ROWTYPE;
  v_service_count integer;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_rank_assignment%ROWTYPE;
  v_existing_event sw_core.simulation_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_assignment_id uuid;
  v_person_id integer;
BEGIN
  IF p_personnel_id IS NULL
     OR p_rank_code IS NULL OR length(btrim(p_rank_code)) NOT BETWEEN 1 AND 80
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'NPC substantive rank assignment requires personnel, rank, effective tick and complete decision provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp06:npc-rank-assign:'||p_idempotency_key,0)
  );

  SELECT * INTO v_existing
  FROM sw_police.career_rank_assignment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    SELECT * INTO v_existing_event
    FROM sw_core.simulation_event
    WHERE event_id=v_existing.source_event_id;
    IF v_existing.personnel_id<>p_personnel_id
       OR v_existing.rank_code<>p_rank_code
       OR v_existing.assignment_type<>'substantive'
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.decision_ref<>p_decision_ref
       OR NOT FOUND
       OR v_existing_event.source_ref<>p_source_ref
       OR v_existing_event.attributes->>'actor_ref'<>p_actor_ref
       OR v_existing_event.attributes->>'authority_ref'<>p_authority_ref
       OR v_existing_event.attributes->>'reason'<>p_reason THEN
      RAISE EXCEPTION 'NPC substantive rank idempotency key conflicts with a different decision';
    END IF;
    RETURN v_existing.rank_assignment_id;
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id FOR UPDATE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'established'
     OR v_personnel.personnel_category<>'sworn_officer' THEN
    RAISE EXCEPTION 'NPC rank assignment requires active established sworn BP06 personnel';
  END IF;
  v_person_id:=v_personnel.person_id;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_person_id) THEN
    RAISE EXCEPTION 'player-bound identities cannot use the NPC substantive rank pathway';
  END IF;

  SELECT * INTO v_career
  FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id AND player_id IS NULL
    AND career_status='active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NPC rank assignment requires one matching active non-player career episode';
  END IF;

  SELECT * INTO v_rank
  FROM sw_police.rank_definition
  WHERE rank_code=p_rank_code;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown substantive police rank'; END IF;

  SELECT * INTO v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC rank decisions require a running, player-present simulation';
  END IF;
  IF p_effective_from_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'NPC rank assignment cannot be backdated before the committed simulation tick';
  END IF;

  SELECT count(*) INTO v_service_count
  FROM sw_police.personnel_service_engagement e
  WHERE e.personnel_id=p_personnel_id AND e.is_primary
    AND e.personnel_category='sworn_officer' AND e.service_state='active'
    AND e.effective_from_tick<=p_effective_from_tick
    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_effective_from_tick);
  IF v_service_count<>1 THEN
    RAISE EXCEPTION 'NPC rank assignment requires exactly one active primary BP06 service engagement at the effective tick';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_substantive_rank_assigned',
      'personnel_id',p_personnel_id,
      'career_id',v_career.career_id,
      'rank_code',p_rank_code,
      'assignment_type','substantive',
      'effective_from_tick',p_effective_from_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'decision_ref',p_decision_ref,'reason',p_reason,
      'player_controlled',false
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_assignment_id:=gen_random_uuid();
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,source_event_id,decision_ref,authorised_by_principal_id,idempotency_key
  ) VALUES (
    v_assignment_id,v_career.career_id,p_personnel_id,p_rank_code,'substantive',
    p_effective_from_tick,v_event_id,p_decision_ref,NULL,p_idempotency_key
  );

  RETURN v_assignment_id;
END
$bp06$;

REVOKE ALL ON FUNCTION sw_police.assign_npc_substantive_rank(
  uuid,text,bigint,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.assign_npc_substantive_rank(
  uuid,text,bigint,text,text,text,text,text,text
) TO sw_game_command;

COMMIT;
