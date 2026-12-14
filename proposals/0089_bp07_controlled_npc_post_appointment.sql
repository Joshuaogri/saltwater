-- BP07 controlled NPC authorised-post appointment writer.
-- Reuses BP06 service, BP07 career/rank/post guards and BP08 membership trigger.
-- This writer appoints an already-ranked NPC to one substantive post; it does not
-- create personnel, careers, ranks, promotions, player bindings or unit memberships.
-- Disposable/source proposal only. Do not deploy to production Neon without approval.
BEGIN;

CREATE FUNCTION sw_police.appoint_npc_to_authorised_post(
  p_personnel_id uuid,
  p_post_id text,
  p_appointment_type text,
  p_effective_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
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
  v_post sw_police.authorised_post%ROWTYPE;
  v_position sw_police.position_definition%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_post_appointment%ROWTYPE;
  v_existing_event sw_core.simulation_event%ROWTYPE;
  v_service_count integer;
  v_person_id integer;
  v_event_type smallint;
  v_event_id bigint;
  v_appointment_id uuid;
  v_occupancy text;
BEGIN
  IF p_personnel_id IS NULL OR p_post_id IS NULL
     OR length(btrim(p_post_id)) NOT BETWEEN 1 AND 160
     OR p_appointment_type IS DISTINCT FROM 'substantive'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'NPC appointment requires a personnel identity, substantive post, effective tick and complete bounded provenance';
  END IF;

  -- Serialize identical requests globally, then serialize competing occupancy
  -- requests for the same personnel and authorised post.
  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp07:npc-post-idempotency:'||p_idempotency_key,0)
  );

  SELECT * INTO v_existing
  FROM sw_police.career_post_appointment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.personnel_id<>p_personnel_id
       OR v_existing.post_id<>p_post_id
       OR v_existing.appointment_type<>p_appointment_type
       OR v_existing.effective_from_tick<>p_effective_tick
       OR v_existing.authority_ref<>p_authority_ref THEN
      RAISE EXCEPTION 'NPC post appointment idempotency key conflicts with a different request';
    END IF;
    SELECT * INTO v_existing_event
    FROM sw_core.simulation_event
    WHERE event_id=v_existing.source_event_id;
    IF NOT FOUND
       OR v_existing_event.source_ref<>p_source_ref
       OR v_existing_event.attributes->>'actor_ref'<>p_actor_ref
       OR v_existing_event.attributes->>'reason'<>p_reason THEN
      RAISE EXCEPTION 'NPC post appointment replay provenance differs from the original request';
    END IF;
    RETURN v_existing.position_appointment_id;
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id
  FOR UPDATE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'established' THEN
    RAISE EXCEPTION 'NPC post appointment requires active established BP06 personnel';
  END IF;
  v_person_id:=v_personnel.person_id;

  IF EXISTS (
    SELECT 1 FROM sw_player.identity_binding b
    WHERE b.person_id=v_person_id
  ) THEN
    RAISE EXCEPTION 'player-bound identities cannot use the NPC appointment pathway';
  END IF;

  SELECT * INTO v_career
  FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id
    AND player_id IS NULL
    AND career_status='active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NPC appointment requires one active non-player career episode';
  END IF;

  SELECT count(*) INTO v_service_count
  FROM sw_police.personnel_service_engagement e
  WHERE e.personnel_id=p_personnel_id
    AND e.is_primary
    AND e.personnel_category=v_personnel.personnel_category
    AND e.service_state='active'
    AND e.effective_from_tick<=p_effective_tick
    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_effective_tick);
  IF v_service_count<>1 THEN
    RAISE EXCEPTION 'NPC appointment requires exactly one active primary BP06 service engagement at the effective tick';
  END IF;
  IF v_personnel.personnel_category NOT IN
     ('sworn_officer','civilian_employee','technical_professional','auxiliary') THEN
    RAISE EXCEPTION 'contractor and unsupported personnel categories cannot occupy authorised police posts';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment prior
    WHERE prior.personnel_id=p_personnel_id
      AND prior.appointment_type='substantive'
      AND prior.effective_from_tick<=p_effective_tick
      AND (prior.effective_to_tick IS NULL OR prior.effective_to_tick>=p_effective_tick)
  ) THEN
    RAISE EXCEPTION 'NPC already holds a substantive authorised post at the requested effective tick';
  END IF;

  SELECT * INTO v_runtime
  FROM sw_runtime.state
  WHERE singleton=1
  FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC appointments require the simulation to be running with the player present';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'NPC appointment cannot be backdated before the current simulation tick';
  END IF;

  SELECT * INTO v_post
  FROM sw_police.authorised_post
  WHERE post_id=p_post_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown authorised post'; END IF;

  SELECT * INTO v_position
  FROM sw_police.position_definition
  WHERE position_id=v_post.position_id
  FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'authorised post has no valid position definition'; END IF;

  IF p_effective_tick<v_post.authorised_tick THEN
    RAISE EXCEPTION 'NPC appointment cannot predate the authorised post';
  END IF;

  IF (v_position.position_type='sworn'
      AND v_personnel.personnel_category<>'sworn_officer')
     OR (v_position.position_type='civilian'
      AND v_personnel.personnel_category='sworn_officer') THEN
    RAISE EXCEPTION 'personnel category is incompatible with the authorised position type';
  END IF;

  v_occupancy:=sw_police.authorised_post_occupancy_at_tick(
    p_post_id,p_effective_tick,NULL
  );
  IF v_occupancy IS DISTINCT FROM 'vacant' THEN
    RAISE EXCEPTION 'NPC appointment requires a vacant authorised post at its effective tick';
  END IF;

  -- The rank eligibility trigger on career_post_appointment is the single
  -- authoritative substantive-rank range guard for sworn and mixed positions.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type
  WHERE event_code='CAREER_POST_APPOINTED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_authorised_post_appointment',
      'personnel_id',p_personnel_id,
      'career_id',v_career.career_id,
      'post_id',p_post_id,
      'position_id',v_post.position_id,
      'appointment_type',p_appointment_type,
      'effective_tick',p_effective_tick,
      'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,
      'reason',p_reason,
      'player_controlled',false
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_appointment_id:=gen_random_uuid();
  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,source_event_id,authority_ref,idempotency_key
  ) VALUES (
    v_appointment_id,v_career.career_id,p_personnel_id,p_post_id,
    v_post.position_id,p_appointment_type,p_effective_tick,
    v_event_id,p_authority_ref,p_idempotency_key
  );

  -- Existing BP07 trigger records the career/post history and BP08's trigger
  -- creates the effective unit membership in this same transaction.
  RETURN v_appointment_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.appoint_npc_to_authorised_post(
  uuid,text,text,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.appoint_npc_to_authorised_post(
  uuid,text,text,bigint,text,text,text,text,text
) TO sw_game_command;

COMMIT;
