\set ON_ERROR_STOP on
DO $bp11_transport$
DECLARE
  v_message uuid;
  v_parent uuid;
  v_child uuid;
  v_recovered uuid;
  v_eta text;
  v_state text;
  v_replayed boolean;
  v_event bigint;
  v_request uuid;
  v_outage uuid;
  v_blocked boolean;
  v_tick bigint;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present;
  SELECT message_id,delivery_state,replayed
    INTO v_message,v_state,v_replayed
  FROM sw_comms.send_message(
    'radio:patrol','unit:patrol-1',ARRAY['dispatch:1','supervisor:1'],
    'Arrived at reported location',2::smallint,'operational',v_tick,
    'message:test:1','officer-person:42'
  );
  IF v_message IS NULL OR v_state<>'sent' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 message was not created as sent';
  END IF;

  SELECT message_id,delivery_state,replayed
    INTO v_parent,v_state,v_replayed
  FROM sw_comms.send_message(
    'radio:patrol','unit:patrol-1',ARRAY['dispatch:1','supervisor:1'],
    'Arrived at reported location',2::smallint,'operational',v_tick,
    'message:test:1','officer-person:42'
  );
  IF v_parent<>v_message OR v_state<>'sent' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 exact message replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.send_message(
      'radio:patrol','unit:patrol-1',ARRAY['dispatch:1'],
      'Different content',2::smallint,'operational',v_tick,
      'message:test:1','officer-person:42'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 conflicting message replay accepted'; END IF;

  -- Acknowledgement before confirmed receipt must fail.
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.acknowledge_message(
      v_message,'dispatch:1',v_tick,'Received','message-ack:early','officer-person:42'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 message acknowledged before receipt'; END IF;

  SELECT message_id,delivery_state,event_id,replayed
    INTO v_parent,v_state,v_event,v_replayed
  FROM sw_comms.record_message_delivery(
    v_message,'dispatch:1','received',v_tick,'radio-gateway:dispatch',
    'message-delivery:1','officer-person:42'
  );
  IF v_state<>'received' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 message receipt was not recorded';
  END IF;

  SELECT state INTO v_state
  FROM sw_comms.acknowledge_message(
    v_message,'dispatch:1',v_tick,'Received and understood',
    'message-ack:1','officer-person:42'
  );
  IF v_state<>'acknowledged' THEN RAISE EXCEPTION 'BP11 message acknowledgement failed'; END IF;

  SELECT message_id,parent_message_id,delivery_state,replayed
    INTO v_child,v_parent,v_state,v_replayed
  FROM sw_comms.relay_message(
    v_parent,'unit:patrol-2','radio:backup',ARRAY['dispatch:1'],
    v_tick,'message-relay:1','officer-person:42'
  );
  IF v_parent<>v_message OR v_state<>'sent' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 radio relay did not preserve parent chronology';
  END IF;

  SELECT request_id,state,eta,replayed
    INTO v_request,v_state,v_eta,v_replayed
  FROM sw_comms.create_interagency_request(
    'dispatcher:1','medical:1','Request medical support','bp02:node:8',
    1::smallint,'["hazard:1"]'::jsonb,v_tick,'agency:test:1','officer-person:42'
  );
  IF v_state<>'requested' OR v_eta IS NOT NULL OR v_replayed THEN
    RAISE EXCEPTION 'BP11 interagency request invented acceptance or ETA';
  END IF;

  SELECT state,responsibility_transfers INTO v_state,v_replayed
  FROM sw_comms.transition_interagency_request(
    v_request,'requested','InteragencyRequestAcknowledged','medical:1',
    v_tick,'Request accepted','agency-ack:1','officer-person:42'
  );
  IF v_state<>'accepted' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 interagency acknowledgement did not transfer responsibility';
  END IF;

  SELECT request_id INTO v_request
  FROM sw_comms.create_interagency_request(
    'dispatcher:1','fire:1','Request fire support',NULL,
    2::smallint,'[]'::jsonb,v_tick,'agency:test:2','officer-person:42'
  );
  SELECT state,responsibility_transfers INTO v_state,v_replayed
  FROM sw_comms.transition_interagency_request(
    v_request,'requested','InteragencyRequestRejected','fire:1',
    (v_tick-1),'No capacity','agency-reject:1','officer-person:42'
  );
  IF v_state<>'rejected' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 rejected agency request incorrectly transferred responsibility';
  END IF;

  SELECT outage_id,state,replayed INTO v_outage,v_state,v_replayed
  FROM sw_comms.record_service_outage(
    'radio-network','north-sector','monitor:1','Coverage degraded',
    v_tick,'outage:test:1','officer-person:42'
  );
  IF v_state<>'open' OR v_replayed THEN RAISE EXCEPTION 'BP11 outage not opened'; END IF;

  SELECT outage_id,state,replayed INTO v_recovered,v_state,v_replayed
  FROM sw_comms.record_service_recovery_provisional(
    v_outage,'officer-person:42','monitor:provisional:1',v_tick,
    'initial service probe suggests restoration; independent confirmation pending',
    'outage-provisional:1'
  );
  IF v_recovered<>v_outage OR v_state<>'open' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 provisional recovery incorrectly closed outage';
  END IF;
  SELECT outage_id,state,replayed INTO v_recovered,v_state,v_replayed
  FROM sw_comms.record_service_recovery_provisional(
    v_outage,'officer-person:42','monitor:provisional:1',v_tick,
    'initial service probe suggests restoration; independent confirmation pending',
    'outage-provisional:1'
  );
  IF v_state<>'open' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 provisional recovery replay changed outage state';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.service_outage_event
    WHERE outage_id=v_outage AND event_type='ServiceRecoveryProvisional'
      AND resulting_state='open'
  ) THEN
    RAISE EXCEPTION 'BP11 provisional recovery event missing';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.confirm_service_recovery(
      v_outage,'supervisor:1','radio-check:passed-too-early',(v_tick-1),
      'outage-recovery:early','officer-person:42'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 confirmed recovery predating provisional recovery was accepted';
  END IF;
  IF (SELECT state FROM sw_comms.service_outage WHERE outage_id=v_outage)<>'open' THEN
    RAISE EXCEPTION 'BP11 rejected early recovery changed outage state';
  END IF;

  SELECT outage_id,state,replayed INTO v_recovered,v_state,v_replayed
  FROM sw_comms.confirm_service_recovery(
    v_outage,'supervisor:1','radio-check:passed',v_tick,
    'outage-recovery:1','officer-person:42'
  );
  IF v_state<>'recovered' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 outage recovery not confirmed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.message_recipient
    WHERE message_id=v_message AND recipient_ref='dispatch:1'
      AND delivery_state='received' AND acknowledgement_state='acknowledged'
  ) THEN
    RAISE EXCEPTION 'BP11 message recipient delivery/ack state not preserved';
  END IF;

  IF has_table_privilege('sw_game_command','sw_comms.message','INSERT')
     OR has_table_privilege('sw_game_command','sw_comms.interagency_request','UPDATE')
     OR has_table_privilege('sw_game_command','sw_comms.service_outage','UPDATE')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_comms.send_message(text,text,text[],text,smallint,text,bigint,text,text)',
       'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP11 transport table/function privileges are incorrect';
  END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_comms.message_event SET reason='rewritten'
    WHERE message_id=v_message;
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 message event history mutation accepted'; END IF;
END
$bp11_transport$;

SELECT 'BP11 durable message/interagency/outage acceptance passed' AS result;
