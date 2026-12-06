\set ON_ERROR_STOP on
DO $bp11_console$
DECLARE
  v_tick bigint;
  v_session uuid;
  v_replay uuid;
  v_console_ref text;
  v_role_code text;
  v_state text;
  v_replayed boolean;
  v_blocked boolean;
  v_second uuid;
BEGIN
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present;

  SELECT session_id,state,replayed INTO v_session,v_state,v_replayed
  FROM sw_comms.open_operator_console_session(
    'bp09-console:dispatch-1','officer-person:42','dispatcher',v_tick,
    'Open authorised dispatcher console','console-session:open:1'
  );
  IF v_session IS NULL OR v_state<>'open' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 operator console session did not open';
  END IF;

  SELECT session_id,state,replayed INTO v_replay,v_state,v_replayed
  FROM sw_comms.open_operator_console_session(
    'bp09-console:dispatch-1','officer-person:42','dispatcher',v_tick,
    'Open authorised dispatcher console','console-session:open:1'
  );
  IF v_replay<>v_session OR v_state<>'open' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 operator console open replay failed';
  END IF;

  SELECT session_id,console_ref,role_code,state,replayed
  INTO v_replay,v_console_ref,v_role_code,v_state,v_replayed
  FROM sw_comms.resume_operator_console_session(
    'officer-person:42','bp09-console:dispatch-1','dispatcher',v_tick,
    'Restore active session after host restart','console-session:resume:1'
  );
  IF v_replay<>v_session OR v_console_ref<>'bp09-console:dispatch-1'
    OR v_role_code<>'dispatcher' OR v_state<>'open' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 operator console session did not resume';
  END IF;

  SELECT session_id,console_ref,role_code,state,replayed
  INTO v_replay,v_console_ref,v_role_code,v_state,v_replayed
  FROM sw_comms.resume_operator_console_session(
    'officer-person:42','bp09-console:dispatch-1','dispatcher',v_tick,
    'Restore active session after host restart','console-session:resume:1'
  );
  IF v_replay<>v_session OR NOT v_replayed OR v_state<>'open' THEN
    RAISE EXCEPTION 'BP11 operator console resume replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.open_operator_console_session(
      'bp09-console:dispatch-1','officer-person:43','dispatcher',v_tick,
      'Competing operator on same console','console-session:open:2'
    );
  EXCEPTION WHEN unique_violation THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 concurrent console use was not blocked';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.open_operator_console_session(
      'bp09-console:dispatch-2','officer-person:42','dispatcher',v_tick,
      'Operator attempts second console','console-session:open:3'
    );
  EXCEPTION WHEN unique_violation THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 concurrent operator session was not blocked';
  END IF;

  SELECT session_id,state,replayed INTO v_replay,v_state,v_replayed
  FROM sw_comms.close_operator_console_session(
    v_session,'officer-person:42',v_tick,
    'Dispatcher signs off after handing over','console-session:close:1'
  );
  IF v_replay<>v_session OR v_state<>'closed' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 operator console session did not close';
  END IF;

  SELECT session_id,state,replayed INTO v_second,v_state,v_replayed
  FROM sw_comms.open_operator_console_session(
    'bp09-console:dispatch-2','officer-person:42','dispatcher',v_tick,
    'Open second configured console after sign-off','console-session:open:4'
  );
  IF v_second IS NULL OR v_state<>'open' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 operator could not open a console after closing prior session';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.resume_operator_console_session(
      'officer-person:42','bp09-console:dispatch-1','dispatcher',v_tick,
      'Attempt resume after sign-off','console-session:resume:after-close'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 closed console session was resumed';
  END IF;

  IF (SELECT count(*) FROM sw_comms.operator_console_session_event
      WHERE session_id=v_session)<>3 THEN
    RAISE EXCEPTION 'BP11 operator console session chronology incomplete';
  END IF;
  IF has_table_privilege('sw_game_command','sw_comms.operator_console_session','INSERT')
     OR has_table_privilege('sw_game_command','sw_comms.operator_console_session','UPDATE')
     OR has_table_privilege('sw_game_command','sw_comms.operator_console_session_event','INSERT') THEN
    RAISE EXCEPTION 'BP11 operator console tables expose direct mutation';
  END IF;
END
$bp11_console$;

SELECT 'BP11 operator console session acceptance passed' AS result;
