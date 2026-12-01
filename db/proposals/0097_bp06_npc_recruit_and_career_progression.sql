-- BP06 minimal NPC recruit-to-established career pathway.
-- Reuses canonical BP03 people, BP06 service dossiers and BP07 career/post records.
-- NPC simulation supervision is recorded without requiring a human-player approver.
-- Disposable CI/source proposal only until separately approved for production.
BEGIN;

ALTER TABLE sw_police.recruit_supervisor_authorisation
  ALTER COLUMN authorised_by_principal_id DROP NOT NULL;

CREATE OR REPLACE FUNCTION sw_police.create_personnel_service_dossier()
RETURNS trigger LANGUAGE plpgsql AS $bp06$
DECLARE
  v_appointment_id uuid:=gen_random_uuid();
  v_supervisor_personnel_id uuid;
  v_authorised_by uuid;
  v_authority_source text;
  v_appointment_type text;
BEGIN
  v_appointment_type:=CASE
    WHEN NEW.service_standing='recruit' THEN 'recruit_entry'
    WHEN NEW.personnel_category='sworn_officer' THEN 'direct_entry'
    ELSE 'civilian_appointment'
  END;

  INSERT INTO sw_police.personnel_service_engagement(
    appointment_id,personnel_id,personnel_category,appointment_type,service_state,
    is_primary,effective_from_tick,appointment_event_id,appointment_source,source_ref
  ) VALUES (
    v_appointment_id,NEW.personnel_id,NEW.personnel_category,v_appointment_type,'active',
    true,NEW.appointment_tick,NEW.appointment_event_id,NEW.appointment_source,
    'BP06:personnel-appointment:'||NEW.personnel_id::text
  );

  INSERT INTO sw_police.personnel_service_event(
    event_id,personnel_id,appointment_id,event_kind,new_state,effective_tick,
    actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    NEW.appointment_event_id,NEW.personnel_id,v_appointment_id,'appointed','active',
    NEW.appointment_tick,'domain:npc-personnel-recruitment',NEW.appointment_source,
    'BP06:personnel-appointment:'||NEW.personnel_id::text,
    'Personnel dossier and primary service engagement created'
  );

  INSERT INTO sw_police.service_number_history(
    personnel_id,service_number,event_kind,effective_tick,source_ref
  ) VALUES (
    NEW.personnel_id,NEW.service_number,'issued',NEW.appointment_tick,
    'BP06:service-number:'||NEW.personnel_id::text
  );

  IF NEW.service_standing='recruit' THEN
    SELECT p.personnel_id INTO v_supervisor_personnel_id
    FROM sw_police.personnel p
    WHERE p.person_id=NEW.supervisor_person_id
      AND p.service_status='active' AND p.service_standing='established';
    IF v_supervisor_personnel_id IS NULL THEN
      RAISE EXCEPTION 'recruit appointment requires one active established personnel supervisor';
    END IF;

    SELECT a.authorised_by_principal_id,a.authority_source
      INTO v_authorised_by,v_authority_source
    FROM sw_police.recruit_supervisor_authorisation a
    WHERE a.person_id=NEW.supervisor_person_id;

    IF NOT FOUND OR (v_authorised_by IS NULL
       AND v_authority_source IS DISTINCT FROM 'simulation:npc-recruitment') THEN
      RAISE EXCEPTION 'recruit supervisor authorisation is missing';
    END IF;

    INSERT INTO sw_police.personnel_supervision_link(
      supervision_link_id,supervisor_personnel_id,supervisee_personnel_id,
      relationship_type,effective_from_tick,authority_source,
      authorised_by_principal_id,source_ref
    ) VALUES (
      'SWPS-SUP-'||NEW.personnel_id::text,v_supervisor_personnel_id,NEW.personnel_id,
      'recruit_supervisor',NEW.appointment_tick,v_authority_source,
      v_authorised_by,'BP06:recruit-supervision:'||NEW.personnel_id::text
    );
  END IF;
  RETURN NEW;
