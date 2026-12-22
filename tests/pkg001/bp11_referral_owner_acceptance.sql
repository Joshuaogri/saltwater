\set ON_ERROR_STOP on
DO $bp11_referral$
DECLARE
  v_tick bigint;
  v_runtime_state smallint;
  v_bootstrap_open boolean;
  v_contact uuid;
  v_unavailable_contact uuid;
  v_fallback_contact uuid;
  v_state text;
  v_blocked boolean;
  v_recipient_session uuid;
  v_recipient_person_id integer;
  v_recipient_ref text;
  v_signoff_allowed boolean;
  v_definition text;
BEGIN
  SELECT pg_get_functiondef('sw_comms.guard_bp11_referral_owner()'::regprocedure)
  INTO v_definition;
  IF position('bp11_fallback_console_mapping_ready' IN v_definition)=0
     OR position('session.console_ref=v_fallback_console_ref' IN v_definition)=0
     OR position('bp11_console_ready(v_fallback_console_ref' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 fallback transfer must be acknowledged on the exact still-ready BP09 alternate console';
  END IF;

  SELECT state,bootstrap_open,world_tick
  INTO STRICT v_runtime_state,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1;
  -- Establish a valid running/player-present state through BP37's allowed
  -- transitions; this isolated disposable test leaves it running.
  IF v_runtime_state=5 THEN
    UPDATE sw_runtime.state SET state=4 WHERE singleton=1;
    v_runtime_state:=4;
  END IF;
  IF v_runtime_state IN (0,4) THEN
    UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
    v_runtime_state:=1;
  END IF;
  IF v_runtime_state=1 THEN
    IF v_bootstrap_open THEN
      UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
    END IF;
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_runtime_state=3 THEN
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_runtime_state=2 THEN
    UPDATE sw_runtime.state SET player_present=true WHERE singleton=1;
  ELSE
    RAISE EXCEPTION 'BP11 referral acceptance cannot establish a valid BP37 running state';
  END IF;

  INSERT INTO sw_police.bp04_interagency_service_registry(
    service_ref,service_code,organisation_ref,service_name,operational_state,
    valid_from_tick,source_ref
  ) VALUES (
    'BP04-SVC-REFERRAL-TEST','referral_support_test','BP04-ORG-TEST',
    'Referral Support Test','available',0,'BP11-REFERRAL-TEST'
  )
  ON CONFLICT(service_ref) DO UPDATE
    SET operational_state='available',valid_from_tick=0,valid_until_tick=NULL;

  SELECT contact_id INTO v_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','gateway:referral:1',v_tick,'contact:referral:1',
    'officer-person:42',NULL,'request outside police remit',true,NULL,
    'unknown','unresolved',NULL,'Request for non-police support',NULL,NULL,
    false,repeat('e',64)
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'queue referral','referral:queue:1','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'operator answered','referral:answer:1',
    jsonb_build_object('console_ref','console:test:1')
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'outside police remit','referral:assess:1',
    jsonb_build_object('priority',4,'category_code','non_police_request',
                       'policy_version','triage-v1')
  );
  SELECT current_state INTO v_state
  FROM sw_comms.transition_contact(
    v_contact,'assessed','ContactClosed','closed','officer-person:42',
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
  SELECT contact_id INTO v_unavailable_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','gateway:referral:2',v_tick,'contact:referral:2',
    'officer-person:42',NULL,'second request outside police remit',true,NULL,
    'unknown','unresolved',NULL,'Request for non-police support',NULL,NULL,
    false,repeat('d',64)
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'queue referral','referral:queue:2','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'operator answered','referral:answer:2',
    jsonb_build_object('console_ref','console:test:1')
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'outside police remit','referral:assess:2',
    jsonb_build_object('priority',4,'category_code','non_police_request',
                       'policy_version','triage-v1')
  );
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.transition_contact(
      v_unavailable_contact,'assessed','ContactClosed','closed','officer-person:42',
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

  -- Select an existing NPC employee and register that person as an enabled
  -- BP09 communications recipient; never invent personnel for the test.
  SELECT person_id INTO v_recipient_person_id
  FROM sw_police.personnel_service_current
  WHERE service_state IN ('active','probationary') AND person_id<>42
  ORDER BY person_id LIMIT 1;
  IF v_recipient_person_id IS NULL THEN
    RAISE EXCEPTION 'BP11 transfer acceptance requires an existing active NPC recipient';
  END IF;
  v_recipient_ref:='officer-person:'||v_recipient_person_id::text;
  INSERT INTO sw_police.bp09_communications_recipient(
    recipient_ref,recipient_kind,operational_state,valid_from_tick,source_ref
  ) VALUES (
    v_recipient_ref,'person','enabled',0,'BP11-TRANSFER-RECIPIENT-TEST'
  )
  ON CONFLICT(recipient_ref) DO UPDATE
    SET recipient_kind='person',operational_state='enabled',
        valid_from_tick=0,valid_until_tick=NULL;

  -- An unregistered alternate console must not be accepted as a fallback.
  SELECT contact_id INTO v_fallback_contact
  FROM sw_comms.create_contact(
    'emergency_telephone','gateway:referral:fallback',v_tick,'contact:referral:fallback',
    'officer-person:42',NULL,'fallback console transfer test',true,NULL,
    'unknown','unresolved',NULL,'Fallback transfer test',NULL,NULL,
    false,repeat('f',64)
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_fallback_contact,'received','ContactQueued','queued','officer-person:42',
    v_tick,'queue fallback test','fallback:queue','{}'::jsonb
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_fallback_contact,'queued','ContactAnswered','answered','officer-person:42',
    v_tick,'answer fallback test','fallback:answer',
    jsonb_build_object('console_ref','console:test:1')
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_fallback_contact,'answered','CallAssessed','assessed','officer-person:42',
    v_tick,'assess fallback test','fallback:assess',
    jsonb_build_object('priority',3,'category_code','fallback_test','policy_version','triage-v1')
  );
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.transition_contact(
      v_fallback_contact,'assessed','ContactTransferRequested','transfer_pending',
      'officer-person:42',v_tick,'fallback console unavailable','fallback:transfer',
      jsonb_build_object(
        'recipient_ref',v_recipient_ref,
        'responsibility_retained_until_acknowledged',true,
        'primary_console_ref','console:missing-primary',
        'fallback_console_ref','console:missing-alternate'
      )
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked OR (
    SELECT current_state FROM sw_comms.contact WHERE contact_id=v_fallback_contact
  )<>'assessed' THEN
    RAISE EXCEPTION 'BP11 accepted fallback transfer without a ready BP09 alternate console';
  END IF;

  -- A transferred contact belongs to the acknowledged recipient for
  -- sign-off purposes until that recipient closes or hands it over.
  SELECT session_id INTO v_recipient_session
  FROM sw_comms.open_operator_console_session(
    'bp09-console:recipient-test',v_recipient_ref,'call_taker',
    v_tick,'accept transferred contact','referral-recipient-console:1'
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_contact,'assessed','ContactTransferRequested','transfer_pending',
    'officer-person:42',v_tick,'handover to receiving operator','referral-transfer:1',
    jsonb_build_object(
      'recipient_ref',v_recipient_ref,
      'responsibility_retained_until_acknowledged',true
    )
  );
  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_contact,'transfer_pending','ContactTransferAcknowledged','transferred',
    v_recipient_ref,v_tick,'receiving operator accepted','referral-transfer-ack:1',
    '{}'::jsonb
  );
  SELECT sw_police.bp11_operator_can_sign_off(
    v_recipient_person_id,v_recipient_session,v_tick
  ) INTO v_signoff_allowed;
  IF v_signoff_allowed IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'BP11 receiving operator signed off with an active transferred contact';
  END IF;

  PERFORM * FROM sw_comms.transition_contact(
    v_unavailable_contact,'transferred','ContactClosed','closed',
    v_recipient_ref,v_tick,'recipient completed the contact','referral-recipient-close:1',
    jsonb_build_object('disposition_code','resolved')
  );
  SELECT sw_police.bp11_operator_can_sign_off(
    v_recipient_person_id,v_recipient_session,v_tick
  ) INTO v_signoff_allowed;
  IF v_signoff_allowed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'BP11 recipient could not sign off after closing transferred contact';
  END IF;

END
$bp11_referral$;

SELECT 'BP11 BP04 referral owner acceptance passed' AS result;
