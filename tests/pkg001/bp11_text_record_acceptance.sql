\set ON_ERROR_STOP on
DO $bp11_text_records$
DECLARE
  v_record uuid;
  v_replay uuid;
  v_version integer;
  v_content text;
  v_export_id bigint;
  v_owner text;
  v_expiry boolean;
  v_status text;
  v_replayed boolean;
  v_blocked boolean;
  v_tick bigint;
BEGIN
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present;
  SELECT text_record_id,version,replayed INTO v_record,v_version,v_replayed
  FROM sw_comms.create_text_record(
    'contact:source:1','public_contact','caller_supplied_text',
    'Caller states that help is required','officer-person:42',v_tick,
    'text-record:test:1',NULL,'caller says their name is Alex','claimed',
    'en','operational'
  );
  IF v_record IS NULL OR v_version<>1 OR v_replayed THEN
    RAISE EXCEPTION 'BP11 text record initial version failed';
  END IF;

  SELECT text_record_id,version,replayed INTO v_replay,v_version,v_replayed
  FROM sw_comms.create_text_record(
    'contact:source:1','public_contact','caller_supplied_text',
    'Caller states that help is required','officer-person:42',v_tick,
    'text-record:test:1',NULL,'caller says their name is Alex','claimed',
    'en','operational'
  );
  IF v_replay<>v_record OR v_version<>1 OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 text record exact replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.create_text_record(
      'contact:source:1','public_contact','caller_supplied_text',
      'Different text','officer-person:42',v_tick,
      'text-record:test:1',NULL,'caller says their name is Alex','claimed',
      'en','operational'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 conflicting text record replay accepted'; END IF;

  SELECT content_text,current_version INTO v_content,v_version
  FROM sw_comms.read_text_record(
    v_record,'officer-person:42','police_workflow',v_tick,'text-read:test:1'
  );
  IF v_content<>'Caller states that help is required' OR v_version<>1 THEN
    RAISE EXCEPTION 'BP11 initial text read failed';
  END IF;

  SELECT text_record_id,version,replayed INTO v_replay,v_version,v_replayed
  FROM sw_comms.correct_text_record(
    v_record,'Caller states that urgent help is required',
    'officer-person:42','caller clarified urgency',v_tick,'text-correct:test:1'
  );
  IF v_replay<>v_record OR v_version<>2 OR v_replayed THEN
    RAISE EXCEPTION 'BP11 text correction did not create version 2';
  END IF;

  SELECT content_text,current_version INTO v_content,v_version
  FROM sw_comms.read_text_record(
    v_record,'officer-person:42','police_workflow',v_tick,'text-read:test:2'
  );
  IF v_content<>'Caller states that urgent help is required' OR v_version<>2 THEN
    RAISE EXCEPTION 'BP11 corrected text read failed';
  END IF;

  SELECT text_record_id,exported,export_event_id INTO v_replay,v_replayed,v_export_id
  FROM sw_comms.export_text_record(
    v_record,'authorised case referral','case:1','json',
    v_tick,'text-export:test:1','officer-person:42'
  );
  IF v_replay<>v_record OR NOT v_replayed OR v_export_id IS NULL THEN
    RAISE EXCEPTION 'BP11 text export audit failed';
  END IF;

  SELECT policy_owner,automatic_expiry,status INTO v_owner,v_expiry,v_status
  FROM sw_comms.get_text_retention_status(
    v_record,'officer-person:42','police_workflow',v_tick,'text-retention:test:1'
  );
  IF v_owner<>'BP38' OR v_expiry OR v_status<>'preserve_indefinitely' THEN
    RAISE EXCEPTION 'BP11 must follow BP38 indefinite-retention policy with automatic expiry disabled';
  END IF;
  IF to_regclass('sw_core.record_retention_policy') IS NULL
     OR to_regclass('sw_core.current_record_legal_hold') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM sw_core.current_record_retention_policy
       WHERE policy_code='BP11_TEXT_RECORD'
         AND retention_mode='preserve_indefinitely'
         AND automatic_expiry IS FALSE
         AND legal_hold_effect='additive_only'
     ) THEN
    RAISE EXCEPTION 'BP38 text-record retention/legal-hold policy interface is missing';
  END IF;

  INSERT INTO sw_core.record_legal_hold_event(
    record_type,record_ref,event_kind,authority_ref,reason,actor_ref,
    effective_tick,source_ref,idempotency_key,recorded_at
  ) VALUES (
    'bp11_text_record',v_record::text,'placed','court-order:test:1',
    'Disposable acceptance legal-hold placement','npc-director:00000000-0000-0000-0000-000000000001',
    v_tick,'test:bp11:text-record:legal-hold','text-hold:placed',clock_timestamp()
  );
  SELECT policy_owner,automatic_expiry,status INTO v_owner,v_expiry,v_status
  FROM sw_comms.get_text_retention_status(
    v_record,'officer-person:42','police_workflow',v_tick,'text-retention:test:held'
  );
  IF v_owner<>'BP38' OR v_expiry
     OR v_status<>'preserve_indefinitely_legal_hold' THEN
    RAISE EXCEPTION 'BP11 failed to respect an active BP38 legal hold';
  END IF;

  INSERT INTO sw_core.record_legal_hold_event(
    record_type,record_ref,event_kind,authority_ref,reason,actor_ref,
    effective_tick,source_ref,idempotency_key,recorded_at
  ) VALUES (
    'bp11_text_record',v_record::text,'released','court-order:test:1',
    'Disposable acceptance legal-hold release','npc-director:00000000-0000-0000-0000-000000000001',
    v_tick,'test:bp11:text-record:legal-hold-release','text-hold:released',clock_timestamp()
  );
  SELECT policy_owner,automatic_expiry,status INTO v_owner,v_expiry,v_status
  FROM sw_comms.get_text_retention_status(
    v_record,'officer-person:42','police_workflow',v_tick,'text-retention:test:released'
  );
  IF v_owner<>'BP38' OR v_expiry OR v_status<>'preserve_indefinitely' THEN
    RAISE EXCEPTION 'Releasing a BP38 legal hold incorrectly shortened base retention';
  END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_core.record_legal_hold_event
    SET reason='mutated' WHERE idempotency_key='text-hold:placed';
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP38 legal-hold history was mutable';
  END IF;
  IF has_table_privilege('sw_game_command','sw_core.record_legal_hold_event','INSERT') THEN
    RAISE EXCEPTION 'BP11 game command role must not write BP38 legal holds directly';
  END IF;

  IF (SELECT count(*) FROM sw_comms.text_record_version WHERE text_record_id=v_record)<>2
     OR (SELECT current_version FROM sw_comms.text_record WHERE text_record_id=v_record)<>2
     OR (SELECT count(*) FROM sw_comms.text_record_access_event
         WHERE text_record_id=v_record AND action_code='read')<>2
     OR (SELECT count(*) FROM sw_comms.text_record_access_event
         WHERE text_record_id=v_record AND action_code='retention_read')<>3
     OR (SELECT count(*) FROM sw_comms.text_record_export_event WHERE text_record_id=v_record)<>1 THEN
    RAISE EXCEPTION 'BP11 text version/access/export history incomplete';
  END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_comms.text_record SET current_version=1 WHERE text_record_id=v_record;
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 direct text record update bypassed controlled writer'; END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_comms.text_record_version SET content_text='rewritten'
    WHERE text_record_id=v_record AND version_number=1;
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 text version history mutation accepted'; END IF;

  IF has_table_privilege('sw_game_command','sw_comms.text_record','SELECT')
     OR has_table_privilege('sw_game_command','sw_comms.text_record_version','INSERT')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_comms.read_text_record(uuid,text,text,bigint,text)',
       'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP11 text record privileges are not controlled';
  END IF;
END
$bp11_text_records$;

SELECT 'BP11 durable text-record acceptance passed' AS result;
