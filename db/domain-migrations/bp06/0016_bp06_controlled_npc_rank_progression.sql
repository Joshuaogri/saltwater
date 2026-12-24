BEGIN;

CREATE TABLE IF NOT EXISTS sw_police.career_rank_progression_event (
  progression_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  career_episode_id uuid NOT NULL REFERENCES sw_police.career_episode(career_episode_id),
  sequence_no smallint NOT NULL CHECK (sequence_no > 0),
  from_rank_code text NOT NULL REFERENCES sw_police.rank_definition(rank_code),
  to_rank_code text NOT NULL REFERENCES sw_police.rank_definition(rank_code),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  transition_kind text NOT NULL CHECK (transition_kind IN ('opening_background','promotion')),
  career_event_id bigint NOT NULL REFERENCES sw_police.career_event(career_event_id),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  decision_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT career_rank_progression_event_person_sequence_uq UNIQUE(personnel_id,sequence_no),
  CONSTRAINT career_rank_progression_event_adjacent_rank_ck CHECK (from_rank_code <> to_rank_code)
);

ALTER TABLE sw_police.career_rank_progression_event OWNER TO sw_police_personnel_owner;

CREATE OR REPLACE FUNCTION sw_police.record_npc_rank_progression(
  p_personnel_id uuid,
  p_from_rank_code text,
  p_target_rank_code text,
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
SET search_path TO 'pg_catalog','sw_police','sw_runtime','sw_auth','sw_governance'
AS $function$
DECLARE
  v_state sw_runtime.state%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_episode sw_police.career_episode%ROWTYPE;
  v_service record;
  v_current sw_police.career_rank_assignment%ROWTYPE;
  v_has_current boolean := false;
  v_from_order smallint;
  v_target_order smallint;
  v_step smallint;
  v_sequence smallint;
  v_from_code text;
  v_to_code text;
  v_transition_kind text;
  v_assignment_id uuid;
  v_existing uuid;
  v_existing_steps integer;
  v_event_id bigint;
  v_reuse_current boolean:=false;
BEGIN
  IF p_personnel_id IS NULL OR p_effective_tick IS NULL OR p_effective_tick < 0
     OR nullif(btrim(p_actor_ref),'') IS NULL
     OR nullif(btrim(p_authority_ref),'') IS NULL
     OR nullif(btrim(p_decision_ref),'') IS NULL
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 8 AND 160
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'rank progression request is incomplete or invalid';
  END IF;

  SELECT * INTO v_state FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR NOT (
       (v_state.state=2 AND v_state.player_present AND NOT v_state.bootstrap_open)
       OR (v_state.state=0 AND NOT v_state.player_present AND NOT v_state.bootstrap_open AND v_state.world_tick=0)
     ) OR p_effective_tick <> v_state.world_tick THEN
    RAISE EXCEPTION 'rank progression requires the active game or the offline tick-zero opening baseline';
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id
  FOR UPDATE;
  IF NOT FOUND OR v_personnel.dossier_state <> 'serving'
     OR v_personnel.identity_link_state <> 'verified'
     OR v_personnel.personnel_category NOT IN ('sworn_officer','reserve')
     OR sw_auth.is_player_person_bound(v_personnel.person_id) THEN
    RAISE EXCEPTION 'rank progression is restricted to verified non-player sworn NPC personnel';
  END IF;

  SELECT * INTO v_episode
  FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id
    AND career_status='active'
    AND career_stage='established'
    AND player_id IS NULL
    AND effective_from_tick <= p_effective_tick
    AND (effective_to_tick IS NULL OR effective_to_tick >= p_effective_tick)
  ORDER BY effective_from_tick DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'active established NPC career episode is required for rank progression';
  END IF;

  SELECT * INTO v_service
  FROM sw_police.personnel_service_at_tick(p_personnel_id,p_effective_tick);
  IF NOT FOUND OR v_service.service_state <> 'active'
     OR v_service.personnel_category <> v_personnel.personnel_category THEN
    RAISE EXCEPTION 'active matching sworn service engagement is required for rank progression';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_decision_ref,p_actor_ref,'rank_progression','police_personnel',p_personnel_id::text,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'rank progression lacks an approved BP30 personnel-scope decision';
  END IF;

  SELECT rank_order INTO v_from_order
  FROM sw_police.rank_definition WHERE rank_code=p_from_rank_code;
  IF NOT FOUND THEN RAISE EXCEPTION 'starting rank % is not defined',p_from_rank_code; END IF;

  SELECT rank_order INTO v_target_order
  FROM sw_police.rank_definition WHERE rank_code=p_target_rank_code;
  IF NOT FOUND OR v_target_order <= v_from_order OR v_target_order > 8 THEN
    RAISE EXCEPTION 'target rank must be a higher defined sworn rank no higher than Deputy Chief';
  END IF;

  SELECT rank_assignment_id INTO v_existing
  FROM sw_police.career_rank_assignment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF NOT EXISTS (
      SELECT 1 FROM sw_police.career_rank_assignment
      WHERE rank_assignment_id=v_existing
        AND personnel_id=p_personnel_id
        AND rank_code=p_target_rank_code
        AND effective_from_tick=p_effective_tick
        AND source_ref=p_source_ref
        AND decision_ref=p_decision_ref
    ) THEN
      RAISE EXCEPTION 'rank progression idempotency key conflicts with different assignment data';
    END IF;
    SELECT count(*) INTO v_existing_steps
    FROM sw_police.career_rank_progression_event
    WHERE personnel_id=p_personnel_id
      AND idempotency_key LIKE p_idempotency_key || ':STEP:%';
    IF v_existing_steps <> v_target_order-v_from_order THEN
      RAISE EXCEPTION 'rank progression replay has incomplete history events';
    END IF;
    RETURN v_existing;
  END IF;

  SELECT * INTO v_current
  FROM sw_police.career_rank_assignment
  WHERE personnel_id=p_personnel_id
    AND effective_from_tick <= p_effective_tick
    AND (effective_to_tick IS NULL OR effective_to_tick >= p_effective_tick)
  ORDER BY effective_from_tick DESC
  LIMIT 1
  FOR UPDATE;
  v_has_current := FOUND;

  IF v_has_current THEN
    IF v_current.rank_code<>p_from_rank_code OR v_target_order<>v_from_order+1 THEN
      RAISE EXCEPTION 'rank progression must advance exactly one rank from the verified current rank';
    END IF;
    IF p_effective_tick=0 AND v_current.effective_from_tick=0
       AND p_from_rank_code='CONSTABLE' AND v_current.idempotency_key LIKE 'BP06:OPENING-CONSTABLE:%' THEN
      -- Reconcile the already-materialised tick-zero Constable row into the approved pre-game rank.
      -- The ordered progression events retain the full Constable-to-target history without overlapping ranks.
      v_reuse_current:=true;
      v_transition_kind:='opening_background';
      v_assignment_id:=v_current.rank_assignment_id;
      UPDATE sw_police.career_rank_assignment
      SET rank_code=p_target_rank_code,decision_ref=p_decision_ref,authority_ref=p_authority_ref,
          source_ref=p_source_ref,idempotency_key=p_idempotency_key
      WHERE rank_assignment_id=v_current.rank_assignment_id
        AND rank_code='CONSTABLE' AND effective_from_tick=0;
      IF NOT FOUND THEN RAISE EXCEPTION 'tick-zero Constable assignment could not be reconciled exactly once'; END IF;
    ELSE
      IF p_effective_tick<=v_current.effective_from_tick THEN
        RAISE EXCEPTION 'ordinary promotion must take effect after the current rank';
      END IF;
      UPDATE sw_police.career_rank_assignment
      SET effective_to_tick=p_effective_tick-1
      WHERE rank_assignment_id=v_current.rank_assignment_id
        AND effective_to_tick IS NULL;
      IF NOT FOUND THEN RAISE EXCEPTION 'current rank assignment could not be closed exactly once'; END IF;
      v_transition_kind:='promotion';
    END IF;
  ELSE
    IF p_from_rank_code<>'CONSTABLE' OR p_effective_tick<>0 THEN
      RAISE EXCEPTION 'opening background progression must begin at Constable at tick zero';
    END IF;
    v_transition_kind:='opening_background';
  END IF;


  SELECT coalesce(max(sequence_no),0)+1 INTO v_sequence
  FROM sw_police.career_rank_progression_event
  WHERE personnel_id=p_personnel_id;

  FOR v_step IN (v_from_order+1)..v_target_order LOOP
    SELECT rank_code INTO v_from_code
    FROM sw_police.rank_definition WHERE rank_order=v_step-1;
    SELECT rank_code INTO v_to_code
    FROM sw_police.rank_definition WHERE rank_order=v_step;
    IF v_from_code IS NULL OR v_to_code IS NULL THEN
      RAISE EXCEPTION 'rank progression path has a missing intermediate rank at order %',v_step;
    END IF;

    INSERT INTO sw_police.career_event(
      career_episode_id,event_kind,effective_tick,source_ref,actor_ref,authority_ref,
      reason,career_id,personnel_id,event_id,resulting_stage,resulting_status
    ) VALUES (
      v_episode.career_episode_id,'promotion_recorded',p_effective_tick,
      p_source_ref || ':STEP:' || lpad((v_step-v_from_order)::text,2,'0'),
      p_actor_ref,p_authority_ref,
      p_reason || ' (' || v_from_code || ' to ' || v_to_code || ')',
      v_episode.career_id,p_personnel_id,NULL,'established','active'
    ) RETURNING career_event_id INTO v_event_id;

    INSERT INTO sw_police.career_rank_progression_event(
      personnel_id,career_episode_id,sequence_no,from_rank_code,to_rank_code,
      effective_tick,transition_kind,career_event_id,actor_ref,authority_ref,
      decision_ref,reason,source_ref,idempotency_key
    ) VALUES (
      p_personnel_id,v_episode.career_episode_id,
      v_sequence + (v_step-v_from_order-1),
      v_from_code,v_to_code,p_effective_tick,v_transition_kind,v_event_id,
      p_actor_ref,p_authority_ref,p_decision_ref,p_reason,
      p_source_ref || ':STEP:' || lpad((v_step-v_from_order)::text,2,'0'),
      p_idempotency_key || ':STEP:' || (v_step-v_from_order)::text
    );
  END LOOP;

  IF NOT v_reuse_current THEN
    v_assignment_id:=md5(p_idempotency_key||':rank-assignment')::uuid;
    INSERT INTO sw_police.career_rank_assignment(
      career_rank_assignment_id,rank_assignment_id,career_id,personnel_id,rank_code,effective_from_tick,
      effective_to_tick,decision_ref,authority_ref,source_ref,idempotency_key,
      assignment_type,career_episode_id,source_event_id
    ) VALUES (
      v_assignment_id,v_assignment_id,v_episode.career_id,p_personnel_id,p_target_rank_code,
      p_effective_tick,NULL,p_decision_ref,p_authority_ref,p_source_ref,
      p_idempotency_key,'substantive',v_episode.career_episode_id,NULL
    );
  END IF;

  RETURN v_assignment_id;
END;
$function$;

ALTER FUNCTION sw_police.record_npc_rank_progression(uuid,text,text,bigint,text,text,text,text,text,text)
  OWNER TO sw_police_personnel_owner;

GRANT USAGE ON SCHEMA sw_police,sw_runtime,sw_auth,sw_governance TO sw_police_personnel_owner;
GRANT SELECT,INSERT,UPDATE ON sw_police.career_rank_assignment TO sw_police_personnel_owner;
GRANT SELECT ON sw_police.career_episode,sw_police.rank_definition TO sw_police_personnel_owner;
-- The SECURITY DEFINER rank writer reads the active career episode before recording each step.
GRANT SELECT ON sw_police.career_episode TO sw_police_personnel_owner;
-- Creating the progression-event FK requires REFERENCES on the episode parent table.
GRANT REFERENCES ON sw_police.career_episode TO sw_police_personnel_owner;
GRANT SELECT,UPDATE ON sw_runtime.state TO sw_police_personnel_owner;
GRANT EXECUTE ON FUNCTION sw_police.personnel_service_at_tick(uuid,bigint) TO sw_police_personnel_owner;
GRANT INSERT,SELECT ON sw_police.career_event TO sw_police_personnel_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_police.career_event_career_event_id_seq TO sw_police_personnel_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_police_personnel_owner;
GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer)
  TO sw_police_personnel_owner;
GRANT USAGE ON SCHEMA sw_police TO sw_hr_owner;
GRANT SELECT ON sw_police.opening_personnel_cohort_member TO sw_hr_owner;
GRANT SELECT ON sw_police.career_rank_progression_event TO sw_police_owner;
GRANT SELECT,INSERT ON sw_police.career_rank_progression_event TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_npc_rank_progression(uuid,text,text,bigint,text,text,text,text,text,text)
  TO sw_game_command;
COMMIT;
