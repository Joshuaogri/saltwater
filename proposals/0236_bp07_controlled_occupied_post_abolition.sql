-- BP07 coordinates an occupied authorised-post abolition through the existing
-- controlled transfer writer, then retires only the vacated post slot.
BEGIN;

CREATE FUNCTION sw_police.abolish_occupied_npc_authorised_post(
  p_source_appointment_id uuid,
  p_destination_post_id text,
  p_effective_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_old sw_police.career_post_appointment%ROWTYPE;
  v_old_post sw_police.authorised_post%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_new_appointment uuid;
  v_existing sw_police.authorised_post_event%ROWTYPE;
BEGIN
  IF p_source_appointment_id IS NULL
     OR length(btrim(coalesce(p_destination_post_id,''))) NOT BETWEEN 1 AND 160
     OR p_effective_tick IS NULL OR p_effective_tick<1
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 150
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 150 THEN
    RAISE EXCEPTION 'occupied-post abolition requires a source appointment, replacement post, next-tick date and complete provenance';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick+1 THEN
    RAISE EXCEPTION 'occupied-post abolition requires a running player-present simulation and the next simulation tick';
  END IF;

  SELECT * INTO STRICT v_old
  FROM sw_police.career_post_appointment
  WHERE position_appointment_id=p_source_appointment_id FOR UPDATE;
  SELECT * INTO STRICT v_old_post
  FROM sw_police.authorised_post
  WHERE post_id=v_old.post_id FOR UPDATE;
  SELECT * INTO v_existing
  FROM sw_police.authorised_post_event
  WHERE source_ref=p_source_ref||':ABOLISHED';
  IF FOUND THEN
    IF v_existing.post_id<>v_old.post_id
       OR v_existing.event_code<>'abolished'
       OR v_existing.new_status<>'abolished'
       OR v_existing.effective_tick<>p_effective_tick
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_old_post.post_status<>'abolished' THEN
      RAISE EXCEPTION 'occupied-post abolition replay conflicts with its original decision';
    END IF;
    RETURN sw_police.transfer_npc_between_authorised_posts(
      p_source_appointment_id,p_destination_post_id,p_effective_tick,
      p_actor_ref,p_authority_ref,p_reason,
      p_source_ref||':TRANSFER',p_idempotency_key||':TRANSFER'
    );
  END IF;

  IF v_old.post_id=p_destination_post_id
     OR v_old.appointment_type<>'substantive'
     OR v_old.effective_to_tick IS NOT NULL
     OR v_old_post.post_status<>'filled'
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.career_current_post cp
       WHERE cp.position_appointment_id=v_old.position_appointment_id
     ) THEN
    RAISE EXCEPTION 'abolition requires a currently occupied substantive NPC authorised post';
  END IF;

  -- Reuse the existing immutable transfer/vacate/appointment chain. Its
  -- transaction either moves the incumbent completely or changes nothing.
  v_new_appointment:=sw_police.transfer_npc_between_authorised_posts(
    p_source_appointment_id,p_destination_post_id,p_effective_tick,
    p_actor_ref,p_authority_ref,p_reason,
    p_source_ref||':TRANSFER',p_idempotency_key||':TRANSFER'
  );

  SELECT * INTO STRICT v_old_post
  FROM sw_police.authorised_post
  WHERE post_id=v_old.post_id FOR UPDATE;

  IF sw_police.authorised_post_occupancy_at_tick(
       v_old.post_id,p_effective_tick,NULL
     )<>'vacant'
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.authorised_post_event
       WHERE post_id=v_old.post_id
         AND event_code='vacated' AND new_status='vacant'
         AND effective_tick=p_effective_tick
         AND source_ref='BP07:post-vacated:'||p_source_appointment_id::text
     ) THEN
    RAISE EXCEPTION 'source post must have the controlled transfer vacating event before abolition';
  END IF;

  -- The existing vacate event is authoritative. Reconcile the post's current
  -- status field to its recorded vacant state before applying abolition.
  UPDATE sw_police.authorised_post
  SET post_status='vacant'
  WHERE post_id=v_old.post_id AND post_status='filled';
  UPDATE sw_police.authorised_post
  SET post_status='abolished'
  WHERE post_id=v_old.post_id AND post_status='vacant';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'source post changed before abolition could be committed';
  END IF;

  INSERT INTO sw_police.authorised_post_event(
    post_id,event_code,prior_status,new_status,effective_tick,
    source_ref,actor_ref,reason
  ) VALUES (
    v_old.post_id,'abolished','vacant','abolished',p_effective_tick,
    p_source_ref||':ABOLISHED',p_actor_ref,p_reason
  );

  RETURN v_new_appointment;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.abolish_occupied_npc_authorised_post(uuid,text,bigint,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.abolish_occupied_npc_authorised_post(uuid,text,bigint,text,text,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.abolish_occupied_npc_authorised_post(uuid,text,bigint,text,text,text,text,text) IS
  'Moves an NPC from an occupied substantive authorised post to a same-position replacement through the existing BP07 transfer writer, then abolishes the vacated source post without ending the career or changing substantive rank.';

COMMIT;
