BEGIN;
-- Allow controlled NPC post appointments in offline tick-zero opening state.

SET LOCAL ROLE sw_police_career_owner;
DO $preflight$
BEGIN
  IF to_regclass('sw_police.career_episode') IS NULL
     OR to_regclass('sw_police.career_rank_assignment') IS NULL
     OR to_regclass('sw_police.career_post_appointment') IS NULL
     OR to_regclass('sw_police.career_event') IS NULL
     OR to_regclass('sw_police.authorised_post') IS NULL
     OR to_regclass('sw_police.position_definition') IS NULL THEN
    RAISE EXCEPTION 'BP07 career and BP05 post-definition contracts must exist before the post writer';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_police.authorised_post_occupancy_at_tick(
  p_post_id text,p_tick bigint,p_exclude_appointment_id uuid DEFAULT NULL
) RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp07_occupancy$
DECLARE v_status text; v_count integer;
BEGIN
  IF p_post_id IS NULL OR p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'post occupancy requires a post and non-negative tick';
  END IF;
  SELECT post_status INTO STRICT v_status
  FROM sw_police.authorised_post WHERE post_id=p_post_id;
  IF v_status IN ('frozen','abolished') THEN RETURN v_status; END IF;
  SELECT count(*) INTO v_count
  FROM sw_police.career_post_appointment a
  WHERE a.post_id=p_post_id
    AND a.career_post_appointment_id IS DISTINCT FROM p_exclude_appointment_id
    AND a.effective_from_tick<=p_tick
    AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=p_tick);
  IF v_count>1 THEN
    RAISE EXCEPTION 'multiple BP07 appointments occupy post % at tick %',p_post_id,p_tick;
  END IF;
  IF v_count=1 OR v_status='filled' THEN RETURN 'filled'; END IF;
  RETURN 'vacant';
END
$bp07_occupancy$;

CREATE OR REPLACE FUNCTION sw_police.appoint_npc_to_authorised_post(
  p_personnel_id uuid,p_post_id text,p_effective_from_tick bigint,
  p_effective_to_tick bigint,p_actor_ref text,p_authority_ref text,
  p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime,sw_auth
AS $bp07_appointment$
DECLARE
  v_tick bigint; v_state smallint; v_bootstrap boolean; v_player_present boolean;
  v_person_id integer; v_personnel_category text; v_service_state text;
  v_episode record; v_post record; v_rank_order smallint;
  v_appointment_id uuid; v_event_type_id smallint; v_event_id bigint;
  v_event record; v_existing record; v_occupancy text;
BEGIN
  IF p_personnel_id IS NULL OR p_post_id IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<p_effective_from_tick)
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128 THEN
    RAISE EXCEPTION 'NPC post appointment requires a valid personnel, interval and complete authority/provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:post:'||p_post_id,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:personnel:'||p_personnel_id::text,0));

  SELECT world_tick,state,bootstrap_open,player_present
    INTO STRICT v_tick,v_state,v_bootstrap,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF p_effective_from_tick<v_tick THEN
    RAISE EXCEPTION 'NPC post appointment cannot be backdated before the current world tick';
  END IF;
  IF NOT ((v_state=0 AND v_bootstrap AND p_effective_from_tick=0)
       OR (v_state=2 AND v_player_present AND NOT v_bootstrap)
       OR (v_state=0 AND NOT v_player_present AND NOT v_bootstrap AND v_tick=0 AND p_effective_from_tick=0)) THEN
    RAISE EXCEPTION 'NPC post appointment requires an active world, tick-zero bootstrap, or offline tick-zero opening baseline';
  END IF;

  SELECT event_id,source_ref,attributes INTO v_event
  FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.source_ref IS DISTINCT FROM p_source_ref
       OR v_event.attributes->>'personnel_id' IS DISTINCT FROM p_personnel_id::text
       OR v_event.attributes->>'post_id' IS DISTINCT FROM p_post_id
       OR v_event.attributes->>'effective_from_tick' IS DISTINCT FROM p_effective_from_tick::text
       OR v_event.attributes->>'effective_to_tick' IS DISTINCT FROM p_effective_to_tick::text
       OR v_event.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_event.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_event.attributes->>'reason' IS DISTINCT FROM p_reason THEN
      RAISE EXCEPTION 'BP07 post appointment idempotency key was reused for different input';
    END IF;
    v_appointment_id:=(v_event.attributes->>'career_post_appointment_id')::uuid;
    SELECT * INTO STRICT v_existing FROM sw_police.career_post_appointment
      WHERE career_post_appointment_id=v_appointment_id;
    RETURN v_appointment_id;
  END IF;

  SELECT p.person_id,s.personnel_category,s.service_state
    INTO STRICT v_person_id,v_personnel_category,v_service_state
  FROM sw_police.personnel p
  CROSS JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,p_effective_from_tick) s
  WHERE p.personnel_id=p_personnel_id;
  IF v_service_state<>'active' THEN
    RAISE EXCEPTION 'only an actively serving NPC may receive a post appointment';
  END IF;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player-bound personnel cannot be appointed by the NPC Director';
  END IF;

  SELECT c.* INTO STRICT v_episode
  FROM sw_police.career_episode c
  WHERE c.personnel_id=p_personnel_id
    AND c.career_state='active' AND c.career_status='active'
    AND c.effective_from_tick<=p_effective_from_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_from_tick)
  FOR SHARE;
  IF p_effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick<p_effective_to_tick THEN
    RAISE EXCEPTION 'career episode does not cover the requested post appointment interval';
  END IF;

  SELECT ap.post_status,ap.authorised_tick,ap.position_id,
         pd.position_type,pd.minimum_rank_order,pd.maximum_rank_order
    INTO STRICT v_post
  FROM sw_police.authorised_post ap
  JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
  WHERE ap.post_id=p_post_id
