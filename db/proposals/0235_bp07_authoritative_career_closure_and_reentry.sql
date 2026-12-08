-- BP07 closes NPC career episodes from authoritative BP06 terminal service events.
-- Re-entry creates a new linked episode without restoring rank, post or service credit.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CAREER_ENDED','Authoritative police career episode closed')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.close_npc_career_on_terminal_service(
  p_appointment_id uuid,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core,sw_people
AS $bp07$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_service_event sw_police.personnel_service_event%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_existing sw_core.simulation_event%ROWTYPE;
  v_post record;
BEGIN
  IF p_appointment_id IS NULL
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'career closure requires an appointment and complete decision provenance';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC career closure requires a running, player-present simulation';
  END IF;

  SELECT * INTO STRICT v_engagement
  FROM sw_police.personnel_service_engagement
  WHERE appointment_id=p_appointment_id FOR UPDATE;
  IF v_engagement.service_state NOT IN ('separated','deceased') OR v_engagement.effective_to_tick IS NULL THEN
    RAISE EXCEPTION 'career closure requires an authoritative BP06 separation or death service state';
  END IF;

  SELECT * INTO STRICT v_service_event
  FROM sw_police.personnel_service_event
  WHERE appointment_id=p_appointment_id
    AND new_state=v_engagement.service_state
    AND event_kind='service_state_changed'
  ORDER BY effective_tick DESC,service_event_id DESC
  LIMIT 1;
  IF v_service_event.effective_tick<>v_engagement.effective_to_tick
     OR v_service_event.effective_tick>v_runtime.world_tick THEN
    RAISE EXCEPTION 'career closure requires the current effective BP06 terminal service event no later than the committed tick';
  END IF;

  SELECT * INTO STRICT v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=v_engagement.personnel_id FOR UPDATE;
  IF EXISTS (
    SELECT 1 FROM sw_player.identity_binding
    WHERE person_id=v_personnel.person_id
  ) THEN
    RAISE EXCEPTION 'NPC career closure pathway cannot close a player-bound career';
  END IF;

  SELECT * INTO v_existing
  FROM sw_core.simulation_event
  WHERE idempotency_key='SW-BP07:CAREER-CLOSE:'||p_source_ref;
  IF FOUND THEN
    IF v_existing.attributes->>'appointment_id'<>p_appointment_id::text
       OR v_existing.attributes->>'service_event_id'<>v_service_event.service_event_id::text
       OR v_existing.attributes->>'service_state'<>v_engagement.service_state
       OR v_existing.source_ref<>p_source_ref
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.career_event
         WHERE event_id=v_existing.event_id AND event_kind='career_ended'
       ) THEN
      RAISE EXCEPTION 'career closure replay conflicts with a different or incomplete terminal transition';
    END IF;
    RETURN v_existing.event_id;
  END IF;

  SELECT * INTO v_career
  FROM sw_police.career_episode
  WHERE personnel_id=v_engagement.personnel_id
    AND player_id IS NULL AND career_status='active'
  ORDER BY started_tick DESC,career_id
  LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'career closure requires one active NPC career episode';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.career_episode
    WHERE personnel_id=v_engagement.personnel_id
      AND player_id IS NULL AND career_status='active'
      AND career_id<>v_career.career_id
  ) THEN
    RAISE EXCEPTION 'multiple active NPC career episodes prevent controlled closure';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_ENDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',
    v_personnel.person_id,p_source_ref,
    jsonb_build_object(
      'operation','npc_career_closed_from_bp06_terminal_service',
      'personnel_id',v_engagement.personnel_id,
      'career_id',v_career.career_id,
      'appointment_id',p_appointment_id,
      'service_event_id',v_service_event.service_event_id,
      'service_state',v_engagement.service_state,
      'effective_tick',v_service_event.effective_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'reason',p_reason,'player_controlled',false
    ),
    'SW-BP07:CAREER-CLOSE:'||p_source_ref
  ) RETURNING event_id INTO v_event_id;

  UPDATE sw_police.career_episode
  SET career_status='ended'
  WHERE career_id=v_career.career_id AND career_status='active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NPC career changed before terminal closure could be recorded';
  END IF;

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,prior_stage,resulting_stage,
    prior_status,resulting_status,effective_tick,actor_ref,authority_ref,
    source_ref,reason
  ) VALUES (
    v_event_id,v_career.career_id,v_engagement.personnel_id,'career_ended',
    v_career.career_stage,v_career.career_stage,'active','ended',
    v_service_event.effective_tick,p_actor_ref,p_authority_ref,
    p_source_ref,p_reason
  );

  -- End linked BP08 memberships and release posts without deleting immutable appointments.
  UPDATE sw_police.unit_membership
  SET actual_end_tick=least(
    coalesce(planned_end_tick,v_service_event.effective_tick-1),
    v_service_event.effective_tick-1
  )
  WHERE personnel_id=v_engagement.personnel_id
    AND actual_end_tick IS NULL
    AND effective_from_tick<v_service_event.effective_tick;

  FOR v_post IN
    SELECT p.post_id
    FROM sw_police.authorised_post p
    WHERE p.post_status='filled'
      AND EXISTS (
        SELECT 1 FROM sw_police.career_post_appointment a
        WHERE a.post_id=p.post_id AND a.career_id=v_career.career_id
          AND a.effective_from_tick<=v_service_event.effective_tick
          AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=v_service_event.effective_tick)
      )
      AND sw_police.authorised_post_occupancy_at_tick(
        p.post_id,v_service_event.effective_tick,NULL
      )='vacant'
    FOR UPDATE OF p
  LOOP
    UPDATE sw_police.authorised_post
    SET post_status='vacant'
    WHERE post_id=v_post.post_id AND post_status='filled';
    INSERT INTO sw_police.authorised_post_event(
      post_id,event_code,prior_status,new_status,effective_tick,
      source_ref,actor_ref,reason
    ) VALUES (
      v_post.post_id,'vacated','filled','vacant',v_service_event.effective_tick,
      p_source_ref||':post-vacated:'||v_post.post_id,
      p_actor_ref,p_reason
    );
  END LOOP;

  RETURN v_event_id;