END
$bp06$;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('CAREER_PROBATION_REVIEWED','NPC career progressed from recruit to probationary service'),
 ('CAREER_PROBATION_CONFIRMED','NPC probation was confirmed and established service began')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.recruit_npc_officer(
  p_person_id integer,
  p_supervisor_person_id integer,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS TABLE(personnel_id uuid,career_id uuid,service_number text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp06$
DECLARE
  v_person sw_people.person%ROWTYPE;
  v_supervisor sw_police.personnel%ROWTYPE;
  v_population sw_people.population_state%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.personnel%ROWTYPE;
  v_existing_career sw_police.career_episode%ROWTYPE;
  v_existing_event sw_core.simulation_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_personnel_id uuid;
  v_career_id uuid;
  v_service_number text;
  v_episode smallint;
  v_authorisation sw_police.recruit_supervisor_authorisation%ROWTYPE;
BEGIN
  IF p_person_id IS NULL OR p_person_id<1 OR p_supervisor_person_id IS NULL
     OR p_supervisor_person_id<1
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 160 THEN
    RAISE EXCEPTION 'NPC recruit intake requires a canonical person, supervisor and complete bounded provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp06:npc-recruit:'||p_idempotency_key,0)
  );

  SELECT * INTO v_existing
  FROM sw_police.personnel WHERE person_id=p_person_id FOR UPDATE;
  IF FOUND THEN
    SELECT * INTO v_existing_career
    FROM sw_police.career_episode
    WHERE personnel_id=v_existing.personnel_id AND player_id IS NULL
      AND career_status='active';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'existing NPC personnel dossier has no active non-player career episode';
    END IF;
    SELECT * INTO v_existing_event FROM sw_core.simulation_event
    WHERE idempotency_key=p_idempotency_key||':PERSONNEL';
    IF FOUND
       AND v_existing.supervisor_person_id=p_supervisor_person_id
       AND v_existing_event.source_ref=p_source_ref
       AND v_existing_event.attributes->>'actor_ref'=p_actor_ref
       AND v_existing_event.attributes->>'authority_ref'=p_authority_ref
       AND v_existing_event.attributes->>'reason'=p_reason THEN
      RETURN QUERY SELECT v_existing.personnel_id,v_existing_career.career_id,v_existing.service_number;
      RETURN;
    END IF;
    RAISE EXCEPTION 'canonical person already has a personnel dossier';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC recruitment requires a running, player-present simulation';
  END IF;

  SELECT * INTO v_person FROM sw_people.person
  WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NPC recruit person identity does not exist'; END IF;
  SELECT * INTO v_population FROM sw_people.population_state
  WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_population.life_status<>1 OR v_population.scope_status<>1 THEN
    RAISE EXCEPTION 'NPC recruit must be a living, population-included person';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=p_person_id) THEN
    RAISE EXCEPTION 'player-bound identities cannot enter NPC recruitment';
  END IF;

  SELECT * INTO v_supervisor FROM sw_police.personnel
  WHERE person_id=p_supervisor_person_id FOR SHARE;
  IF NOT FOUND OR v_supervisor.service_status<>'active'
     OR v_supervisor.service_standing<>'established'
     OR v_supervisor.personnel_category<>'sworn_officer' THEN
    RAISE EXCEPTION 'NPC recruit supervisor must be active established sworn personnel';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=p_supervisor_person_id) THEN
    RAISE EXCEPTION 'NPC recruit supervisor must be an NPC officer';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp06:npc-recruit-supervisor:'||p_supervisor_person_id::text,0)
  );

  INSERT INTO sw_police.recruit_supervisor_authorisation(
    person_id,authorised_by_principal_id,authority_source,effective_tick
  ) VALUES (
    p_supervisor_person_id,NULL,'simulation:npc-recruitment',v_runtime.world_tick
  ) ON CONFLICT(person_id) DO NOTHING;

  SELECT * INTO v_authorisation
  FROM sw_police.recruit_supervisor_authorisation
  WHERE person_id=p_supervisor_person_id FOR UPDATE;
  IF NOT FOUND OR (
    v_authorisation.authorised_by_principal_id IS NULL
    AND v_authorisation.authority_source IS DISTINCT FROM 'simulation:npc-recruitment'
  ) THEN
    RAISE EXCEPTION 'NPC recruit supervisor has no valid simulation or principal authorisation';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',p_person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_recruitment',
      'personnel_category','sworn_officer',
      'service_standing','recruit',
      'supervisor_person_id',p_supervisor_person_id,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'reason',p_reason,'player_controlled',false
    ),
    p_idempotency_key||':PERSONNEL'
  ) RETURNING event_id INTO v_event_id;

  v_personnel_id:=gen_random_uuid();
  v_service_number:='SWP-'||lpad(nextval('sw_police.service_number_seq')::text,8,'0');
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,
    appointment_source,appointment_event_id
  ) VALUES (
    v_personnel_id,p_person_id,v_service_number,'recruit','active',
    'sworn_officer',p_supervisor_person_id,v_runtime.world_tick,
    p_authority_ref,v_event_id
  );

  SELECT coalesce(max(episode_no),0)+1 INTO v_episode
  FROM sw_police.career_episode WHERE personnel_id=v_personnel_id;
  v_career_id:=gen_random_uuid();
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',p_person_id,
    p_source_ref||':CAREER',
    jsonb_build_object(
      'operation','npc_recruit_career_opened',
      'personnel_id',v_personnel_id,'career_id',v_career_id,
      'career_stage','recruit','player_controlled',false
    ),
    p_idempotency_key||':CAREER'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,
    started_tick,start_event_id
  ) VALUES (
    v_career_id,NULL,v_personnel_id,v_episode,'recruit','active',
    v_runtime.world_tick,v_event_id
  );

  RETURN QUERY SELECT v_personnel_id,v_career_id,v_service_number;
