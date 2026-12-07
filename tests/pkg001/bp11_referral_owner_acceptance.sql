\set ON_ERROR_STOP on
DO $bp11_referral$
DECLARE
  v_tick bigint;
  v_runtime_state smallint;
  v_bootstrap_open boolean;
  v_contact uuid;
  v_unavailable_contact uuid;
  v_state text;
  v_blocked boolean;
BEGIN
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

END
$bp11_referral$;

SELECT 'BP11 BP04 referral owner acceptance passed' AS result;
