\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
 WHERE singleton=1 AND state IN (0,4,5);
UPDATE sw_runtime.state SET bootstrap_open=false
 WHERE singleton=1 AND bootstrap_open=true;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
DO $bp11_capture_gap$
DECLARE
  v_tick bigint;
  v_gap uuid;
  v_returned uuid;
  v_kind text;
  v_replayed boolean;
  v_blocked boolean;
  v_records_before bigint;
  v_records_after bigint;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT count(*) INTO v_records_before FROM sw_comms.text_record;

  SELECT gap_id,gap_kind,replayed INTO v_gap,v_kind,v_replayed
  FROM sw_comms.record_text_capture_gap(
    'contact:source:77','public_contact','missing_interval',
    v_tick,v_tick,'officer-person:42',v_tick,
    'Text capture unavailable for this interval',
    'text-gap:missing-interval:1'
  );
  IF v_gap IS NULL OR v_kind<>'missing_interval' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 failed to record missing text capture interval';
  END IF;

  SELECT gap_id,gap_kind,replayed INTO v_returned,v_kind,v_replayed
  FROM sw_comms.record_text_capture_gap(
    'contact:source:77','public_contact','missing_interval',
    v_tick,v_tick,'officer-person:42',v_tick,
    'Text capture unavailable for this interval',
    'text-gap:missing-interval:1'
  );
  IF v_returned<>v_gap OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 text capture gap exact replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.record_text_capture_gap(
      'contact:source:78','public_contact','missing_interval',
      v_tick,NULL,'officer-person:42',v_tick,
      'Missing interval must include an end tick','text-gap:missing-end:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 accepted a missing interval without an end tick';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.record_text_capture_gap(
      'contact:source:79','public_contact','capture_failed',
      v_tick+1,NULL,'officer-person:42',v_tick,
      'Future capture gap must be rejected','text-gap:future:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 accepted a text capture gap extending into the future';
  END IF;

  SELECT count(*) INTO v_records_after FROM sw_comms.text_record;
  IF v_records_after<>v_records_before THEN
    RAISE EXCEPTION 'BP11 capture-gap recording invented or created missing text content';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.bp11_recovery_work_item_extended
    WHERE work_item_kind='text_capture_gap' AND work_item_ref=v_gap::text
      AND recovery_action='review_gap_and_link_recovered_text_record'
  ) THEN
    RAISE EXCEPTION 'BP11 unresolved text capture gap is missing from NPC Director restart queue';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.current_record_retention_policy
    WHERE policy_code='BP11_TEXT_CAPTURE_GAP'
      AND retention_mode='preserve_indefinitely'
      AND automatic_expiry IS FALSE
      AND legal_hold_effect='additive_only'
  ) THEN
    RAISE EXCEPTION 'BP38 capture-gap retention policy missing or permits automatic expiry';
  END IF;
END
$bp11_capture_gap$;
SELECT 'BP11 text capture gap and restart queue acceptance passed' AS result;
ROLLBACK;
