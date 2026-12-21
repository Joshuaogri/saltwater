-- BP06 migration 0006: permit the one-time opening Constable baseline only during stopped bootstrap.
-- This corrects the earlier writer's runtime-state guard without rewriting applied migration 0005.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.assign_npc_initial_constable_rank(
  p_personnel_id uuid,
  p_rank_code text,
  p_effective_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_decision_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $function$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_rank sw_police.rank_definition%ROWTYPE;
  v_assignment_id uuid;
  v_existing sw_police.career_rank_assignment%ROWTYPE;
  v_event sw_police.career_event%ROWTYPE;
BEGIN
  IF p_personnel_id IS NULL
     OR p_rank_code IS DISTINCT FROM 'CONSTABLE'
     OR p_effective_tick IS DISTINCT FROM 0
     OR p_actor_ref IS DISTINCT FROM 'domain:opening-establishment'
     OR p_authority_ref IS DISTINCT FROM 'BP06:OPENING-INITIAL-CONSTABLE-POLICY'
     OR p_decision_ref IS DISTINCT FROM 'user-directed:opening-constable-rank-policy-2026-12-08'
     OR p_source_ref IS DISTINCT FROM 'BP06:OPENING-POLICE-500:INITIAL-CONSTABLE-RANK-V1'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR p_idempotency_key IS NULL
     OR p_idempotency_key NOT LIKE 'BP06:OPENING-CONSTABLE:%'
     OR length(p_idempotency_key) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'opening Constable assignment does not match the approved one-time baseline policy';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp06:initial-constable:'||p_idempotency_key,0));

  SELECT * INTO v_existing
  FROM sw_police.career_rank_assignment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    SELECT * INTO v_event
    FROM sw_police.career_event
    WHERE source_ref=p_source_ref||':event:'||p_personnel_id::text;
    IF NOT FOUND
       OR v_existing.personnel_id<>p_personnel_id
       OR v_existing.rank_code<>p_rank_code
       OR v_existing.assignment_type<>'substantive'
       OR v_existing.effective_from_tick<>p_effective_tick
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.decision_ref<>p_decision_ref
       OR v_event.personnel_id<>p_personnel_id
       OR v_event.event_kind<>'rank_changed'
       OR v_event.effective_tick<>p_effective_tick
       OR v_event.actor_ref<>p_actor_ref
       OR v_event.authority_ref<>p_authority_ref
       OR v_event.reason<>p_reason THEN
      RAISE EXCEPTION 'initial Constable idempotency key replayed with a different or incomplete payload';
    END IF;
    RETURN v_existing.rank_assignment_id;
  END IF;

  IF EXISTS(SELECT 1 FROM sw_police.career_rank_assignment WHERE source_ref=p_source_ref||':'||p_personnel_id::text) THEN
    RAISE EXCEPTION 'initial Constable source reference already exists without its idempotency row';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>0 OR v_runtime.player_present OR NOT v_runtime.bootstrap_open
     OR v_runtime.world_tick<>0 OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'opening Constable assignment is restricted to the unopened, player-absent tick-zero bootstrap';
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id
  FOR UPDATE;
  IF NOT FOUND
     OR v_personnel.personnel_category NOT IN ('sworn_officer','reserve')
     OR v_personnel.dossier_state<>'serving'
     OR v_personnel.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'initial Constable assignment requires a verified serving sworn-service dossier';
  END IF;

  SELECT * INTO v_engagement
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=p_personnel_id
    AND personnel_category=v_personnel.personnel_category
    AND is_primary
    AND service_state='active'
    AND effective_from_tick<=v_runtime.world_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=v_runtime.world_tick)
  ORDER BY effective_from_tick DESC,appointment_id
  LIMIT 1
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'initial Constable assignment requires a current active primary service engagement';
  END IF;

  SELECT * INTO STRICT v_career
  FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id;
  IF v_career.career_status<>'active'
     OR v_career.career_stage<>'established'
     OR v_career.player_id IS NOT NULL THEN
    RAISE EXCEPTION 'initial Constable assignment is restricted to established NPC careers';
  END IF;

  SELECT * INTO STRICT v_rank
  FROM sw_police.rank_definition
  WHERE rank_code=p_rank_code;
  IF v_rank.rank_order<>1 THEN
    RAISE EXCEPTION 'opening substantive Constable must be the lowest defined rank';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_police.career_rank_assignment
    WHERE career_episode_id=v_career.career_episode_id
      AND effective_to_tick IS NULL
  ) THEN
    RAISE EXCEPTION 'career already has a current substantive or acting rank assignment';
  END IF;

  v_assignment_id:=md5('saltwater:bp06:opening-constable:'||p_idempotency_key)::uuid;

  INSERT INTO sw_police.career_rank_assignment(
    career_rank_assignment_id,rank_assignment_id,career_episode_id,career_id,personnel_id,
    rank_code,assignment_type,effective_from_tick,effective_to_tick,source_event_id,
    source_ref,authority_ref,decision_ref,idempotency_key
  ) VALUES (
    v_assignment_id,v_assignment_id,v_career.career_episode_id,v_career.career_id,p_personnel_id,
    p_rank_code,'substantive',p_effective_tick,NULL,NULL,
    p_source_ref||':'||p_personnel_id::text,p_authority_ref,p_decision_ref,p_idempotency_key
  );

  INSERT INTO sw_police.career_event(
    career_episode_id,career_id,personnel_id,event_kind,effective_tick,event_id,
    resulting_stage,resulting_status,source_ref,actor_ref,authority_ref,reason
  ) VALUES (
    v_career.career_episode_id,v_career.career_id,p_personnel_id,'rank_changed',p_effective_tick,NULL,
    v_career.career_stage,v_career.career_status,
    p_source_ref||':event:'||p_personnel_id::text,p_actor_ref,p_authority_ref,p_reason
  );

  RETURN v_assignment_id;
END
$function$;

REVOKE ALL ON FUNCTION sw_police.assign_npc_initial_constable_rank(uuid,text,bigint,text,text,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.assign_npc_initial_constable_rank(uuid,text,bigint,text,text,text,text,text,text) FROM sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.assign_npc_initial_constable_rank(uuid,text,bigint,text,text,text,text,text,text) TO sw_game_command;

COMMIT;
