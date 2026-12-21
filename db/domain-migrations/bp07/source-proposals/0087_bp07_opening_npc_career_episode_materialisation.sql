-- BP07 opening NPC career episode materialisation.
-- Creates established career episodes for already-provisioned BP06 NPC personnel.
-- Does not assign substantive ranks, authorised posts or BP08 unit memberships.
-- Disposable/source proposal only; no production Neon deployment is authorised.
-- Acceptance: tests BP03-to-BP07 opening NPC career creation and replay.
BEGIN;

CREATE OR REPLACE FUNCTION sw_runtime.guard_event_insert() RETURNS trigger
LANGUAGE plpgsql AS $guard$
DECLARE
  runtime_state smallint;
  present boolean;
  current_tick bigint;
  event_code text;
BEGIN
  SELECT state,player_present,world_tick INTO runtime_state,present,current_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'runtime state singleton is missing'; END IF;
  SELECT et.event_code INTO event_code FROM sw_core.event_type et
  WHERE et.event_type_id=NEW.event_type_id;
  IF event_code IS NULL THEN RAISE EXCEPTION 'unknown event type'; END IF;
  IF NEW.world_tick<>current_tick THEN RAISE EXCEPTION 'event world_tick must equal the committed runtime tick'; END IF;
  IF event_code IN ('RUNTIME_READY','RUNTIME_START','RUNTIME_PAUSE','RUNTIME_RESUME','RUNTIME_STOP','RUNTIME_RECOVERY') THEN
    RETURN NEW;
  END IF;
  IF runtime_state=1 AND current_tick=0
     AND (SELECT bootstrap_open FROM sw_runtime.state WHERE singleton=1)
     AND event_code IN ('GEO_CREATED','GEO_VERSIONED','PERSON_CREATED',
       'POPULATION_STATE_CHANGED','RESIDENCE_CHANGED','PERSONNEL_APPOINTED',
       'CAREER_EPISODE_OPENED') THEN
    RETURN NEW;
  END IF;
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE OR REPLACE FUNCTION sw_police.record_career_episode_opening()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
DECLARE
  v_actor_ref text;
  v_authority_ref text;
  v_reason text;
BEGIN
  IF NEW.player_id IS NULL THEN
    v_actor_ref := 'domain:personnel-provisioning';
    v_authority_ref := 'BP06:opening-police-cohort';
    v_reason := 'Established NPC career episode opened from the canonical BP06 personnel dossier';
  ELSE
    v_actor_ref := 'domain:recruitment';
    v_authority_ref := 'accepted-recruit-intake';
    v_reason := 'Initial career episode opened after accepted appointment';
  END IF;

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,resulting_stage,resulting_status,
    effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    NEW.start_event_id,NEW.career_id,NEW.personnel_id,'career_opened',
    NEW.career_stage,NEW.career_status,NEW.started_tick,v_actor_ref,
    v_authority_ref,'BP07:career-open:'||NEW.career_id::text,v_reason
  );
  RETURN NEW;
END
$bp07$;

CREATE FUNCTION sw_police.open_npc_career_episode(
  p_personnel_id uuid,
  p_source_ref text
) RETURNS uuid
LANGUAGE plpgsql
AS $bp07$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_person sw_people.person%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_episode%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_career_id uuid;
  v_key text;
BEGIN
  IF p_personnel_id IS NULL OR p_source_ref IS NULL
     OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'personnel identity and bounded source reference are required';
  END IF;

  v_key := 'SW-BP07:NPC-CAREER-OPEN:'||p_personnel_id::text;
  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id
  FOR UPDATE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'established' THEN
    RAISE EXCEPTION 'NPC career opening requires active established BP06 personnel';
  END IF;

  SELECT * INTO v_person
  FROM sw_people.person
  WHERE person_id=v_personnel.person_id
  FOR SHARE;
  IF NOT FOUND OR NOT EXISTS (
    SELECT 1 FROM sw_people.population_state ps
    WHERE ps.person_id=v_personnel.person_id
      AND ps.life_status=1 AND ps.scope_status=1
  ) THEN
    RAISE EXCEPTION 'NPC career opening requires a living population-included BP03 person';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_player.identity_binding b
    WHERE b.person_id=v_personnel.person_id
  ) THEN
    RAISE EXCEPTION 'player-bound identity cannot receive an NPC career episode';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id AND player_id IS NULL
    AND career_status IN ('active','suspended')
  FOR UPDATE;
  IF FOUND THEN
    IF EXISTS (SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=v_key)
       AND v_existing.start_event_id=(SELECT event_id FROM sw_core.simulation_event WHERE idempotency_key=v_key) THEN
      RETURN v_existing.career_id;
    END IF;
    RAISE EXCEPTION 'active NPC career episode already exists under a different source';
  END IF;

  SELECT * INTO v_runtime
  FROM sw_runtime.state
  WHERE singleton=1
  FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>1 OR v_runtime.player_present
     OR NOT v_runtime.bootstrap_open OR v_runtime.world_tick<>0 THEN
    RAISE EXCEPTION 'opening NPC career episodes requires the tick-zero ready bootstrap window';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_career_episode_opened',
      'personnel_id',p_personnel_id,
      'career_stage','established',
      'personnel_category',v_personnel.personnel_category,
      'player_controlled',false
    ),
    v_key
  ) RETURNING event_id INTO v_event_id;

  v_career_id := gen_random_uuid();
  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,
    started_tick,start_event_id
  ) VALUES (
    v_career_id,NULL,p_personnel_id,1,'established','active',
    v_runtime.world_tick,v_event_id
  );

  RETURN v_career_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.open_npc_career_episode(uuid,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMIT;
