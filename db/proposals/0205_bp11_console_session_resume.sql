-- BP11 resumes an already-open operator console session after a host restart.
-- It does not create a new session or duplicate the original open event.
BEGIN;

ALTER TABLE sw_comms.operator_console_session_event
  DROP CONSTRAINT operator_console_session_event_event_type_check;
ALTER TABLE sw_comms.operator_console_session_event
  ADD CONSTRAINT operator_console_session_event_event_type_check
  CHECK(event_type IN (
    'ConsoleSessionOpened','ConsoleSessionClosed','ConsoleSessionResumed'
  ));

CREATE FUNCTION sw_comms.resume_operator_console_session(
  p_actor_ref text,p_console_ref text,p_role_code text,
  p_effective_tick bigint,p_reason text,p_idempotency_key text
) RETURNS TABLE(
  session_id uuid,console_ref text,role_code text,state text,replayed boolean
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_runtime
AS $resume$
DECLARE
  v_tick bigint;
  v_session sw_comms.operator_console_session%ROWTYPE;
  v_event sw_comms.operator_console_session_event%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 console session resume role denied';
  END IF;
  IF p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL
      OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 console session resume request';
  END IF;
  SELECT runtime.world_tick INTO STRICT v_tick
  FROM sw_runtime.state runtime
  WHERE runtime.singleton=1 AND runtime.state=2 AND runtime.player_present
  FOR UPDATE;
  IF v_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 console resume tick does not match active simulation tick';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP11:CONSOLE:ACTOR:'||p_actor_ref,0));
  SELECT * INTO v_event FROM sw_comms.operator_console_session_event e
  WHERE e.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'ConsoleSessionResumed'
      OR v_event.actor_ref<>p_actor_ref OR v_event.effective_tick<>p_effective_tick
      OR v_event.reason<>p_reason THEN
      RAISE EXCEPTION 'BP11 console resume idempotency conflict';
    END IF;
    SELECT * INTO STRICT v_session FROM sw_comms.operator_console_session s
    WHERE s.session_id=v_event.session_id;
    IF v_session.console_ref<>p_console_ref OR v_session.role_code<>p_role_code THEN
      RAISE EXCEPTION 'BP11 console resume identity conflict';
    END IF;
    RETURN QUERY SELECT v_session.session_id,v_session.console_ref,
      v_session.role_code,v_session.state,true;
    RETURN;
  END IF;

  SELECT * INTO v_session FROM sw_comms.operator_console_session s
  WHERE s.actor_ref=p_actor_ref AND s.console_ref=p_console_ref
    AND s.role_code=p_role_code AND s.state='open'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP11 no active console session exists to resume';
  END IF;

  INSERT INTO sw_comms.operator_console_session_event(
    session_id,event_type,actor_ref,effective_tick,reason,idempotency_key
  ) VALUES (
    v_session.session_id,'ConsoleSessionResumed',p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key
  );
  RETURN QUERY SELECT v_session.session_id,v_session.console_ref,
    v_session.role_code,v_session.state,false;
END
$resume$;

REVOKE ALL ON FUNCTION sw_comms.resume_operator_console_session(text,text,text,bigint,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.resume_operator_console_session(text,text,text,bigint,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_comms.resume_operator_console_session(text,text,text,bigint,text,text) IS
  'Rebind an authenticated operator to their existing open console session after a host restart; does not create a second active session.';

COMMIT;

    OR p_console_ref IS NULL OR length(btrim(p_console_ref)) NOT BETWEEN 3 AND 200
    OR p_role_code NOT IN ('call_taker','dispatcher','combined_operator','radio_operator','supervisor')
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL
      OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 console session resume request';
  END IF;
  SELECT runtime.world_tick INTO STRICT v_tick
  FROM sw_runtime.state runtime
  WHERE runtime.singleton=1 AND runtime.state=2 AND runtime.player_present
  FOR UPDATE;
  IF v_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 console resume tick does not match active simulation tick';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP11:CONSOLE:ACTOR:'||p_actor_ref,0));
  SELECT * INTO v_event FROM sw_comms.operator_console_session_event e
  WHERE e.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'ConsoleSessionResumed'
      OR v_event.actor_ref<>p_actor_ref OR v_event.effective_tick<>p_effective_tick
      OR v_event.reason<>p_reason THEN
      RAISE EXCEPTION 'BP11 console resume idempotency conflict';
    END IF;
    SELECT * INTO STRICT v_session FROM sw_comms.operator_console_session s
    WHERE s.session_id=v_event.session_id;
    RETURN QUERY SELECT v_session.session_id,v_session.console_ref,
      v_session.role_code,v_session.state,true;
    RETURN;
  END IF;

  SELECT * INTO v_session FROM sw_comms.operator_console_session s
  WHERE s.actor_ref=p_actor_ref AND s.state='open'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP11 no active console session exists to resume';
  END IF;

  INSERT INTO sw_comms.operator_console_session_event(
    session_id,event_type,actor_ref,effective_tick,reason,idempotency_key
  ) VALUES (
    v_session.session_id,'ConsoleSessionResumed',p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key
  );
  RETURN QUERY SELECT v_session.session_id,v_session.console_ref,
    v_session.role_code,v_session.state,false;
END
$resume$;

REVOKE ALL ON FUNCTION sw_comms.resume_operator_console_session(text,bigint,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.resume_operator_console_session(text,bigint,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_comms.resume_operator_console_session(text,bigint,text,text) IS
  'Rebind an authenticated operator to their existing open console session after a host restart; does not create a second active session.';

COMMIT;
