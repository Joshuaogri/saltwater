\set ON_ERROR_STOP on
DO $bp11_contact$
DECLARE
  v_contact uuid;
  v_replay uuid;
  v_state text;
  v_replayed boolean;
  v_event_id bigint;
  v_count integer;
  v_blocked boolean;
  v_report_contact uuid;
  v_referral_contact uuid;
  v_unavailable_referral_contact uuid;
  v_report_rows integer;
  v_report_total bigint;
  v_loop integer;
  v_actor text:='officer-person:42';
  v_fingerprint text:=repeat('a',64);
  v_tick bigint;
BEGIN
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present;
  SELECT contact_id,current_state,replayed
    INTO v_contact,v_state,v_replayed
  FROM sw_comms.create_contact(
    'emergency_telephone','gateway:call:1' ,v_tick,'contact:test:1',
    'officer-person:42',NULL,'Caller reports shouting',true,
    NULL,'near the east entrance','approximate',NULL,
    'Please send help',NULL,NULL,false,v_fingerprint
  );
  IF v_contact IS NULL OR v_state<>'received' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 contact creation did not create a new received contact';
  END IF;

  SELECT contact_id,current_state,replayed
    INTO v_replay,v_state,v_replayed
  FROM sw_comms.create_contact(
    'emergency_telephone','gateway:call:1' ,v_tick,'contact:test:1',
    'officer-person:42',NULL,'Caller reports shouting',true,
    NULL,'near the east entrance','approximate',NULL,
    'Please send help',NULL,NULL,false,v_fingerprint
  );
  IF v_replay<>v_contact OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 exact contact replay did not return canonical contact';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.create_contact(
      'emergency_telephone','gateway:call:1' ,v_tick,'contact:test:1',
      'officer-person:42',NULL,'different content',true,
      NULL,'near the east entrance','approximate',NULL,
      'Please send help',NULL,NULL,false,repeat('b',64)
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 conflicting contact replay was accepted'; END IF;

  SELECT current_state,event_id,replayed INTO v_state,v_event_id,v_replayed
  FROM sw_comms.transition_contact(
    v_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'waiting for operator','queue:test:1','{}'::jsonb
  );
  IF v_state<>'queued' OR v_replayed THEN
    RAISE EXCEPTION 'BP11 queue transition failed';
  END IF;

  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'operator answered','answer:test:1',
    jsonb_build_object('console_ref','console:test:1')
  );
  IF v_state<>'answered' THEN RAISE EXCEPTION 'BP11 answer transition failed'; END IF;

  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'immediate danger reported','assess:test:1',
    jsonb_build_object('priority',1,'category_code','life_safety',
                       'policy_version','triage-v1')
  );
  IF v_state<>'assessed' THEN RAISE EXCEPTION 'BP11 assessment transition failed'; END IF;

  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_contact,'assessed','ContactTransferRequested','transfer_pending',
    'officer-person:42' ,v_tick,'language support','transfer:test:1',
    jsonb_build_object('recipient_ref','operator:2',
                       'responsibility_retained_until_acknowledged',true)
  );
  IF v_state<>'transfer_pending' THEN RAISE EXCEPTION 'BP11 transfer request failed'; END IF;

  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_contact,'transfer_pending','ContactTransferAcknowledged','transferred',
    'officer-person:42' ,v_tick,'recipient acknowledged','transfer-ack:test:1','{}'::jsonb
  );
  IF v_state<>'transferred' THEN RAISE EXCEPTION 'BP11 transfer acknowledgement failed'; END IF;

  PERFORM * FROM sw_comms.correct_contact_location(
    v_contact,'officer-person:42','caller now says north gate',
    'supported_candidate','bp02:access:4','caller clarified' ,v_tick,
    'location:test:1'
  );

  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_contact,'transferred','ContactTranslationRecorded','transferred',
    'officer-person:42',v_tick,'caller statement translated',
    'translation:test:1',
    jsonb_build_object(
      'source_language_code','fr','target_language_code','en',
      'translated_text','I need help at the north gate',
      'translator_ref','interpreter:verified:1',
      'translation_method','human_interpreter','confidence','verified',
      'source_ref','translation-source:1'
    )
  );
  IF v_state<>'transferred' THEN RAISE EXCEPTION 'BP11 translation provenance changed contact state'; END IF;

  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'transferred','ContactSensitiveSourceMarked','transferred',
    'officer-person:42',v_tick,'caller identified a protected source',
    'sensitivity:test:1',
    jsonb_build_object(
      'sensitivity_code','protected_source',
      'handling_instruction','Do not disclose identity outside authorised review',
      'source_ref','source:protected:1'
    )
  );

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.transition_contact(
      v_contact,'transferred','ContactClosed','closed','officer-person:42',
      v_tick,'contact completed','close:missing-disposition','{}'::jsonb
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 contact closure without a disposition was accepted';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.transition_contact(
      v_contact,'transferred','ContactClosed','closed','officer-person:42',
      v_tick,'refer to receiving agency','close:referral-without-owner',
      jsonb_build_object('disposition_code','referred')
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 referred closure without an accountable owner was accepted';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.transition_contact(
      v_contact,'transferred','ContactClosed','closed','officer-person:42',
      v_tick,'link duplicate incident','close:duplicate-without-link',
      jsonb_build_object('disposition_code','duplicate_linked')
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 duplicate closure without an incident link was accepted';
  END IF;

  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'transferred','OperatorConflictDeclared','transferred',
    'officer-person:42',v_tick,'operator declared prior involvement',
    'conflict:test:1',
    jsonb_build_object(
      'conflict_kind','prior_involvement',
      'conflict_subject_ref','person:subject:7',
      'recusal_required',true
    )
  );

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.transition_contact(
      v_contact,'transferred','ContactClosed','closed','officer-person:42',
      v_tick,'resolved; no further police action required','close:conflicted-operator',
      jsonb_build_object('disposition_code','resolved')
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 conflicted operator continued work without recusal';
  END IF;

  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'transferred','OperatorRecusalAcknowledged','transferred',
    'officer-person:43',v_tick,'replacement operator accepted the contact',
    'recusal:test:1',
    jsonb_build_object(
      'recused_operator_ref','officer-person:42',
      'replacement_operator_ref','officer-person:43',
      'oversight_ref','supervisor-review:1'
    )
  );

  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_contact,'transferred','ContactClosed','closed','officer-person:43',
    v_tick,'resolved; no further police action required','close:test:1',
    jsonb_build_object('disposition_code','resolved')
  );
  IF v_state<>'closed' THEN RAISE EXCEPTION 'BP11 contact closure failed'; END IF;

  SELECT count(*) INTO v_count FROM sw_comms.contact_event
  WHERE contact_id=v_contact;
  IF v_count<>12 THEN
    RAISE EXCEPTION 'BP11 append-only event chronology expected 12 rows, got %',v_count;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.contact
    WHERE contact_id=v_contact AND priority=1 AND category_code='life_safety'
      AND raw_location='caller now says north gate'
      AND canonical_location_ref='bp02:access:4'
      AND content_mode='text_only'
  ) THEN
    RAISE EXCEPTION 'BP11 contact projection did not retain assessment/location/text-only state';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.contact
    WHERE contact_id=v_contact AND body_text='Please send help'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_event
    WHERE contact_id=v_contact AND event_type='ContactTranslationRecorded'
      AND payload->>'translated_text'='I need help at the north gate'
      AND payload->>'translator_ref'='interpreter:verified:1'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_event
    WHERE contact_id=v_contact AND event_type='ContactSensitiveSourceMarked'
      AND payload->>'sensitivity_code'='protected_source'
  ) THEN
    RAISE EXCEPTION 'BP11 translation/source provenance was not retained independently of original contact text';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_event
    WHERE contact_id=v_contact AND event_type='OperatorConflictDeclared'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_event
    WHERE contact_id=v_contact AND event_type='OperatorRecusalAcknowledged'
      AND payload->>'recused_operator_ref'='officer-person:42'
      AND payload->>'replacement_operator_ref'='officer-person:43'
  ) THEN
    RAISE EXCEPTION 'BP11 operator conflict/recusal chronology was not retained';
  END IF;

  -- The player-facing read functions write an append-only access audit.
  SELECT contact_id,current_state INTO v_replay,v_state
  FROM sw_comms.read_contact(
    v_contact,'officer-person:42','police_workflow' ,v_tick,'contact-read:test:1'
  );
  IF v_replay<>v_contact OR v_state<>'closed' THEN
    RAISE EXCEPTION 'BP11 authorised contact read returned the wrong record';
  END IF;

  PERFORM * FROM sw_comms.create_contact(
    'front_desk','front-desk:call:2' ,v_tick,'contact:test:2',
    'officer-person:42',NULL,'Second public contact',false,
    NULL,NULL,'unresolved',NULL,'Need assistance',NULL,NULL,false,repeat('d',64)
  );

  FOR v_loop IN 1..5 LOOP
    SELECT contact_id INTO STRICT v_report_contact
    FROM sw_comms.create_contact(
      'front_desk','report:contact:'||v_loop,v_tick,
      'report-contact:'||v_loop,'officer-person:42',NULL,
      'Aggregate reporting fixture',false,NULL,NULL,'unresolved',NULL,
      'Aggregate reporting fixture',NULL,NULL,false,repeat('e',64)
    );
    PERFORM * FROM sw_comms.transition_contact(
      v_report_contact,'received','ContactQueued','queued',v_actor,v_tick,
      'queue aggregate fixture','report-queue:'||v_loop,'{}'::jsonb
    );
    PERFORM * FROM sw_comms.transition_contact(
      v_report_contact,'queued','ContactAnswered','answered',v_actor,v_tick,
      'answer aggregate fixture','report-answer:'||v_loop,
      jsonb_build_object('console_ref','console:test:1')
    );
    PERFORM * FROM sw_comms.transition_contact(
      v_report_contact,'answered','CallAssessed','assessed',v_actor,v_tick,
      'assess aggregate fixture','report-assess:'||v_loop,
      jsonb_build_object('priority',3,'category_code','test_reporting',
                         'policy_version','triage-v1')
    );
  END LOOP;

  SELECT count(*),max(contact_count)
  INTO v_report_rows,v_report_total
  FROM sw_comms.read_contact_aggregate_report(
    v_actor,'operational_quality_review',v_tick,v_tick,v_tick,
    'contact-aggregate:test:1'
  );
  IF v_report_rows<>1 OR v_report_total<>5 THEN
    RAISE EXCEPTION 'BP11 aggregate report failed minimum-cohort suppression or count reconciliation';
  END IF;

  -- Replaying an aggregate read does not create a second audit entry.
  PERFORM * FROM sw_comms.read_contact_aggregate_report(
    v_actor,'operational_quality_review',v_tick,v_tick,v_tick,
    'contact-aggregate:test:1'
  );
  IF (SELECT count(*) FROM sw_comms.contact_access_event
      WHERE action_code='aggregate_read')<>1 THEN
    RAISE EXCEPTION 'BP11 aggregate report replay duplicated its audit record';
  END IF;

  SELECT count(*) INTO v_count
  FROM sw_comms.read_contact_queue(
    'officer-person:42','police_workflow' ,v_tick,'contact-queue-read:test:1',25
  );
  IF v_count<1 THEN RAISE EXCEPTION 'BP11 contact queue did not return the active contact'; END IF;

  SELECT count(*) INTO v_count FROM sw_comms.contact_access_event
  WHERE actor_ref='officer-person:42';
  IF v_count<>3 THEN
    RAISE EXCEPTION 'BP11 contact access audit expected 3 rows, got %',v_count;
  END IF;

  -- Exact replay of an access request must not duplicate the access ledger.
  PERFORM * FROM sw_comms.read_contact(
    v_contact,'officer-person:42','police_workflow' ,v_tick,'contact-read:test:1'
  );
  SELECT count(*) INTO v_count FROM sw_comms.contact_access_event
  WHERE actor_ref='officer-person:42';
  IF v_count<>3 THEN
    RAISE EXCEPTION 'BP11 access replay duplicated audit rows';
  END IF;

  IF has_table_privilege('sw_game_command','sw_comms.contact','SELECT')
     OR has_table_privilege('sw_game_command','sw_comms.contact_access_event','INSERT')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_comms.read_contact(uuid,text,text,bigint,text)',
       'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP11 contact read access is not restricted to controlled functions';
  END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_comms.contact SET current_state='closed' WHERE contact_id=v_contact;
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 direct contact update bypassed controlled writer'; END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_comms.contact_event SET reason='rewritten'
    WHERE contact_id=v_contact AND event_type='ContactReceived';
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 event history mutation was accepted'; END IF;

  IF has_table_privilege('sw_game_command','sw_comms.contact','INSERT')
     OR has_table_privilege('sw_game_command','sw_comms.contact','UPDATE')
     OR has_table_privilege('sw_game_command','sw_comms.contact_event','INSERT') THEN
    RAISE EXCEPTION 'BP11 game role has direct table mutation privileges';
  END IF;
  INSERT INTO sw_police.bp04_interagency_service_registry(
    service_ref,service_code,organisation_ref,service_name,operational_state,
    valid_from_tick,source_ref
  ) VALUES (
    'BP04-SVC-REFERRAL-TEST','referral_support_test','BP04-ORG-TEST',
    'Referral Support Test','available',0,'BP11-REFERRAL-TEST'
  );

  SELECT contact_id INTO v_referral_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','gateway:referral:1',v_tick,'contact:referral:1',
    'officer-person:42',NULL,'request outside police remit',true,NULL,
    'unknown','unresolved',NULL,'Request for non-police support',NULL,NULL,
    false,repeat('e',64)
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_referral_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'queue referral','referral:queue:1','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_referral_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'operator answered','referral:answer:1',
    jsonb_build_object('console_ref','console:test:1')
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_referral_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'outside police remit','referral:assess:1',
    jsonb_build_object('priority',4,'category_code','non_police_request',
                       'policy_version','triage-v1')
  );
  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_referral_contact,'assessed','ContactClosed','closed','officer-person:42',
    v_tick,'refer to registered receiving service','referral:close:1',
    jsonb_build_object('disposition_code','referred',
                       'referral_owner_ref','BP04-SVC-REFERRAL-TEST')
  );
  IF v_state<>'closed' THEN
    RAISE EXCEPTION 'BP11 referral to available BP04 service did not close';
  END IF;

  UPDATE sw_police.bp04_interagency_service_registry
  SET operational_state='unavailable'
  WHERE service_ref='BP04-SVC-REFERRAL-TEST';
  SELECT contact_id INTO v_unavailable_referral_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','gateway:referral:2',v_tick,'contact:referral:2',
    'officer-person:42',NULL,'second request outside police remit',true,NULL,
    'unknown','unresolved',NULL,'Request for non-police support',NULL,NULL,
    false,repeat('d',64)
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_referral_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'queue referral','referral:queue:2','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_referral_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'operator answered','referral:answer:2',
    jsonb_build_object('console_ref','console:test:1')
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_referral_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'outside police remit','referral:assess:2',
    jsonb_build_object('priority',4,'category_code','non_police_request',
                       'policy_version','triage-v1')
  );
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.transition_contact(
      v_unavailable_referral_contact,'assessed','ContactClosed','closed','officer-person:42',
      v_tick,'refer to unavailable receiving service','referral:close:2',
      jsonb_build_object('disposition_code','referred',
                         'referral_owner_ref','BP04-SVC-REFERRAL-TEST')
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 referral to unavailable BP04 service was accepted';
  END IF;

  IF NOT has_function_privilege(
    'sw_game_command',
    'sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text)',
    'EXECUTE'
  ) THEN RAISE EXCEPTION 'BP11 game role cannot execute controlled contact writer'; END IF;

  IF NOT has_function_privilege(
       'sw_game_command',
       'sw_comms.read_contact_aggregate_report(text,text,bigint,bigint,bigint,text)',
       'EXECUTE'
     )
     OR has_function_privilege(
       'sw_game_readonly',
       'sw_comms.read_contact_aggregate_report(text,text,bigint,bigint,bigint,text)',
       'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP11 aggregate report permissions are not restricted to the controlled command role';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.create_contact(
      'unconfigured_channel','gateway:call:2' ,v_tick,'contact:test:2',
      'officer-person:42',NULL,'invalid channel',true,NULL,NULL,
      'unresolved',NULL,NULL,NULL,NULL,false,repeat('c',64)
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'BP11 unknown channel was accepted'; END IF;
END
$bp11_contact$;

SELECT 'BP11 durable contact intake acceptance passed' AS result;
