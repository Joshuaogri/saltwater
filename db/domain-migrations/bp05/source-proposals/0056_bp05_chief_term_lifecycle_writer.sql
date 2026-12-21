-- BP05 proposal: authenticated Chief renewal response and trusted lifecycle writer.
-- Player choices are bound to sw_auth.session.active_person_id; no sw_player table
-- or caller-supplied actor identity is trusted.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CHIEF_TERM_LIFECYCLE_RECORDED',
        'A Police Chief term offer, decision or terminal event was recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_chief_term_event(
  p_term_id uuid,p_event_kind text,p_actor_ref text,p_source_ref text,
  p_reason text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $function$
DECLARE
  v_tick bigint;
  v_state integer;
  v_player_present boolean;
  v_term sw_police.chief_term%ROWTYPE;
  v_existing sw_police.chief_term_event%ROWTYPE;
  v_existing_idempotency_key text;
  v_event_type smallint;
  v_event_id bigint;
BEGIN
  IF p_event_kind NOT IN ('renewal_offered','term_ended_retirement','term_ended_terminal')
     OR p_actor_ref NOT IN ('SWPS:BP05:CHIEF-TERM-SCHEDULER',
                            'SWPS:BP05:CHIEF-TERM-SYSTEM')
     OR p_term_id IS NULL
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 240
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 1 AND 180 THEN
    RAISE EXCEPTION 'Invalid trusted Chief term system event';
  END IF;

  SELECT * INTO STRICT v_term FROM sw_police.chief_term
  WHERE term_id=p_term_id FOR UPDATE;

  SELECT * INTO v_existing FROM sw_police.chief_term_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    SELECT idempotency_key INTO v_existing_idempotency_key
    FROM sw_core.simulation_event WHERE event_id=v_existing.source_event_id;
    IF (v_existing.term_id,v_existing.event_kind,v_existing.actor_ref,v_existing.reason,
        v_existing_idempotency_key)
       IS DISTINCT FROM
       (p_term_id,p_event_kind,p_actor_ref,p_reason,'SW-BP05:CHIEF-TERM:'||p_idempotency_key) THEN
      RAISE EXCEPTION 'Chief term source reference is already bound to different content';
    END IF;
    RETURN v_existing.source_event_id;
  END IF;

  SELECT world_tick,state,player_present INTO v_tick,v_state,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'Chief term event requires running player-present runtime';
  END IF;
  IF p_event_kind='renewal_offered' AND v_tick<>v_term.ends_at_tick_exclusive-1 THEN
    RAISE EXCEPTION 'Renewal offer must occur on the final tick of the term';
  ELSIF p_event_kind='term_ended_retirement'
        AND (v_tick<v_term.starts_at_tick OR v_tick>v_term.ends_at_tick_exclusive) THEN
    RAISE EXCEPTION 'Compulsory retirement must fall within the incumbent Chief term';
  ELSIF p_event_kind='term_ended_terminal' AND v_tick>=v_term.ends_at_tick_exclusive THEN
    RAISE EXCEPTION 'Terminal service event must precede the scheduled boundary';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='CHIEF_TERM_LIFECYCLE_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_tick,'personnel',p_source_ref,
    jsonb_build_object('term_id',p_term_id,'event_kind',p_event_kind,
      'actor_ref',p_actor_ref,'reason',p_reason),
    'SW-BP05:CHIEF-TERM:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.chief_term_event(
    term_id,event_kind,effective_tick,actor_ref,source_event_id,source_ref,reason
  ) VALUES (p_term_id,p_event_kind,v_tick,p_actor_ref,v_event_id,p_source_ref,p_reason);
  UPDATE sw_runtime.state SET last_event_id=v_event_id WHERE singleton=1;
  RETURN v_event_id;
END
$function$;

