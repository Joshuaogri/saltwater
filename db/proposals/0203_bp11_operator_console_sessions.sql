-- BP11 operator console session ledger.
-- A configured BP09 console is required; one active operator per console and one
-- active console per operator. This ledger does not invent console inventory.
BEGIN;

CREATE TABLE sw_comms.operator_console_session (
  session_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  console_ref text NOT NULL CHECK(length(btrim(console_ref)) BETWEEN 3 AND 200),
  actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  role_code text NOT NULL CHECK(role_code IN (
    'call_taker','dispatcher','combined_operator','radio_operator','supervisor'
  )),
  state text NOT NULL DEFAULT 'open' CHECK(state IN ('open','closed')),
  opened_tick bigint NOT NULL CHECK(opened_tick>=0),
  closed_tick bigint,
  open_idempotency_key text NOT NULL UNIQUE CHECK(
    open_idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK((state='open' AND closed_tick IS NULL)
     OR (state='closed' AND closed_tick IS NOT NULL AND closed_tick>=opened_tick))
);

CREATE UNIQUE INDEX operator_console_one_active_session
  ON sw_comms.operator_console_session(console_ref) WHERE state='open';
CREATE UNIQUE INDEX operator_one_active_console
  ON sw_comms.operator_console_session(actor_ref) WHERE state='open';

CREATE TABLE sw_comms.operator_console_session_event (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  session_id uuid NOT NULL REFERENCES sw_comms.operator_console_session(session_id),
  event_type text NOT NULL CHECK(event_type IN ('ConsoleSessionOpened','ConsoleSessionClosed')),
  actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.guard_operator_console_session_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 operator console sessions cannot be deleted';
  END IF;
  IF current_setting('sw_comms.console_session_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 operator console session changes require controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER operator_console_session_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.operator_console_session
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_operator_console_session_mutation();

CREATE FUNCTION sw_comms.reject_operator_console_session_event_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP11 operator console session history is append-only'; END
$guard$;

CREATE TRIGGER operator_console_session_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.operator_console_session_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_operator_console_session_event_mutation();

CREATE FUNCTION sw_comms.open_operator_console_session(
  p_console_ref text,p_actor_ref text,p_role_code text,p_effective_tick bigint,
  p_reason text,p_idempotency_key text
) RETURNS TABLE(session_id uuid,state text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_runtime
AS $open$
DECLARE
  v_tick bigint;
  v_session sw_comms.operator_console_session%ROWTYPE;
  v_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 console session role denied';
  END IF;
  IF p_console_ref IS NULL OR length(btrim(p_console_ref)) NOT BETWEEN 3 AND 200
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_role_code IS NULL OR p_role_code NOT IN ('call_taker','dispatcher','combined_operator','radio_operator','supervisor')
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL
      OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 console session open request';
  END IF;

  SELECT runtime.world_tick INTO STRICT v_tick
  FROM sw_runtime.state runtime
  WHERE runtime.singleton=1 AND runtime.state=2 AND runtime.player_present
  FOR UPDATE;
  IF v_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 console session tick does not match active simulation tick';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP11:CONSOLE:REF:'||p_console_ref,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('BP11:CONSOLE:ACTOR:'||p_actor_ref,0));
  SELECT * INTO v_session FROM sw_comms.operator_console_session s
  WHERE s.open_idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_session.console_ref<>p_console_ref OR v_session.actor_ref<>p_actor_ref
      OR v_session.role_code<>p_role_code OR v_session.opened_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 console session idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_session.session_id,v_session.state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.operator_console_session(
    console_ref,actor_ref,role_code,opened_tick,open_idempotency_key
  ) VALUES (
    p_console_ref,p_actor_ref,p_role_code,p_effective_tick,p_idempotency_key
  ) RETURNING sw_comms.operator_console_session.session_id INTO v_id;

  INSERT INTO sw_comms.operator_console_session_event(
    session_id,event_type,actor_ref,effective_tick,reason,idempotency_key
  ) VALUES (
    v_id,'ConsoleSessionOpened',p_actor_ref,p_effective_tick,p_reason,p_idempotency_key
  );
  RETURN QUERY SELECT v_id,'open'::text,false;
END
$open$;

CREATE FUNCTION sw_comms.close_operator_console_session(
  p_session_id uuid,p_actor_ref text,p_effective_tick bigint,
  p_reason text,p_idempotency_key text
) RETURNS TABLE(session_id uuid,state text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_runtime
AS $close$
DECLARE
  v_tick bigint;
  v_session sw_comms.operator_console_session%ROWTYPE;
  v_event sw_comms.operator_console_session_event%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 console session role denied';
  END IF;
  IF p_session_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL
      OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 console session close request';
  END IF;

  SELECT runtime.world_tick INTO STRICT v_tick
  FROM sw_runtime.state runtime
  WHERE runtime.singleton=1 AND runtime.state=2 AND runtime.player_present
  FOR UPDATE;
  IF v_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 console session tick does not match active simulation tick';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP11:CONSOLE:SESSION:'||p_session_id::text,0));
  SELECT * INTO STRICT v_session FROM sw_comms.operator_console_session s
  WHERE s.session_id=p_session_id FOR UPDATE;
  SELECT * INTO v_event FROM sw_comms.operator_console_session_event e
  WHERE e.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.session_id<>p_session_id OR v_event.event_type<>'ConsoleSessionClosed'
      OR v_event.actor_ref<>p_actor_ref OR v_event.effective_tick<>p_effective_tick
      OR v_event.reason<>p_reason THEN
      RAISE EXCEPTION 'BP11 console session close idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_session_id,v_session.state,true;
    RETURN;
  END IF;
  IF v_session.state<>'open' OR v_session.actor_ref<>p_actor_ref
    OR p_effective_tick<v_session.opened_tick THEN
    RAISE EXCEPTION 'BP11 console session is not open for this operator';
  END IF;

  PERFORM set_config('sw_comms.console_session_writer','on',true);
  UPDATE sw_comms.operator_console_session s
  SET state='closed',closed_tick=p_effective_tick
  WHERE s.session_id=p_session_id;
  PERFORM set_config('sw_comms.console_session_writer','off',true);

  INSERT INTO sw_comms.operator_console_session_event(
    session_id,event_type,actor_ref,effective_tick,reason,idempotency_key
  ) VALUES (
    p_session_id,'ConsoleSessionClosed',p_actor_ref,p_effective_tick,p_reason,p_idempotency_key
  );
  RETURN QUERY SELECT p_session_id,'closed'::text,false;
END
$close$;

REVOKE ALL ON TABLE sw_comms.operator_console_session,
  sw_comms.operator_console_session_event FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_comms.open_operator_console_session(text,text,text,bigint,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_comms.close_operator_console_session(uuid,text,bigint,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.open_operator_console_session(text,text,text,bigint,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.close_operator_console_session(uuid,text,bigint,text,text)
  TO sw_game_command;

COMMENT ON TABLE sw_comms.operator_console_session IS
  'Append-only audited operator console sessions. console_ref must resolve to a real BP09 device; unique active session constraints prevent concurrent console over-allocation.';
COMMENT ON TABLE sw_comms.operator_console_session_event IS
  'Immutable chronology for operator console open and close actions.';

COMMIT;