;
  IF v_post.authorised_tick>p_effective_from_tick
     OR v_post.post_status IN ('frozen','abolished') THEN
    RAISE EXCEPTION 'post is not authorised and available at the requested tick';
  END IF;
  IF (v_episode.career_track='sworn' AND v_personnel_category<>'sworn_officer')
     OR (v_episode.career_track='civilian' AND v_personnel_category<>'civilian_employee')
     OR (v_episode.career_track='reserve' AND v_personnel_category<>'reserve') THEN
    RAISE EXCEPTION 'career track and BP06 personnel-service category do not agree';
  END IF;
  IF v_post.position_type='sworn' AND v_episode.career_track<>'sworn'
     OR v_post.position_type='civilian' AND v_episode.career_track<>'civilian' THEN
    RAISE EXCEPTION 'career track is not eligible for the post type';
  END IF;
  IF v_post.minimum_rank_order IS NOT NULL THEN
    SELECT rd.rank_order INTO v_rank_order
    FROM sw_police.career_rank_assignment ra
    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
    WHERE ra.career_episode_id=v_episode.career_episode_id
      AND ra.effective_from_tick<=p_effective_from_tick
      AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_from_tick)
      AND (p_effective_to_tick IS NULL OR ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_to_tick)
    ORDER BY ra.effective_from_tick DESC LIMIT 1;
    IF v_rank_order IS NULL OR v_rank_order NOT BETWEEN v_post.minimum_rank_order AND v_post.maximum_rank_order THEN
      RAISE EXCEPTION 'NPC rank is not eligible for the authorised post';
    END IF;
  END IF;

  v_occupancy:=sw_police.authorised_post_occupancy_at_tick(p_post_id,p_effective_from_tick,NULL);
  IF v_occupancy<>'vacant' THEN
    RAISE EXCEPTION 'authorised post % is not vacant at tick % (status=%)',p_post_id,p_effective_from_tick,v_occupancy;
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment a
    WHERE (a.post_id=p_post_id OR a.career_episode_id=v_episode.career_episode_id)
      AND a.effective_from_tick<=COALESCE(p_effective_to_tick,9223372036854775807)
      AND COALESCE(a.effective_to_tick,9223372036854775807)>=p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'post or career episode has an overlapping appointment interval';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.career_post_appointment WHERE source_ref=p_source_ref
            OR idempotency_key=p_idempotency_key) THEN
    RAISE EXCEPTION 'BP07 appointment source/idempotency reference already exists without its event';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type_id
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  v_appointment_id:=gen_random_uuid();
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type_id,clock_timestamp(),p_effective_from_tick,
    'police_personnel',NULL,p_source_ref,
    jsonb_build_object(
      'career_post_appointment_id',v_appointment_id::text,
      'personnel_id',p_personnel_id::text,'post_id',p_post_id,
      'career_episode_id',v_episode.career_episode_id::text,
      'effective_from_tick',p_effective_from_tick::text,
      'effective_to_tick',p_effective_to_tick::text,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_post_appointment(
    career_post_appointment_id,career_episode_id,post_id,effective_from_tick,effective_to_tick,
    source_ref,authority_ref,position_appointment_id,career_id,personnel_id,position_id,
    appointment_type,source_event_id,idempotency_key
  ) VALUES (
    v_appointment_id,v_episode.career_episode_id,p_post_id,p_effective_from_tick,p_effective_to_tick,
    p_source_ref,p_authority_ref,v_appointment_id,v_episode.career_id,p_personnel_id,
    v_post.position_id,'substantive',v_event_id,p_idempotency_key
  );

  INSERT INTO sw_police.career_event(
    career_episode_id,event_kind,effective_tick,source_ref,actor_ref,authority_ref,reason,
    career_id,personnel_id,event_id,resulting_stage,resulting_status
  ) VALUES (
    v_episode.career_episode_id,'post_appointed',p_effective_from_tick,
    p_source_ref||':career-event',p_actor_ref,p_authority_ref,p_reason,
    v_episode.career_id,p_personnel_id,v_event_id,v_episode.career_stage,v_episode.career_status
  );
  RETURN v_appointment_id;
END
$bp07_appointment$;

REVOKE ALL ON FUNCTION sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text)
  TO sw_game_command;
RESET ROLE;
COMMIT;