CREATE FUNCTION sw_police.respond_to_player_chief_renewal(
  p_session_id uuid,p_term_id uuid,p_decision text,p_source_ref text,
  p_reason text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core,sw_auth
AS $function$
DECLARE
  v_existing_idempotency_key text;
  v_tick bigint;
  v_state integer;
  v_player_present boolean;
  v_person_id integer;
  v_term sw_police.chief_term%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_kind text;
  v_existing sw_police.chief_term_event%ROWTYPE;
BEGIN
  IF p_session_id IS NULL OR p_term_id IS NULL
     OR p_decision IS NULL OR p_decision NOT IN ('accept','reject')
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 240
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 1 AND 180 THEN
    RAISE EXCEPTION 'Authenticated Chief renewal response requires session, decision and provenance';
  END IF;

  SELECT sw_auth.active_session_person(p_session_id) INTO v_person_id;
  IF v_person_id IS NULL THEN
    RAISE EXCEPTION 'no active authenticated personnel binding';
  END IF;

  SELECT * INTO STRICT v_term FROM sw_police.chief_term
  WHERE term_id=p_term_id FOR UPDATE;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.personnel p
    WHERE p.personnel_id=v_term.personnel_id AND p.person_id=v_person_id
  ) THEN
    RAISE EXCEPTION 'authenticated character is not the incumbent Chief';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.matching_permission_grants(
      p_session_id,'police.chief.renewal.respond',
      'chief-term:'||p_term_id::text,'gameplay',clock_timestamp()
    ) g WHERE g.effect='allow'
  ) THEN
    RAISE EXCEPTION 'Chief renewal permission denied';
  END IF;

  v_kind:=CASE p_decision WHEN 'accept' THEN 'renewal_accepted' ELSE 'renewal_rejected' END;
  SELECT * INTO v_existing FROM sw_police.chief_term_event
  WHERE source_ref=p_source_ref;
  IF FOUND THEN
    SELECT idempotency_key INTO v_existing_idempotency_key
    FROM sw_core.simulation_event WHERE event_id=v_existing.source_event_id;
    IF (v_existing.term_id,v_existing.event_kind,v_existing.actor_ref,v_existing.reason,
        v_existing_idempotency_key)
       IS DISTINCT FROM
       (p_term_id,v_kind,'sw_auth.session:'||p_session_id::text,p_reason,
        'SW-BP05:CHIEF-TERM:'||p_idempotency_key) THEN
      RAISE EXCEPTION 'Chief renewal source reference is already bound to different content';
    END IF;
    RETURN v_existing.source_event_id;
  END IF;

  SELECT world_tick,state,player_present INTO v_tick,v_state,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'Chief renewal response requires running player-present runtime';
  END IF;
  IF v_tick<>v_term.ends_at_tick_exclusive-1 THEN
    RAISE EXCEPTION 'no current Chief renewal offer';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.chief_term_event e
    WHERE e.term_id=p_term_id AND e.event_kind='renewal_offered'
  ) THEN
    RAISE EXCEPTION 'no current Chief renewal offer';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='CHIEF_TERM_LIFECYCLE_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_tick,'personnel',v_person_id::bigint,p_source_ref,
    jsonb_build_object('term_id',p_term_id,'event_kind',v_kind,
      'actor_ref','sw_auth.session:'||p_session_id::text,'reason',p_reason),
    'SW-BP05:CHIEF-TERM:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.chief_term_event(
    term_id,event_kind,effective_tick,actor_ref,source_event_id,source_ref,reason
  ) VALUES (
    p_term_id,v_kind,v_tick,'sw_auth.session:'||p_session_id::text,
    v_event_id,p_source_ref,p_reason
  );
  UPDATE sw_runtime.state SET last_event_id=v_event_id WHERE singleton=1;
  RETURN v_event_id;
END
$function$;

REVOKE ALL ON FUNCTION sw_police.record_chief_term_event(uuid,text,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.respond_to_player_chief_renewal(uuid,uuid,text,text,text,text) FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_police TO sw_runtime_owner;
REVOKE ALL ON FUNCTION sw_police.record_chief_term_event(uuid,text,text,text,text,text) FROM sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_chief_term_event(uuid,text,text,text,text,text) TO sw_runtime_owner;
GRANT EXECUTE ON FUNCTION sw_police.respond_to_player_chief_renewal(uuid,uuid,text,text,text,text) TO sw_game_command;

COMMIT;