END
$bp06$;

CREATE FUNCTION sw_police.advance_npc_career_stage(
  p_career_id uuid,
  p_expected_stage text,
  p_resulting_stage text,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp06$
DECLARE
  v_career sw_police.career_episode%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_event%ROWTYPE;
  v_existing_event sw_core.simulation_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_service_state text;
  v_event_kind text;
BEGIN
  IF p_career_id IS NULL
     OR NOT ((p_expected_stage IS NOT DISTINCT FROM 'recruit' AND p_resulting_stage IS NOT DISTINCT FROM 'probationary')
          OR (p_expected_stage IS NOT DISTINCT FROM 'probationary' AND p_resulting_stage IS NOT DISTINCT FROM 'established'))
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 160 THEN
    RAISE EXCEPTION 'NPC career progression requires a supported adjacent stage transition and complete provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp06:npc-career-stage:'||p_idempotency_key,0)
  );

  SELECT * INTO v_existing FROM sw_police.career_event
  WHERE source_ref=p_source_ref;
  IF FOUND THEN
    SELECT * INTO v_existing_event FROM sw_core.simulation_event
    WHERE event_id=v_existing.event_id;
    IF v_existing.career_id<>p_career_id
       OR v_existing.prior_stage<>p_expected_stage
       OR v_existing.resulting_stage<>p_resulting_stage
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR NOT FOUND
       OR v_existing_event.idempotency_key<>p_idempotency_key THEN
      RAISE EXCEPTION 'NPC career-stage idempotency key conflicts with a different transition';
    END IF;
    RETURN v_existing.event_id;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC career progression requires a running, player-present simulation';
  END IF;

  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE career_id=p_career_id AND player_id IS NULL
    AND career_status='active' FOR UPDATE;
  IF NOT FOUND OR v_career.career_stage<>p_expected_stage THEN
    RAISE EXCEPTION 'NPC career stage conflict: expected %, found %',
      p_expected_stage,coalesce(v_career.career_stage,'missing');
  END IF;

  SELECT * INTO v_personnel FROM sw_police.personnel
  WHERE personnel_id=v_career.personnel_id FOR UPDATE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'recruit' THEN
    RAISE EXCEPTION 'NPC probation progression requires active recruit personnel';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_personnel.person_id) THEN
    RAISE EXCEPTION 'player-bound identities cannot use NPC career progression';
  END IF;

  SELECT * INTO v_engagement FROM sw_police.personnel_service_engagement
  WHERE personnel_id=v_personnel.personnel_id AND is_primary FOR UPDATE;
  IF NOT FOUND OR v_engagement.service_state<>(
       CASE WHEN p_expected_stage='recruit' THEN 'active' ELSE 'probationary' END) THEN
    RAISE EXCEPTION 'NPC service engagement does not match the expected career stage';
  END IF;

  v_service_state:=CASE WHEN p_resulting_stage='probationary' THEN 'probationary' ELSE 'active' END;
  PERFORM sw_police.transition_personnel_service_engagement(
    v_engagement.appointment_id,v_service_state,
    p_source_ref||':SERVICE',p_actor_ref,p_reason
  );

  UPDATE sw_police.career_episode
  SET career_stage=p_resulting_stage
  WHERE career_id=p_career_id;

  IF p_resulting_stage='established' THEN
    UPDATE sw_police.personnel
    SET service_standing='established'
    WHERE personnel_id=v_personnel.personnel_id;
  END IF;

  v_event_kind:=CASE WHEN p_resulting_stage='probationary'
    THEN 'probation_reviewed' ELSE 'probation_confirmed' END;
  v_event_type:=CASE WHEN p_resulting_stage='probationary'
    THEN (SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_PROBATION_REVIEWED')
    ELSE (SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_PROBATION_CONFIRMED')
  END;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_career_stage_advanced',
      'career_id',p_career_id,'personnel_id',v_personnel.personnel_id,
      'prior_stage',p_expected_stage,'resulting_stage',p_resulting_stage,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'reason',p_reason,'player_controlled',false
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,prior_stage,resulting_stage,
    prior_status,resulting_status,effective_tick,actor_ref,authority_ref,
    source_ref,reason
  ) VALUES (
    v_event_id,p_career_id,v_personnel.personnel_id,v_event_kind,
    p_expected_stage,p_resulting_stage,'active','active',v_runtime.world_tick,
    p_actor_ref,p_authority_ref,p_source_ref,p_reason
  );

  RETURN v_event_id;
END
$bp06$;

REVOKE ALL ON FUNCTION sw_police.recruit_npc_officer(
  integer,integer,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.recruit_npc_officer(
  integer,integer,text,text,text,text,text
) TO sw_game_command;

REVOKE ALL ON FUNCTION sw_police.advance_npc_career_stage(
  uuid,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.advance_npc_career_stage(
  uuid,text,text,text,text,text,text,text
) TO sw_game_command;

COMMIT;
