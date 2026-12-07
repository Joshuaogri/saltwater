\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
 WHERE singleton=1 AND state IN (0,4,5);
UPDATE sw_runtime.state SET bootstrap_open=false
 WHERE singleton=1 AND bootstrap_open=true;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
DO $bp11_misdirection$
DECLARE
  v_tick bigint;
  v_original uuid;
  v_correction uuid;
  v_bad_correction uuid;
  v_misdirection uuid;
  v_returned uuid;
  v_flagged boolean;
  v_replayed boolean;
  v_blocked boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  SELECT message_id INTO v_original
  FROM sw_comms.send_message(
    'radio:patrol','unit:sender',ARRAY['unit:wrong'],
    'Original operational message',2::smallint,'operational',v_tick,
    'misdirection:original:1','officer-person:42'
  );
  PERFORM * FROM sw_comms.record_message_delivery(
    v_original,'unit:wrong','received',v_tick,
    'radio-gateway:misdirected','misdirection:delivery:1','officer-person:42'
  );

  SELECT misdirection_id,disclosure_flagged,replayed
  INTO v_misdirection,v_flagged,v_replayed
  FROM sw_comms.record_message_misdirection(
    v_original,'unit:wrong','unit:intended','officer-person:42',v_tick,
    'Message was delivered to an unintended recipient',
    'review:misdelivery:1','misdirection:report:1'
  );
  IF v_misdirection IS NULL OR NOT v_flagged OR v_replayed THEN
    RAISE EXCEPTION 'BP11 failed to record and flag wrong-recipient disclosure';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.message_recipient
    WHERE message_id=v_original AND recipient_ref='unit:wrong'
      AND disclosure_flagged=true
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.message_event
    WHERE message_id=v_original AND event_type='MessageMisdeliveryReported'
      AND recipient_ref='unit:wrong'
      AND payload->>'intended_recipient_ref'='unit:intended'
  ) THEN
    RAISE EXCEPTION 'BP11 wrong-recipient disclosure provenance was not retained';
  END IF;

  SELECT misdirection_id,disclosure_flagged,replayed
  INTO v_returned,v_flagged,v_replayed
  FROM sw_comms.record_message_misdirection(
    v_original,'unit:wrong','unit:intended','officer-person:42',v_tick,
    'Message was delivered to an unintended recipient',
    'review:misdelivery:1','misdirection:report:1'
  );
  IF v_returned<>v_misdirection OR NOT v_flagged OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 misdirection exact replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.acknowledge_message(
      v_original,'unit:wrong',v_tick,'Acknowledged',
      'misdirection:wrong-ack:1','officer-person:42'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 misdirected recipient was allowed to acknowledge the message';
  END IF;

  SELECT message_id INTO v_correction
  FROM sw_comms.send_message(
    'radio:patrol','unit:sender',ARRAY['unit:intended'],
    'Corrected operational information with minimum necessary detail',
    2::smallint,'operational',v_tick,'misdirection:correction-message:1',
    'officer-person:42'
  );

  PERFORM * FROM sw_comms.record_message_misdirection_correction(
    v_misdirection,v_correction,'officer-person:42',v_tick,
    'Corrective message sent to the intended recipient only',
    'review:misdelivery:correction:1','misdirection:correction:1'
  );
  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.message_misdirection_correction
    WHERE misdirection_id=v_misdirection
      AND correction_message_id=v_correction
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.message_event
    WHERE message_id=v_original
      AND event_type='MessageMisdeliveryCorrectionSent'
      AND payload->>'correction_message_id'=v_correction::text
  ) THEN
    RAISE EXCEPTION 'BP11 corrective message was not linked to the disclosure incident';
  END IF;

  SELECT replayed INTO v_replayed
  FROM sw_comms.record_message_misdirection_correction(
    v_misdirection,v_correction,'officer-person:42',v_tick,
    'Corrective message sent to the intended recipient only',
    'review:misdelivery:correction:1','misdirection:correction:1'
  );
  IF NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 corrective message exact replay failed';
  END IF;

  SELECT message_id INTO v_bad_correction
  FROM sw_comms.send_message(
    'radio:patrol','unit:sender',ARRAY['unit:intended','unit:wrong'],
    'Incorrect correction includes the misdirected recipient',
    2::smallint,'operational',v_tick,'misdirection:bad-correction-message:1',
    'officer-person:42'
  );
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.record_message_misdirection_correction(
      v_misdirection,v_bad_correction,'officer-person:42',v_tick,
      'Incorrect correction target','review:misdelivery:bad-correction',
      'misdirection:correction:bad'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 accepted a correction sent to the wrong recipient';
  END IF;

  IF (SELECT delivery_state FROM sw_comms.message_recipient
      WHERE message_id=v_original AND recipient_ref='unit:wrong')<>'received'
     OR NOT (SELECT disclosure_flagged FROM sw_comms.message_recipient
      WHERE message_id=v_original AND recipient_ref='unit:wrong') THEN
    RAISE EXCEPTION 'BP11 original misdelivery receipt history was erased or unflagged';
  END IF;
END
$bp11_misdirection$;
SELECT 'BP11 wrong-recipient disclosure and correction acceptance passed' AS result;
ROLLBACK;
