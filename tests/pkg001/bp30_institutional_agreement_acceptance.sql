\set ON_ERROR_STOP on
BEGIN;
DO $bp30$
DECLARE
  v_parties jsonb;
  v_id text;
BEGIN
  INSERT INTO sw_property.organisation(
    organisation_id,display_name,organisation_type,registered_city,status,source_dataset,source_record
  ) VALUES
    ('TEST-BP30-INST-A','Test Public Safety Office A','PUBLIC_AGENCY','Saltwater','ACTIVE','BP30:acceptance','{}'::jsonb),
    ('TEST-BP30-INST-B','Test Public Safety Office B','PUBLIC_AGENCY','Saltwater','ACTIVE','BP30:acceptance','{}'::jsonb),
    ('TEST-BP30-INST-C','Test Public Safety Office C','PUBLIC_AGENCY','Saltwater','ACTIVE','BP30:acceptance','{}'::jsonb);

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,effective_to_tick,source_decision_ref,source_ref
  ) VALUES
    ('TEST-BP30-AG-GRANT-A','TEST-GOVERNOR','TEST-SIGNATORY-A','INSTITUTIONAL_AGREEMENT',
     'interagency_agreement_sign','organisation','TEST-BP30-INST-A',0,NULL,'TEST-ROOT','BP30:acceptance'),
    ('TEST-BP30-AG-GRANT-B','TEST-GOVERNOR','TEST-SIGNATORY-B','INSTITUTIONAL_AGREEMENT',
     'interagency_agreement_sign','organisation','TEST-BP30-INST-B',0,NULL,'TEST-ROOT','BP30:acceptance'),
    ('TEST-BP30-AG-GRANT-EXPIRED','TEST-GOVERNOR','TEST-SIGNATORY-C','INSTITUTIONAL_AGREEMENT',
     'interagency_agreement_sign','organisation','TEST-BP30-INST-C',0,4,'TEST-ROOT','BP30:acceptance'),
    ('TEST-BP30-AG-GRANT-SUSPENDED','TEST-GOVERNOR','TEST-SIGNATORY-C','INSTITUTIONAL_AGREEMENT',
     'interagency_agreement_sign','organisation','TEST-BP30-INST-C',0,NULL,'TEST-ROOT','BP30:acceptance'),
    ('TEST-BP30-AG-GRANT-REVOKED','TEST-GOVERNOR','TEST-SIGNATORY-C','INSTITUTIONAL_AGREEMENT',
     'interagency_agreement_sign','organisation','TEST-BP30-INST-C',0,NULL,'TEST-ROOT','BP30:acceptance'),
    ('TEST-BP30-AG-TERMINATE','TEST-GOVERNOR','TEST-GOVERNOR','INSTITUTIONAL_AGREEMENT',
     'interagency_agreement_terminate','agreement','TEST-BP30-AGREEMENT-001',0,NULL,'TEST-ROOT','BP30:acceptance');

  INSERT INTO sw_governance.authority_grant_event(
    authority_grant_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES
    ('TEST-BP30-AG-GRANT-SUSPENDED','suspended',4,'TEST-GOVERNOR','TEST-ROOT','Test suspension','BP30:acceptance'),
    ('TEST-BP30-AG-GRANT-REVOKED','revoked',4,'TEST-GOVERNOR','TEST-ROOT','Test revocation','BP30:acceptance');

  v_parties := jsonb_build_array(
    jsonb_build_object('organisation_id','TEST-BP30-INST-A','signatory_ref','TEST-SIGNATORY-A',
      'authority_grant_id','TEST-BP30-AG-GRANT-A','responsibility','Coordinate fictional public safety notifications'),
    jsonb_build_object('organisation_id','TEST-BP30-INST-B','signatory_ref','TEST-SIGNATORY-B',
      'authority_grant_id','TEST-BP30-AG-GRANT-B','responsibility','Receive and acknowledge service coordination')
  );

  v_id := sw_governance.record_institutional_agreement(
    'TEST-BP30-AGREEMENT-001','Coordinate limited fictional public-safety service notices',
    ARRAY['service availability notice','incident coordination contact'],
    ARRAY['no unrestricted records access','no transfer of statutory powers'],
    '{"party_a":"send notices","party_b":"acknowledge notices"}'::jsonb,
    'NPC duty liaison mailbox',5,NULL,20,v_parties,'bp30-agreement-test-0001','BP30:acceptance'
  );
  IF v_id<>'TEST-BP30-AGREEMENT-001' THEN RAISE EXCEPTION 'valid agreement was not recorded'; END IF;

  IF (SELECT count(*) FROM sw_governance.institutional_agreement_party
      WHERE agreement_id=v_id)<>2 THEN RAISE EXCEPTION 'agreement did not preserve both canonical parties'; END IF;

  IF sw_governance.record_institutional_agreement(
    'TEST-BP30-AGREEMENT-001','Coordinate limited fictional public-safety service notices',
    ARRAY['service availability notice','incident coordination contact'],
    ARRAY['no unrestricted records access','no transfer of statutory powers'],
    '{"party_a":"send notices","party_b":"acknowledge notices"}'::jsonb,
    'NPC duty liaison mailbox',5,NULL,20,v_parties,'bp30-agreement-test-0001','BP30:acceptance'
  )<>v_id THEN RAISE EXCEPTION 'exact agreement replay was not idempotent'; END IF;

  BEGIN
    PERFORM sw_governance.record_institutional_agreement(
      'TEST-BP30-AGREEMENT-MISSING','Invalid missing authority',
      ARRAY['service notice'],ARRAY['no record access'],'{}'::jsonb,'NPC liaison',5,NULL,NULL,
      jsonb_build_array(
        jsonb_build_object('organisation_id','TEST-BP30-INST-A','signatory_ref','TEST-SIGNATORY-A',
          'authority_grant_id','MISSING-GRANT','responsibility','Send'),
        jsonb_build_object('organisation_id','TEST-BP30-INST-B','signatory_ref','TEST-SIGNATORY-B',
          'authority_grant_id','TEST-BP30-AG-GRANT-B','responsibility','Receive')
      ),'bp30-agreement-test-missing','BP30:acceptance'
    );
    RAISE EXCEPTION 'agreement with missing authority was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='agreement with missing authority was accepted' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_governance.record_institutional_agreement(
      'TEST-BP30-AGREEMENT-EXPIRED','Invalid expired authority',
      ARRAY['service notice'],ARRAY['no record access'],'{}'::jsonb,'NPC liaison',5,NULL,NULL,
      jsonb_build_array(
        jsonb_build_object('organisation_id','TEST-BP30-INST-A','signatory_ref','TEST-SIGNATORY-A',
          'authority_grant_id','TEST-BP30-AG-GRANT-A','responsibility','Send'),
        jsonb_build_object('organisation_id','TEST-BP30-INST-C','signatory_ref','TEST-SIGNATORY-C',
          'authority_grant_id','TEST-BP30-AG-GRANT-EXPIRED','responsibility','Receive')
      ),'bp30-agreement-test-expired','BP30:acceptance'
    );
    RAISE EXCEPTION 'agreement with expired authority was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='agreement with expired authority was accepted' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_governance.record_institutional_agreement(
      'TEST-BP30-AGREEMENT-SUSPENDED','Invalid suspended authority',
      ARRAY['service notice'],ARRAY['no record access'],'{}'::jsonb,'NPC liaison',5,NULL,NULL,
      jsonb_build_array(
        jsonb_build_object('organisation_id','TEST-BP30-INST-A','signatory_ref','TEST-SIGNATORY-A',
          'authority_grant_id','TEST-BP30-AG-GRANT-A','responsibility','Send'),
        jsonb_build_object('organisation_id','TEST-BP30-INST-C','signatory_ref','TEST-SIGNATORY-C',
          'authority_grant_id','TEST-BP30-AG-GRANT-SUSPENDED','responsibility','Receive')
      ),'bp30-agreement-test-suspended','BP30:acceptance'
    );
    RAISE EXCEPTION 'agreement with suspended authority was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='agreement with suspended authority was accepted' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_governance.record_institutional_agreement(
      'TEST-BP30-AGREEMENT-REVOKED','Invalid revoked authority',
      ARRAY['service notice'],ARRAY['no record access'],'{}'::jsonb,'NPC liaison',5,NULL,NULL,
      jsonb_build_array(
        jsonb_build_object('organisation_id','TEST-BP30-INST-A','signatory_ref','TEST-SIGNATORY-A',
          'authority_grant_id','TEST-BP30-AG-GRANT-A','responsibility','Send'),
        jsonb_build_object('organisation_id','TEST-BP30-INST-C','signatory_ref','TEST-SIGNATORY-C',
          'authority_grant_id','TEST-BP30-AG-GRANT-REVOKED','responsibility','Receive')
      ),'bp30-agreement-test-revoked','BP30:acceptance'
    );
    RAISE EXCEPTION 'agreement with revoked authority was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='agreement with revoked authority was accepted' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_governance.terminate_institutional_agreement(
      v_id,21,'TEST-GOVERNOR','MISSING-TERMINATION-GRANT','unauthorised termination','BP30:acceptance'
    );
    RAISE EXCEPTION 'agreement termination without authority was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='agreement termination without authority was accepted' THEN RAISE; END IF;
  END;

  PERFORM sw_governance.terminate_institutional_agreement(
    v_id,21,'TEST-GOVERNOR','TEST-BP30-AG-TERMINATE','NPC service arrangement ended','BP30:acceptance'
  );
  IF NOT EXISTS(SELECT 1 FROM sw_governance.institutional_agreement_event
    WHERE agreement_id=v_id AND event_kind='terminated' AND effective_tick=21) THEN
    RAISE EXCEPTION 'agreement termination event was not preserved';
  END IF;

  BEGIN
    PERFORM sw_governance.terminate_institutional_agreement(
      v_id,22,'TEST-GOVERNOR','TEST-ROOT','duplicate termination','BP30:acceptance'
    );
    RAISE EXCEPTION 'agreement was terminated twice';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='agreement was terminated twice' THEN RAISE; END IF;
  END;

  IF has_table_privilege('sw_game_command','sw_governance.institutional_agreement','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_governance.institutional_agreement','SELECT')
     OR has_table_privilege('sw_game_command','sw_governance.institutional_agreement_party','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_governance.institutional_agreement_party','SELECT') THEN
    RAISE EXCEPTION 'agreement records grant broad direct read access';
  END IF;
  IF has_function_privilege('sw_game_command',
       'sw_governance.record_institutional_agreement(text,text,text[],text[],jsonb,text,bigint,bigint,bigint,jsonb,text,text)','EXECUTE')=false
     OR has_function_privilege('sw_game_command',
       'sw_governance.terminate_institutional_agreement(text,bigint,text,text,text,text)','EXECUTE')=false THEN
    RAISE EXCEPTION 'command role cannot use controlled agreement writers';
  END IF;
END
$bp30$;
ROLLBACK;