END
$bp07$;

CREATE FUNCTION sw_police.open_npc_reentry_career(
  p_appointment_id uuid,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_prior_count integer;
  v_episode_no integer;
  v_career_id uuid;
  v_event_type smallint;
  v_event_id bigint;
  v_existing sw_core.simulation_event%ROWTYPE;
BEGIN
  IF p_appointment_id IS NULL
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'NPC re-entry requires an appointment and complete decision provenance';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC re-entry requires a running, player-present simulation';
  END IF;
  SELECT * INTO STRICT v_engagement
  FROM sw_police.personnel_service_engagement
  WHERE appointment_id=p_appointment_id FOR UPDATE;
  IF v_engagement.appointment_type<>'rehire'
     OR v_engagement.service_state<>'active'
     OR v_engagement.effective_from_tick>v_runtime.world_tick THEN
    RAISE EXCEPTION 're-entry requires an active, effective BP06 rehire appointment';
  END IF;
  SELECT * INTO STRICT v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=v_engagement.personnel_id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_personnel.person_id) THEN
    RAISE EXCEPTION 'NPC re-entry pathway cannot create a career for a player-bound identity';
  END IF;
  SELECT * INTO v_existing
  FROM sw_core.simulation_event
  WHERE idempotency_key='SW-BP07:CAREER-REENTRY:'||p_source_ref;
  IF FOUND THEN
    SELECT career_id INTO v_career_id
    FROM sw_police.career_episode
    WHERE start_event_id=v_existing.event_id;
    IF v_career_id IS NULL
       OR v_existing.attributes->>'appointment_id'<>p_appointment_id::text
       OR v_existing.attributes->>'personnel_id'<>v_engagement.personnel_id::text
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'NPC re-entry replay conflicts with a different or incomplete career episode';
    END IF;
    RETURN v_career_id;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.career_episode
    WHERE personnel_id=v_engagement.personnel_id
      AND player_id IS NULL AND career_status IN ('active','suspended')
  ) THEN
    RAISE EXCEPTION 'NPC re-entry requires the previous career episode to be closed';
  END IF;
  SELECT count(*),coalesce(max(episode_no),0)+1
    INTO v_prior_count,v_episode_no
  FROM sw_police.career_episode
  WHERE personnel_id=v_engagement.personnel_id AND player_id IS NULL;
  IF v_prior_count<1 THEN
    RAISE EXCEPTION 'NPC re-entry requires a preserved prior career episode';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  v_career_id:=gen_random_uuid();
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',
    v_personnel.person_id,p_source_ref,
    jsonb_build_object(
      'operation','npc_reentry_new_career_episode',
      'personnel_id',v_engagement.personnel_id,
      'appointment_id',p_appointment_id,
      'career_id',v_career_id,'episode_no',v_episode_no,
      'career_stage','recruit',
      'effective_start_tick',v_engagement.effective_from_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'reason',p_reason,'prior_rank_restored',false,
      'prior_post_restored',false,'prior_service_credit_inferred',false
    ),
    'SW-BP07:CAREER-REENTRY:'||p_source_ref
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,
    career_status,started_tick,start_event_id
  ) VALUES (
    v_career_id,NULL,v_engagement.personnel_id,v_episode_no,'recruit',
    'active',v_engagement.effective_from_tick,v_event_id
  );
  RETURN v_career_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.close_npc_career_on_terminal_service(uuid,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.open_npc_reentry_career(uuid,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.close_npc_career_on_terminal_service(uuid,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.open_npc_reentry_career(uuid,text,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.close_npc_career_on_terminal_service(uuid,text,text,text,text) IS
  'Closes an NPC career only after an authoritative BP06 separation or death event; preserves all history and releases linked BP08 membership/posts.';
COMMENT ON FUNCTION sw_police.open_npc_reentry_career(uuid,text,text,text,text) IS
  'Creates a new linked NPC career episode after an authorised BP06 rehire. Prior rank, post and service credit are not automatically restored.';

COMMIT;
