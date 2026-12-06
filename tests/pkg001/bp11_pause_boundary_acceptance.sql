\set ON_ERROR_STOP on
DO $bp11_pause_boundary$
DECLARE
  v_tick bigint;
  v_contact uuid;
  v_blocked boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present;

  SELECT contact_id INTO v_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','pause-boundary:source',v_tick,
    'pause-boundary:base','officer-person:42',NULL,
    'Base contact for pause/read acceptance',false,NULL,NULL,
    'unresolved',NULL,'Text-only base contact',NULL,NULL,false,repeat('d',64)
  );

  UPDATE sw_runtime.state SET state=3 WHERE singleton=1;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.create_contact(
      'emergency_telephone','pause-boundary:paused',v_tick,
      'pause-boundary:paused','officer-person:42',NULL,
      'Must not be received while paused',false,NULL,NULL,
      'unresolved',NULL,'Paused contact',NULL,NULL,false,repeat('e',64)
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 accepted a new contact while simulation was paused';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_comms.contact WHERE idempotency_key='pause-boundary:paused') THEN
    RAISE EXCEPTION 'BP11 paused contact partially persisted';
  END IF;

  PERFORM * FROM sw_comms.read_contact(
    v_contact,'officer-person:42','review while paused',v_tick,
    'pause-boundary:read:paused'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_comms.contact_access_event
    WHERE contact_id=v_contact AND idempotency_key='pause-boundary:read:paused'
  ) THEN
    RAISE EXCEPTION 'BP11 authorised read audit was blocked or not recorded while paused';
  END IF;

  UPDATE sw_runtime.state SET state=2 WHERE singleton=1;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.create_contact(
      'emergency_telephone','pause-boundary:future',v_tick+1,
      'pause-boundary:future','officer-person:42',NULL,
      'Must use the current tick',false,NULL,NULL,
      'unresolved',NULL,'Future tick contact',NULL,NULL,false,repeat('f',64)
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 accepted a contact with a future world tick';
  END IF;

  UPDATE sw_runtime.state SET state=0,player_present=false WHERE singleton=1;
  UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.create_contact(
      'emergency_telephone','pause-boundary:absent',v_tick,
      'pause-boundary:absent','officer-person:42',NULL,
      'Must not be received while player absent',false,NULL,NULL,
      'unresolved',NULL,'Absent player contact',NULL,NULL,false,repeat('a',64)
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 accepted a contact while player was absent';
  END IF;

  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)<>2
    OR NOT (SELECT player_present FROM sw_runtime.state WHERE singleton=1) THEN
    RAISE EXCEPTION 'BP11 pause-boundary test did not restore running player-present state';
  END IF;
END
$bp11_pause_boundary$;

SELECT 'BP11 pause, player-presence and authoritative-tick acceptance passed' AS result;
