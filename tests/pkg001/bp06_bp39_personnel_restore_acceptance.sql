-- PERS-025: BP39 checkpoint/recovery preserves BP06 service history without duplication.
-- Disposable PostgreSQL only. All fixtures and recovery effects roll back.
\set ON_ERROR_STOP on
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
DO $pers025$
DECLARE
  v_admin uuid:=gen_random_uuid();
  v_person integer;
  v_personnel uuid:=gen_random_uuid();
  v_appointment uuid;
  v_tick bigint;
  v_event bigint;
  v_claim record;
  v_checkpoint uuid;
  v_result text;
  v_service_events bigint;
  v_recovery_rows bigint;
  v_personnel_rows bigint;
BEGIN
  UPDATE sw_runtime.state SET state=1,player_present=false
    WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false
    WHERE singleton=1 AND bootstrap_open=true;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES(v_admin,'saltwater-test','pers025-recovery-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_admin,'recruitment_approver',v_admin);

  v_person:=sw_people.create_person(
    'NPC','RecoveryContinuity','PERS025:PERSON','simulation:npc-director',
    'Create BP06 personnel restore/recovery fixture',NULL
  );
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_person,
      'PERS025:POPULATION','{"life_status":1,"scope_status":1}'::jsonb,'PERS025:POPULATION'
    FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'
    RETURNING event_id INTO v_event;
  UPDATE sw_people.population_state
     SET life_status=1,scope_status=1,effective_tick=v_tick,last_event_id=v_event,
         usual_resident=true,physically_present=false,active_police_service=false
   WHERE person_id=v_person;
  IF NOT FOUND THEN RAISE EXCEPTION 'NPC canonical population projection was not created'; END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_person,
      'PERS025:APPOINTMENT',
      jsonb_build_object('personnel_category','sworn_officer',
        'service_standing','established','authorised_by_principal_id',v_admin),
      'PERS025:APPOINTMENT'
    FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'
    RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES(v_personnel,v_person,'SWP-PERS025-001','established','active',
    'sworn_officer',NULL,v_tick,'PERS025:FIXTURE',v_event);

  SELECT appointment_id INTO STRICT v_appointment
  FROM sw_police.personnel_service_current WHERE personnel_id=v_personnel;
  PERFORM sw_police.transition_personnel_service_engagement(
    v_appointment,'leave','PERS025:LEAVE','simulation:npc-director',
    'Create historical leave state for BP39 recovery continuity'
  );
  PERFORM sw_police.transition_personnel_service_engagement(
    v_appointment,'active','PERS025:RETURN','simulation:npc-director',
    'Restore active service before BP39 checkpoint'
  );
  SELECT count(*) INTO v_service_events FROM sw_police.personnel_service_event
    WHERE personnel_id=v_personnel;
  IF v_service_events<>2 OR NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel AND appointment_id=v_appointment AND service_state='active'
  ) THEN
    RAISE EXCEPTION 'BP06 fixture did not establish two historical transitions and one current active engagement';
  END IF;

  PERFORM sw_runtime.submit_event_work(
    'GEO_CREATED','geography','geo.create',1,1,v_tick,0,'pers025-recovery-work',
    'test:actor','geography','fixture:pers025',NULL,NULL,'internal',3
  );
  SELECT * INTO v_claim FROM sw_runtime.claim_due_event_work();
  IF v_claim.event_id IS NULL THEN RAISE EXCEPTION 'BP39 recovery fixture was not claimed'; END IF;
  v_checkpoint:=sw_runtime.capture_checkpoint_manifest(
    'disposable-ci','saltwater','main','saltwater_test','test:operator','approval:PERS-025'
  );
  PERFORM sw_runtime.begin_event_claim_recovery('test:operator','approval:PERS-025');
  v_result:=sw_runtime.reconcile_event_claim(
    v_claim.event_id,v_claim.claim_token,'effect_committed','geography',
    'owner:geography:pers025','domain:geography:pers025',
    'test:operator','approval:PERS-025','owner_confirmed_committed',
    'pers025-recovery-decision',v_checkpoint
  );
  IF v_result<>'completed' THEN RAISE EXCEPTION 'BP39 did not reconcile the committed recovery fixture'; END IF;
  IF sw_runtime.reconcile_event_claim(
    v_claim.event_id,v_claim.claim_token,'effect_committed','geography',
    'owner:geography:pers025','domain:geography:pers025',
    'test:operator','approval:PERS-025','owner_confirmed_committed',
    'pers025-recovery-decision',v_checkpoint
  )<>'completed' THEN RAISE EXCEPTION 'BP39 exact recovery replay was not idempotent'; END IF;

  v_checkpoint:=sw_runtime.capture_checkpoint_manifest(
    'disposable-ci','saltwater','main','saltwater_test','test:operator','approval:PERS-025'
  );
  IF NOT sw_runtime.finish_event_claim_recovery(v_checkpoint) THEN
    RAISE EXCEPTION 'BP39 did not finish recovery from the refreshed checkpoint';
  END IF;

  SELECT count(*) INTO v_service_events FROM sw_police.personnel_service_event
    WHERE personnel_id=v_personnel;
  SELECT count(*) INTO v_recovery_rows FROM sw_runtime.event_claim_recovery
    WHERE event_id=v_claim.event_id AND recovery_key='pers025-recovery-decision';
  SELECT count(*) INTO v_personnel_rows FROM sw_police.personnel
    WHERE personnel_id=v_personnel AND person_id=v_person;
  IF v_service_events<>2 OR v_recovery_rows<>1 OR v_personnel_rows<>1
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement
         WHERE personnel_id=v_personnel AND appointment_id=v_appointment)<>1
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.personnel_service_event
       WHERE personnel_id=v_personnel AND source_ref='PERS025:LEAVE'
     )
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.personnel_service_event
       WHERE personnel_id=v_personnel AND source_ref='PERS025:RETURN'
     )
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.personnel_service_current
       WHERE personnel_id=v_personnel AND appointment_id=v_appointment AND service_state='active'
     ) THEN
    RAISE EXCEPTION 'BP39 recovery lost or duplicated BP06 identity, service engagement or personnel history';
  END IF;
END
$pers025$;
ROLLBACK;
SELECT 'PERS-025 BP39 personnel history recovery continuity acceptance passed' AS result;
