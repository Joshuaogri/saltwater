BEGIN;
-- Allow the initial NPC Chief term to be recorded in offline tick-zero opening state.

SET LOCAL ROLE sw_police_owner;
CREATE OR REPLACE FUNCTION sw_police.record_initial_chief_term(
  p_personnel_id uuid,p_career_post_appointment_id uuid,p_actor_ref text,
  p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core,sw_auth
AS $bp05_initial_chief$
DECLARE
  v_tick bigint; v_state integer; v_player_present boolean; v_bootstrap boolean;
  v_person_id integer; v_calendar jsonb; v_config_id text; v_config_version integer;
  v_end_tick bigint; v_post_id text; v_event_type smallint; v_event_id bigint;
  v_term_id uuid; v_existing record; v_appointment record;
BEGIN
  IF p_personnel_id IS NULL OR p_career_post_appointment_id IS NULL
     OR p_actor_ref<>'SWPS:BP05:CHIEF-TERM-SYSTEM'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 100 THEN
    RAISE EXCEPTION 'initial Chief term requires a valid NPC, BP07 appointment, authority and provenance';
  END IF;

  SELECT world_tick,state,player_present,bootstrap_open INTO STRICT v_tick,v_state,v_player_present,v_bootstrap
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_tick<>0 OR NOT ((v_state=2 AND v_player_present AND NOT v_bootstrap)
       OR (v_state=0 AND NOT v_player_present AND NOT v_bootstrap)) THEN
    RAISE EXCEPTION 'initial Chief term can only be recorded at tick zero in the running or offline opening world';
  END IF;

  SELECT event_id,attributes,source_ref INTO v_existing
  FROM sw_core.simulation_event
  WHERE idempotency_key='SW-BP05:CHIEF-TERM:INITIAL:'||p_idempotency_key;
  IF FOUND THEN
    IF v_existing.source_ref IS DISTINCT FROM p_source_ref
       OR v_existing.attributes->>'personnel_id' IS DISTINCT FROM p_personnel_id::text
       OR v_existing.attributes->>'career_post_appointment_id' IS DISTINCT FROM p_career_post_appointment_id::text
       OR v_existing.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_existing.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_existing.attributes->>'reason' IS DISTINCT FROM p_reason THEN
      RAISE EXCEPTION 'initial Chief term idempotency key was reused for different input';
    END IF;
    v_term_id:=(v_existing.attributes->>'term_id')::uuid;
    PERFORM 1 FROM sw_police.chief_term WHERE term_id=v_term_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'initial Chief event exists without its authoritative term row'; END IF;
    RETURN v_term_id;
  END IF;
  SELECT term_id INTO v_term_id FROM sw_police.chief_term WHERE source_ref=p_source_ref;
  IF FOUND THEN RAISE EXCEPTION 'initial Chief term source reference already exists without its idempotency event'; END IF;
  IF EXISTS(SELECT 1 FROM sw_police.chief_term) THEN
    RAISE EXCEPTION 'the initial Chief term has already been recorded';
  END IF;

  SELECT person_id INTO STRICT v_person_id
  FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'the initial Chief must be an NPC, not player-bound personnel';
  END IF;

  SELECT a.personnel_id,a.post_id,a.position_id,a.appointment_type,
         a.effective_from_tick,a.effective_to_tick,ce.career_status,ce.player_id,
         ce.effective_from_tick AS career_effective_from_tick,
         ce.effective_to_tick AS career_effective_to_tick
    INTO STRICT v_appointment
  FROM sw_police.career_post_appointment a
  JOIN sw_police.career_episode ce ON ce.career_episode_id=a.career_episode_id
  WHERE a.career_post_appointment_id=p_career_post_appointment_id;
  IF v_appointment.personnel_id<>p_personnel_id
     OR v_appointment.post_id IS NULL
     OR v_appointment.position_id<>'SWPS-POS-CHIEF'
     OR v_appointment.appointment_type<>'substantive'
     OR v_appointment.effective_from_tick<>0
     OR v_appointment.career_status<>'active'
     OR v_appointment.player_id IS NOT NULL THEN
    RAISE EXCEPTION 'BP07 appointment is not the active substantive NPC Chief appointment';
  END IF;

  SELECT ap.post_id INTO STRICT v_post_id
  FROM sw_police.authorised_post ap
  WHERE ap.post_id=v_appointment.post_id
    AND ap.position_id='SWPS-POS-CHIEF'
    AND ap.component_id='SWPS-DIV-EXEC';
  IF NOT EXISTS(SELECT 1 FROM sw_police.position_definition pd
                WHERE pd.position_id='SWPS-POS-CHIEF'
                  AND pd.position_type='sworn'
                  AND pd.position_title='Chief of Police') THEN
    RAISE EXCEPTION 'canonical Chief position must be a sworn Chief of Police position';
  END IF;
  v_calendar:=sw_runtime.world_date_at_tick(0);
  v_config_id:=v_calendar->>'configuration_id';
  v_config_version:=(v_calendar->>'configuration_version')::integer;
  v_end_tick:=sw_runtime.anniversary_tick(0,5);
  IF v_appointment.effective_to_tick IS DISTINCT FROM v_end_tick-1
     OR v_appointment.career_effective_from_tick>0
     OR (v_appointment.career_effective_to_tick IS NOT NULL AND v_appointment.career_effective_to_tick<v_end_tick-1) THEN
    RAISE EXCEPTION 'Chief appointment and career episode must cover the complete five-calendar-year initial term';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CHIEF_TERM_LIFECYCLE_RECORDED';
  v_term_id:=gen_random_uuid();
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'personnel',p_source_ref,
    jsonb_build_object(
      'term_id',v_term_id::text,'event_kind','term_started',
      'personnel_id',p_personnel_id::text,
      'career_post_appointment_id',p_career_post_appointment_id::text,
      'post_id',v_post_id,'starts_at_tick',0,
      'ends_at_tick_exclusive',v_end_tick,
      'temporal_configuration_id',v_config_id,
      'temporal_configuration_version',v_config_version,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),
    'SW-BP05:CHIEF-TERM:INITIAL:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.chief_term(
    term_id,personnel_id,career_post_appointment_id,post_id,term_number,
    renewal_of_term_id,starts_at_tick,ends_at_tick_exclusive,
    temporal_configuration_id,temporal_configuration_version,source_event_id,source_ref
  ) VALUES (
    v_term_id,p_personnel_id,p_career_post_appointment_id,v_post_id,1,
    NULL,0,v_end_tick,v_config_id,v_config_version,v_event_id,p_source_ref
  );
  UPDATE sw_runtime.state SET last_event_id=v_event_id WHERE singleton=1;
  RETURN v_term_id;
END
$bp05_initial_chief$;

REVOKE ALL ON FUNCTION sw_police.record_initial_chief_term(uuid,uuid,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_initial_chief_term(uuid,uuid,text,text,text,text,text)
  TO sw_game_command;
RESET ROLE;
COMMIT;
