\set ON_ERROR_STOP on
DO $bp11_pause_boundary$
DECLARE
  v_tick bigint;
  v_contact uuid;
  v_event_work_id bigint;
  v_blocked boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_comms.message_event'::regclass
      AND tgname='message_event_runtime_tick' AND NOT tgisinternal
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_comms.interagency_request_event'::regclass
      AND tgname='interagency_event_runtime_tick' AND NOT tgisinternal
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_comms.service_outage_event'::regclass
      AND tgname='outage_event_runtime_tick' AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'BP11 message, interagency and outage writers must share the pause boundary';
  END IF;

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

  v_blocked:=false;
  BEGIN
    v_event_work_id:=sw_runtime.submit_event_work(
      'UNIT_STATUS_CHANGED','police','bp08:unit-status:pause-fixture',1,1,
      v_tick,0,'pause-boundary:dispatch-paused','officer-person:42','bp08',
      'pause-boundary:dispatch-source',NULL,NULL,'police_operational',5
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11/BP08 dispatch event work was accepted while simulation was paused';
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_runtime.event_work
    WHERE idempotency_key='pause-boundary:dispatch-paused'
  ) THEN
    RAISE EXCEPTION 'BP11/BP08 paused dispatch work partially persisted';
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

  v_blocked:=false;
  BEGIN
    v_event_work_id:=sw_runtime.submit_event_work(
      'UNIT_STATUS_CHANGED','police','bp08:unit-status:absent-fixture',1,1,
      v_tick,0,'pause-boundary:dispatch-absent','officer-person:42','bp08',
      'pause-boundary:dispatch-absent-source',NULL,NULL,'police_operational',5
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11/BP08 dispatch event work was accepted while player was absent';
  END IF;

  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)<>2
    OR NOT (SELECT player_present FROM sw_runtime.state WHERE singleton=1) THEN
    RAISE EXCEPTION 'BP11 pause-boundary test did not restore running player-present state';
  END IF;
END
$bp11_pause_boundary$;

SELECT 'BP11 pause, player-presence and authoritative-tick acceptance passed' AS result;
