-- BP06 restricted personnel file is exposed only through a BP42 session-scoped reader.
\set ON_ERROR_STOP on
BEGIN;
DO $bp06_restricted$
DECLARE
  v_admin uuid:=gen_random_uuid();
  v_session uuid:=gen_random_uuid();
  v_personnel uuid:=gen_random_uuid();
  v_person integer;
  v_event bigint;
  v_tick bigint;
  v_policy text;
  v_at timestamptz:=clock_timestamp();
  v_count bigint;
BEGIN
  UPDATE sw_runtime.state SET state=1,player_present=false
    WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET state=2,player_present=true
    WHERE singleton=1 AND state=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES(v_admin,'saltwater-test','bp06-restricted-file-reader','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_admin,'recruitment_approver',v_admin);

  SELECT policy_version INTO v_policy FROM sw_auth.policy_version WHERE active=true;
  IF v_policy IS NULL THEN
    v_policy:='BP06-RESTRICTED-ACCEPT-'||gen_random_uuid()::text;
    INSERT INTO sw_auth.policy_version(policy_version,description,active)
    VALUES(v_policy,'Disposable BP06 restricted personnel-file acceptance',true);
  END IF;
  INSERT INTO sw_auth.session(
    session_id,principal_id,credential_digest,issued_at,expires_at,policy_version
  ) VALUES(
    v_session,v_admin,gen_random_bytes(32),v_at-interval '1 minute',
    v_at+interval '1 hour',v_policy
  );

  v_person:=sw_people.create_person(
    'NPC','RestrictedFile','BP06-RESTRICTED:PERSON','simulation:npc-director',
    'Create NPC personnel-file access fixture',NULL
  );
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_person,
      'BP06-RESTRICTED:APPOINTMENT',
      jsonb_build_object('personnel_category','sworn_officer',
        'service_standing','established','authorised_by_principal_id',v_admin),
      'BP06-RESTRICTED:APPOINTMENT'
    FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'
    RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES(
    v_personnel,v_person,'SWP-BP06-RESTRICTED-001','established','active',
    'sworn_officer',NULL,v_tick,'BP06:restricted-file-test',v_event
  );

  SELECT count(*) INTO v_count
  FROM sw_police.restricted_personnel_file_at_tick(gen_random_uuid(),v_personnel,v_tick);
  IF v_count<>0 THEN RAISE EXCEPTION 'unknown session read restricted BP06 personnel data'; END IF;

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES(
    'read_restricted_personnel_file','personnel/'||v_personnel::text||'/restricted',
    'personnel_management','allow',v_admin,v_policy,v_at-interval '1 minute'
  );
  RAISE NOTICE 'BP06_RESTRICTED_DEBUG grant_count=% personnel_count=% player_binding_count=% tick=% runtime_tick=%',
    (SELECT count(*) FROM sw_auth.matching_permission_grants(
      v_session,'read_restricted_personnel_file','personnel/'||v_personnel::text||'/restricted',
      'personnel_management',statement_timestamp())),
    (SELECT count(*) FROM sw_police.personnel WHERE personnel_id=v_personnel),
    (SELECT count(*) FROM sw_player.identity_binding WHERE person_id=v_person),
    v_tick,(SELECT world_tick FROM sw_runtime.state WHERE singleton=1);
  RAISE NOTICE 'BP06_RESTRICTED_RAW count=%',
    (SELECT count(*) FROM sw_police.restricted_personnel_file_at_tick(v_session,v_personnel,v_tick));
  RAISE NOTICE 'BP06_RESTRICTED_EXPECTED service_number=% person_id=% personnel_id=%',
    (SELECT service_number FROM sw_police.personnel WHERE personnel_id=v_personnel),
    v_person,v_personnel;
  RAISE NOTICE 'BP06_RESTRICTED_ENGAGEMENT type=% state=%',
    (SELECT appointment_type FROM sw_police.personnel_service_engagement WHERE personnel_id=v_personnel),
    (SELECT service_state FROM sw_police.personnel_service_engagement WHERE personnel_id=v_personnel);
  SELECT count(*) INTO v_count
  FROM sw_police.restricted_personnel_file_at_tick(v_session,v_personnel,v_tick)
  WHERE personnel_id=v_personnel AND person_id=v_person
    AND service_number='SWP-BP06-RESTRICTED-001'
    AND appointment_type='recruit_entry' AND service_state='active';
  IF v_count<>1 THEN RAISE EXCEPTION 'BP42 authorised restricted personnel reader did not return the NPC dossier'; END IF;

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from
  ) VALUES(
    'read_restricted_personnel_file','personnel/'||v_personnel::text||'/restricted',
    'personnel_management','deny',v_admin,v_policy,v_at-interval '1 minute'
  );
  SELECT count(*) INTO v_count
  FROM sw_police.restricted_personnel_file_at_tick(v_session,v_personnel,v_tick);
  IF v_count<>0 THEN RAISE EXCEPTION 'BP42 explicit deny failed to override restricted personnel allow'; END IF;

  UPDATE sw_auth.permission_grant SET revoked_at=v_at
  WHERE action='read_restricted_personnel_file'
    AND resource_pattern='personnel/'||v_personnel::text||'/restricted'
    AND purpose='personnel_management' AND effect='deny'
    AND principal_id=v_admin AND policy_version=v_policy;
  SELECT count(*) INTO v_count
  FROM sw_police.restricted_personnel_file_at_tick(v_session,v_personnel,v_tick);
  IF v_count<>1 THEN RAISE EXCEPTION 'BP42 revoked deny did not restore the remaining valid allow'; END IF;

  UPDATE sw_auth.session SET status='revoked',revoked_at=v_at
  WHERE session_id=v_session;
  SELECT count(*) INTO v_count
  FROM sw_police.restricted_personnel_file_at_tick(v_session,v_personnel,v_tick);
  IF v_count<>0 THEN RAISE EXCEPTION 'revoked BP42 session retained restricted personnel-file access'; END IF;

  IF NOT has_function_privilege('sw_game_command',
       'sw_police.restricted_personnel_file_at_tick(uuid,uuid,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.restricted_personnel_file_at_tick(uuid,uuid,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP06 restricted personnel reader execution privileges are incorrect';
  END IF;
END
$bp06_restricted$;
ROLLBACK;
SELECT 'BP06 BP42 restricted personnel-file acceptance passed' AS result;
