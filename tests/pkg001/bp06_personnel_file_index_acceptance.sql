-- BP06 logical personnel file is a metadata-only, BP42-protected index of owner references.
\set ON_ERROR_STOP on
BEGIN;
DO $bp06_file$
DECLARE
  v_admin uuid:=gen_random_uuid();
  v_session uuid:=gen_random_uuid();
  v_personnel uuid:=gen_random_uuid();
  v_person integer;
  v_event bigint;
  v_tick bigint;
  v_policy text;
  v_at timestamptz:=clock_timestamp();
  v_reference uuid;
  v_replay uuid;
  v_count bigint;
  v_rejected boolean:=false;
BEGIN
  UPDATE sw_runtime.state SET state=1,player_present=false
    WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET state=2,player_present=true
    WHERE singleton=1 AND state=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES(v_admin,'saltwater-test','bp06-file-index','administrator','active');
  SELECT policy_version INTO v_policy FROM sw_auth.policy_version WHERE active=true;
  IF v_policy IS NULL THEN
    v_policy:='BP06-FILE-INDEX-'||gen_random_uuid()::text;
    INSERT INTO sw_auth.policy_version(policy_version,description,active)
    VALUES(v_policy,'Disposable BP06 file-index acceptance',true);
  END IF;
  INSERT INTO sw_auth.session(
    session_id,principal_id,credential_digest,issued_at,expires_at,policy_version
  ) VALUES(v_session,v_admin,gen_random_bytes(32),v_at-interval '1 minute',
           v_at+interval '1 hour',v_policy);

  v_person:=sw_people.create_person(
    'NPC','FileIndex','BP06-FILE-INDEX:PERSON','simulation:npc-director',
    'Create NPC personnel file index fixture',NULL
  );
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_person,
      'BP06-FILE-INDEX:APPOINTMENT',
      jsonb_build_object('personnel_category','sworn_officer',
        'service_standing','established','authorised_by_principal_id',v_admin),
      'BP06-FILE-INDEX:APPOINTMENT'
    FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'
    RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES(
    v_personnel,v_person,'SWP-BP06-FILE-001','established','active',
    'sworn_officer',NULL,v_tick,'BP06:file-index-test',v_event
  );

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES
    ('manage_personnel_file_reference','personnel/'||v_personnel::text||'/file',
     'personnel_management','allow',v_admin,v_policy,v_at-interval '1 minute'),
    ('read_restricted_personnel_file','personnel/'||v_personnel::text||'/restricted',
     'personnel_management','allow',v_admin,v_policy,v_at-interval '1 minute');

  v_reference:=sw_police.record_personnel_file_reference(
    v_session,v_personnel,'qualifications_training','qualification_award',
    'bp32','bp32:qualification-award:SWPS-QUAL-INVESTIGATIVE-PRACTICE',
    v_tick,'current',1,'management','BP38:POLICE-PERSONNEL-PRESERVE',
    'sha256:synthetic-fixture-reference',NULL,
    'BP06-FILE-INDEX:REFERENCE-001','simulation:npc-director',
    'simulation:personnel-management-authority',
    'Link BP32 award metadata without copying its record','bp06-file-index:reference-001'
  );
  v_replay:=sw_police.record_personnel_file_reference(
    v_session,v_personnel,'qualifications_training','qualification_award',
    'bp32','bp32:qualification-award:SWPS-QUAL-INVESTIGATIVE-PRACTICE',
    v_tick,'current',1,'management','BP38:POLICE-PERSONNEL-PRESERVE',
    'sha256:synthetic-fixture-reference',NULL,
    'BP06-FILE-INDEX:REFERENCE-001','simulation:npc-director',
    'simulation:personnel-management-authority',
    'Link BP32 award metadata without copying its record','bp06-file-index:reference-001'
  );
  IF v_reference IS NULL OR v_reference<>v_replay THEN
    RAISE EXCEPTION 'BP06 personnel-file reference exact replay was not idempotent';
  END IF;

  SELECT count(*) INTO v_count
  FROM sw_police.personnel_file_index_at_tick(v_session,v_personnel,v_tick)
  WHERE file_reference_id=v_reference
    AND section_code='qualifications_training'
    AND owner_domain='bp32'
    AND owner_record_ref='bp32:qualification-award:SWPS-QUAL-INVESTIGATIVE-PRACTICE'
    AND access_classification='management'
    AND reference_status='current'
    AND retention_policy_ref='BP38:POLICE-PERSONNEL-PRESERVE'
    AND integrity_ref='sha256:synthetic-fixture-reference';
  IF v_count<>1 THEN
    RAISE EXCEPTION 'authorised BP42 personnel-file index did not return the typed owner reference metadata';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_personnel_file_reference(
      v_session,v_personnel,'qualifications_training','qualification_award',
      'bp32','bp32:qualification-award:DIFFERENT',
      v_tick,'current',1,'management','BP38:POLICE-PERSONNEL-PRESERVE',
      'sha256:synthetic-fixture-reference',NULL,
      'BP06-FILE-INDEX:REFERENCE-CONFLICT','simulation:npc-director',
      'simulation:personnel-management-authority',
      'Conflicting idempotency payload must fail','bp06-file-index:reference-001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'BP06 personnel-file index accepted conflicting idempotency reuse';
  END IF;

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES(
    'read_restricted_personnel_file','personnel/'||v_personnel::text||'/restricted',
    'personnel_management','deny',v_admin,v_policy,v_at-interval '1 minute'
  );
  SELECT count(*) INTO v_count
  FROM sw_police.personnel_file_index_at_tick(v_session,v_personnel,v_tick);
  IF v_count<>0 THEN
    RAISE EXCEPTION 'explicit BP42 deny did not override personnel-file index allow';
  END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_police.personnel_file_reference
    SET reason='tampered'
    WHERE file_reference_id=v_reference;
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP06 personnel-file reference history was mutable'; END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_core.simulation_event e
    JOIN sw_core.event_type t USING(event_type_id)
    WHERE e.source_ref='BP06-FILE-INDEX:REFERENCE-001'
      AND t.event_code='PERSONNEL_FILE_REFERENCE_RECORDED'
      AND e.attributes->>'owner_domain'='bp32'
      AND e.attributes->>'owner_record_ref'='bp32:qualification-award:SWPS-QUAL-INVESTIGATIVE-PRACTICE'
  ) THEN
    RAISE EXCEPTION 'BP06 personnel-file reference event provenance was not recorded';
  END IF;

  IF has_table_privilege('sw_game_command','sw_police.personnel_file_reference','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.personnel_file_reference','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.personnel_file_reference','SELECT')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.record_personnel_file_reference(uuid,uuid,text,text,text,text,bigint,text,integer,text,text,text,bigint,text,text,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.record_personnel_file_reference(uuid,uuid,text,text,text,text,bigint,text,integer,text,text,text,bigint,text,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.personnel_file_index_at_tick(uuid,uuid,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.personnel_file_index_at_tick(uuid,uuid,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP06 personnel-file index command/read ACL boundary is incorrect';
  END IF;

  IF EXISTS(
    SELECT 1 FROM pg_attribute
    WHERE attrelid='sw_police.personnel_file_reference'::regclass
      AND attnum>0 AND NOT attisdropped
      AND attname IN ('payload','document_body','document_content','binary_content')
  ) THEN
    RAISE EXCEPTION 'BP06 personnel-file index must never store document payloads';
  END IF;
END
$bp06_file$;
ROLLBACK;
SELECT 'BP06 metadata-only personnel-file index acceptance passed' AS result;
