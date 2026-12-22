\set ON_ERROR_STOP on
DO $bp11_callback$
DECLARE
  v_tick bigint;
  v_contact uuid;
  v_attempt bigint;
  v_replay bigint;
  v_outcome text;
  v_replayed boolean;
  v_blocked boolean;
BEGIN
  SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT contact_id INTO v_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','callback:source:1',v_tick,'callback-contact:1',
    'officer-person:42',NULL,'Caller requests a return call',false,
    'callback:1',NULL,'unresolved',NULL,'Please call me back',NULL,NULL,
    false,repeat('b',64)
  );

  SELECT callback_attempt_id,outcome,replayed INTO v_attempt,v_outcome,v_replayed
  FROM sw_comms.record_callback_attempt(
    v_contact,'callback:1','officer-person:42','no_answer',
    'telephone-gateway:1',v_tick,'first callback attempt; no answer',
    'callback-attempt:test:1'
  );
  IF v_attempt IS NULL OR v_outcome<>'no_answer' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 callback attempt was not recorded';
  END IF;

  SELECT callback_attempt_id,outcome,replayed INTO v_replay,v_outcome,v_replayed
  FROM sw_comms.record_callback_attempt(
    v_contact,'callback:1','officer-person:42','no_answer',
    'telephone-gateway:1',v_tick,'first callback attempt; no answer',
    'callback-attempt:test:1'
  );
  IF v_replay<>v_attempt OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 callback attempt exact replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.record_callback_attempt(
      v_contact,'callback:1','officer-person:42','connected',
      'telephone-gateway:1',v_tick,'conflicting replay',
      'callback-attempt:test:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 callback idempotency conflict was accepted'; END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.record_callback_attempt(
      v_contact,'callback:wrong','officer-person:42','connected',
      'telephone-gateway:1',v_tick,'wrong callback reference',
      'callback-attempt:test:2'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 callback reference mismatch was accepted'; END IF;

  IF (SELECT count(*) FROM sw_comms.contact_callback_attempt WHERE contact_id=v_contact)<>1
    OR NOT EXISTS(
      SELECT 1 FROM sw_comms.contact_event
      WHERE contact_id=v_contact AND event_type='CallbackAttemptRecorded'
    ) THEN
    RAISE EXCEPTION 'BP11 callback chronology missing';
  END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_comms.contact_callback_attempt SET outcome='connected'
    WHERE callback_attempt_id=v_attempt;
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 callback attempt history mutation accepted'; END IF;

  IF has_table_privilege('sw_game_command','sw_comms.contact_callback_attempt','INSERT')
    OR NOT has_function_privilege(
      'sw_game_command',
      'sw_comms.record_callback_attempt(uuid,text,text,text,text,bigint,text,text)',
      'EXECUTE'
    ) THEN
    RAISE EXCEPTION 'BP11 callback ledger privileges are not controlled';
  END IF;
END
$bp11_callback$;

SELECT 'BP11 callback attempt acceptance passed' AS result;
