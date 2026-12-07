\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
  WHERE singleton=1 AND state IN (0,4,5);
UPDATE sw_runtime.state SET bootstrap_open=false
  WHERE singleton=1 AND bootstrap_open=true;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
DO $bp11_incident_bridge$
DECLARE
  v_tick bigint;
  v_contact uuid;
  v_second_contact uuid;
  v_test_contact uuid;
  v_state text;
  v_incident integer;
  v_replay_incident integer;
  v_replayed boolean;
  v_status text;
  v_blocked boolean;
BEGIN
  SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'BP11 incident bridge requires temporal runtime fixture'; END IF;

  SELECT contact_id,current_state INTO v_contact,v_state
  FROM sw_comms.create_contact(
    'emergency_telephone','bridge:contact:1',v_tick,'bridge-contact:1',
    'officer-person:42',NULL,'Caller says they need help',false,NULL,
    NULL,'unresolved',NULL,'Caller requests urgent assistance',NULL,NULL,
    false,repeat('f',64)
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'queued for operator','bridge-queue:1','{"queue_ref":"dispatch:1"}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'operator answered','bridge-answer:1','{"operator_ref":"operator:1"}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'medical triage completed','bridge-assess:1',
    '{"priority":2,"category_code":"medical","policy_version":"BP11-TEST-1"}'::jsonb
  );

  SELECT incident_id,replayed INTO v_incident,v_replayed
  FROM sw_comms.create_incident_from_contact(
    v_contact,'officer-person:42','medical',2::smallint,'moderate',
    NULL,'player authorised incident creation',v_tick,'bridge-create-incident:1'
  );
  IF v_incident IS NULL OR v_replayed THEN
    RAISE EXCEPTION 'BP11 did not create canonical BP12 incident from assessed contact';
  END IF;

  SELECT incident_id,replayed INTO v_replay_incident,v_replayed
  FROM sw_comms.create_incident_from_contact(
    v_contact,'officer-person:42','medical',2::smallint,'moderate',
    NULL,'player authorised incident creation',v_tick,'bridge-create-incident:1'
  );
  IF v_replay_incident<>v_incident OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 contact-to-incident exact replay failed';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_incident.incident i
    WHERE i.incident_id=v_incident
      AND i.source_type='communications_contact'
      AND i.source_record_id=v_contact::text
      AND i.original_report_text='Caller requests urgent assistance'
      AND i.status='RECEIVED'
  ) THEN
    RAISE EXCEPTION 'BP11 contact conversion did not create canonical BP12 incident';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_comms.contact_incident_link l
    WHERE l.contact_id=v_contact AND l.incident_id=v_incident AND l.link_type='origin'
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_incident.incident_source_link l
    WHERE l.incident_id=v_incident AND l.source_type='communications_contact'
      AND l.source_record_id=v_contact::text AND l.link_type='origin'
  ) THEN
    RAISE EXCEPTION 'BP11/BP12 origin source links were not reconciled';
  END IF;

  SELECT contact_id,current_state INTO v_second_contact,v_state
  FROM sw_comms.create_contact(
    'emergency_telephone','bridge:contact:2',v_tick,'bridge-contact:2',
    'officer-person:42',NULL,'Second caller reports same event',false,NULL,
    NULL,'unresolved',NULL,'Second caller report',NULL,NULL,
    false,repeat('a',64)
  );
  SELECT link_type,replayed INTO v_state,v_replayed
  FROM sw_comms.link_contact_to_incident(
    v_second_contact,v_incident,'duplicate','officer-person:42',
    'player reviewed duplicate candidate; link only, do not merge',
    v_tick,'bridge-duplicate-link:1'
  );
  IF v_state<>'duplicate' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 duplicate candidate was not linked explicitly';
  END IF;

  SELECT status INTO v_status FROM sw_incident.incident WHERE incident_id=v_incident;
  IF v_status<>'RECEIVED' THEN
    RAISE EXCEPTION 'BP11 duplicate source link changed or closed canonical incident';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_incident.incident_source_link
    WHERE incident_id=v_incident AND source_type='communications_contact'
      AND source_record_id=v_second_contact::text AND link_type='duplicate'
  ) THEN
    RAISE EXCEPTION 'BP11 duplicate source link missing from BP12';
  END IF;

  SELECT link_type,replayed INTO v_state,v_replayed
  FROM sw_comms.link_contact_to_incident(
    v_second_contact,v_incident,'duplicate','officer-person:42',
    'player reviewed duplicate candidate; link only, do not merge',
    v_tick,'bridge-duplicate-link:1'
  );
  IF v_state<>'duplicate' OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 duplicate source link exact replay failed';
  END IF;

  -- A duplicate disposition is permitted only after the exact canonical
  -- incident has been durably linked as a duplicate to this contact.
  PERFORM * FROM sw_comms.transition_contact(
    v_second_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'queue duplicate candidate','bridge-duplicate-queue:1','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_second_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'answer duplicate candidate','bridge-duplicate-answer:1','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_second_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'assess duplicate candidate','bridge-duplicate-assess:1',
    '{"priority":2,"category_code":"medical","policy_version":"BP11-TEST-1"}'::jsonb
  );

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.transition_contact(
      v_second_contact,'assessed','ContactClosed','closed','officer-person:42',
      v_tick,'close against fabricated incident','bridge-duplicate-close-fake:1',
      jsonb_build_object(
        'disposition_code','duplicate_linked',
        'linked_incident_ref','SWI-9999999'
      )
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 duplicate closure accepted a fabricated/unlinked incident reference';
  END IF;
  IF (SELECT current_state FROM sw_comms.contact
      WHERE contact_id=v_second_contact)<>'assessed'
     OR EXISTS (
       SELECT 1 FROM sw_comms.contact_incident_link
       WHERE contact_id=v_second_contact AND link_type='duplicate'
         AND incident_id<>v_incident
     ) THEN
    RAISE EXCEPTION 'BP11 unresolved duplicate uncertainty was not preserved after rejected closure';
  END IF;

  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_second_contact,'assessed','ContactClosed','closed','officer-person:42',
    v_tick,'duplicate confirmed against canonical incident','bridge-duplicate-close-valid:1',
    jsonb_build_object(
      'disposition_code','duplicate_linked',
      'linked_incident_ref','SWI-'||lpad(v_incident::text,7,'0')
    )
  );
  IF v_state<>'closed' OR NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_event
    WHERE contact_id=v_second_contact
      AND event_type='ContactClosed'
      AND payload->>'disposition_code'='duplicate_linked'
      AND payload->>'linked_incident_ref'='SWI-'||lpad(v_incident::text,7,'0')
  ) THEN
    RAISE EXCEPTION 'BP11 duplicate contact did not close with the exact canonical linked incident';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.create_incident_from_contact(
      v_second_contact,'officer-person:42','medical',2::smallint,'moderate',
      'not triaged','invalid premature creation',v_tick,'bridge-invalid-create:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 incident creation from unassessed contact was accepted'; END IF;

  SELECT contact_id INTO v_test_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','bridge:test-contact:1',v_tick,'bridge-test-contact:1',
    'officer-person:42',NULL,'test traffic',true,NULL,
    NULL,'unresolved',NULL,'This is a test call; do not dispatch',NULL,NULL,
    true,repeat('b',64)
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_test_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'identified test traffic','bridge-test-queue:1','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_test_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'operator answered test call','bridge-test-answer:1','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_test_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'test call confirmed','bridge-test-assess:1',
    '{"priority":5,"category_code":"test_call","policy_version":"BP11-TEST-1"}'::jsonb
  );
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.create_incident_from_contact(
      v_test_contact,'officer-person:42','test_call',5::smallint,'unassessed',
      NULL,'test call must not become a live incident',v_tick,'bridge-test-create:1'
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 test contact was converted into a live BP12 incident';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_comms.contact_incident_link
    WHERE contact_id=v_test_contact AND link_type='origin'
  ) THEN
    RAISE EXCEPTION 'BP11 test contact created a live origin incident link';
  END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_comms.contact_incident_link SET reason='rewritten'
    WHERE contact_id=v_contact;
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 contact/incident link history mutation accepted'; END IF;

  IF has_table_privilege('sw_game_command','sw_comms.contact_incident_link','INSERT')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_comms.create_incident_from_contact(uuid,text,text,smallint,text,text,text,bigint,text)',
       'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP11/BP12 bridge privileges are not restricted to controlled functions';
  END IF;
END
$bp11_incident_bridge$;

SELECT 'BP11/BP12 contact-to-incident bridge acceptance passed' AS result;
ROLLBACK;
