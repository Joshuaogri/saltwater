\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
 WHERE singleton=1 AND state IN (0,4,5);
UPDATE sw_runtime.state SET bootstrap_open=false
 WHERE singleton=1 AND bootstrap_open=true;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
DO $bp11_test_traffic$
DECLARE
  v_tick bigint;
  v_contact uuid;
  v_disposition text;
  v_replayed boolean;
  v_incident integer;
  v_blocked boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT contact_id INTO v_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','test-traffic:source:1',v_tick,'test-traffic:contact:1',
    'officer-person:42',NULL,'Caller reports emergency',false,NULL,NULL,
    'unresolved',NULL,'This appears to be an emergency',NULL,NULL,false,repeat('f',64)
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'queue reported emergency','test-traffic:queue:1','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'answer reported emergency','test-traffic:answer:1','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'assess reported emergency','test-traffic:assess:1',
    '{"priority":3,"category_code":"test_review","policy_version":"BP11-TEST-1"}'::jsonb
  );

  SELECT disposition_code,replayed INTO v_disposition,v_replayed
  FROM sw_comms.record_test_traffic_disposition(
    v_contact,'officer-person:42',v_tick,
    'Supervisor confirmed this was a scheduled test call',
    'review:traffic:1','test-traffic:disposition:1'
  );
  IF v_disposition<>'confirmed_test_traffic' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 failed to record test-traffic correction';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_test_disposition
    WHERE contact_id=v_contact AND disposition_code='confirmed_test_traffic'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_event
    WHERE contact_id=v_contact
      AND event_type='TestTrafficDispositionRecorded'
      AND payload->>'live_incident_creation_blocked'='true'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.contact
    WHERE contact_id=v_contact AND test_contact=false
      AND body_text='This appears to be an emergency'
      AND current_state='assessed'
  ) THEN
    RAISE EXCEPTION 'BP11 test-traffic correction erased or failed to preserve original contact history';
  END IF;

  SELECT disposition_code,replayed INTO v_disposition,v_replayed
  FROM sw_comms.record_test_traffic_disposition(
    v_contact,'officer-person:42',v_tick,
    'Supervisor confirmed this was a scheduled test call',
    'review:traffic:1','test-traffic:disposition:1'
  );
  IF v_disposition<>'confirmed_test_traffic' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 test-traffic correction exact replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    SELECT incident_id INTO v_incident
    FROM sw_comms.create_incident_from_contact(
      v_contact,'officer-person:42','test_review',3::smallint,'moderate',
      NULL,'must not create incident after test correction',v_tick,
      'test-traffic:blocked-incident:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 converted a corrected test contact into a live BP12 incident';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_comms.contact_incident_link
    WHERE contact_id=v_contact AND link_type='origin'
  ) THEN
    RAISE EXCEPTION 'BP11 test-traffic correction left a live origin incident link';
  END IF;
END
$bp11_test_traffic$;
SELECT 'BP11 misclassified test-traffic correction acceptance passed' AS result;
ROLLBACK;
