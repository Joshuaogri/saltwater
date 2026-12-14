\set ON_ERROR_STOP on
BEGIN;

DO $bp33_runtime$
DECLARE v_state smallint; v_present boolean; v_bootstrap boolean;
BEGIN
  SELECT state,player_present,bootstrap_open
    INTO v_state,v_present,v_bootstrap
    FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_state=0 THEN
    UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
    v_state:=1;
  END IF;
  IF v_bootstrap THEN
    IF v_state<>1 OR (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>0 THEN
      RAISE EXCEPTION 'BP33 disposable setup cannot close bootstrap outside ready tick zero';
    END IF;
    UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
  END IF;
  IF v_state IN (1,3) THEN
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_state=2 AND v_present THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'BP33 acceptance requires ready, paused or running disposable runtime';
  END IF;
END
$bp33_runtime$;

DO $bp33$
DECLARE
  v_tick bigint;
  v_event_type smallint;
  v_event bigint;
  v_person integer;
  v_org text:='BP33-TEST-EMPLOYER';
  v_employment text:='BP33-TEST-EMPLOYMENT-001';
  v_approved text;
  v_declined text;
  v_attendance text;
  v_status text;
  v_leave_count integer;
  v_before_employment_events bigint;
  v_after_employment_events bigint;
  v_before_bp06 bigint;
  v_after_bp06 bigint;
  v_before_bp08 bigint;
  v_after_bp08 bigint;
  v_before_bp10 bigint:=0;
  v_after_bp10 bigint:=0;
  v_rejected boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;

  INSERT INTO sw_property.organisation(
    organisation_id,display_name,organisation_type,registered_city,status,source_dataset,source_record
  ) VALUES(
    v_org,'BP33 Disposable NPC Employer','public_institution','Saltwater','active',
    'bp33-disposable-acceptance','{"fixture":true}'::jsonb
  );

  SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_tick,'person','BP33:TEST:PERSON:EMPLOYEE',
    '{"fixture":true,"role":"employee"}'::jsonb,'BP33:TEST:PERSON:EMPLOYEE'
  ) RETURNING event_id INTO v_event;

  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES('NPC','BP33 Employee',v_tick,'BP33:TEST:PERSON:EMPLOYEE',v_event)
  RETURNING person_id INTO v_person;

  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person,1,1,v_tick,v_event,true,false,false);

  INSERT INTO sw_hr.employment(
    employment_id,person_id,employer_organisation_id,role_title,employment_status,
    effective_from_tick,effective_to_tick,recorded_tick,source_ref,actor_ref,
    evidence_class,idempotency_key
  ) VALUES(
    v_employment,v_person,v_org,'NPC administrative employee','active',
    v_tick,NULL,v_tick,'BP33:TEST:EMPLOYMENT','npc:person:'||v_person::text,
    'generated_fictional_canon','BP33:TEST:EMPLOYMENT:001'
  );

  SELECT count(*) INTO v_before_employment_events FROM sw_hr.employment_event;
  SELECT count(*) INTO v_before_bp06 FROM sw_police.personnel_service_event;
  SELECT count(*) INTO v_before_bp08 FROM sw_police.unit_membership;
  IF to_regclass('sw_police.field_activity_attendance') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_police.field_activity_attendance' INTO v_before_bp10;
  END IF;

  v_approved:=sw_hr.record_leave_decision(
    'BP33-TEST-LEAVE-APPROVED',v_employment,'annual','approved',
    v_tick+1,v_tick+4,v_person,'BP33:AUTHORITY:HR-LEAVE',
    'BP33:POLICY:TEST-001',
    'Approved NPC leave for a bounded future employment interval.',
    'BP33:TEST:LEAVE:APPROVED','BP33:TEST:LEAVE:IDEMPOTENCY-001'
  );
  IF v_approved<>'BP33-TEST-LEAVE-APPROVED' THEN
    RAISE EXCEPTION 'BP33 approved leave writer returned an unexpected reference';
  END IF;
  IF sw_hr.record_leave_decision(
    'BP33-TEST-LEAVE-APPROVED',v_employment,'annual','approved',
    v_tick+1,v_tick+4,v_person,'BP33:AUTHORITY:HR-LEAVE',
    'BP33:POLICY:TEST-001',
    'Approved NPC leave for a bounded future employment interval.',
    'BP33:TEST:LEAVE:APPROVED','BP33:TEST:LEAVE:IDEMPOTENCY-001'
  )<>'BP33-TEST-LEAVE-APPROVED' THEN
    RAISE EXCEPTION 'BP33 exact leave replay failed';
  END IF;

  v_declined:=sw_hr.record_leave_decision(
    'BP33-TEST-LEAVE-DECLINED',v_employment,'personal','declined',
    v_tick+2,v_tick+3,v_person,'BP33:AUTHORITY:HR-LEAVE',
    'BP33:POLICY:TEST-001',
    'Declined NPC leave request; it must not affect availability.',
    'BP33:TEST:LEAVE:DECLINED','BP33:TEST:LEAVE:IDEMPOTENCY-002'
  );

  SELECT count(*) INTO v_leave_count
  FROM sw_hr.approved_leave_at_tick(v_tick+2)
  WHERE employment_id=v_employment;
  IF v_leave_count<>1 OR NOT EXISTS(
    SELECT 1 FROM sw_hr.approved_leave_at_tick(v_tick+2)
    WHERE employment_id=v_employment AND leave_ref=v_approved
  ) THEN
    RAISE EXCEPTION 'BP33 approved leave did not change availability at its effective tick';
  END IF;

  SELECT availability_status INTO v_status
  FROM sw_hr.employment_availability_at_tick(v_tick+2)
  WHERE employment_id=v_employment;
  IF v_status<>'on_approved_leave' THEN
    RAISE EXCEPTION 'BP33 employment availability did not reflect approved leave';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_hr.approved_leave_at_tick(v_tick+2)
    WHERE leave_ref=v_declined
  ) THEN
    RAISE EXCEPTION 'BP33 declined leave incorrectly changed availability';
  END IF;

  -- Actual attendance is recorded separately against an opaque BP08 shift reference.
  -- It does not amend the BP08 roster or BP10 field-activity roll-call.
  UPDATE sw_runtime.state SET world_tick=v_tick+1 WHERE singleton=1;
  v_attendance:=sw_hr.record_actual_attendance(
    'BP33-TEST-ATTENDANCE-001',v_employment,'BP08:SHIFT:TEST-001',
    'present','verified',v_tick,v_tick+1,v_person,
    'BP33:TEST:ATTENDANCE:SOURCE',
    'NPC actual employment attendance verified against its source record.',
    'BP33:TEST:ATTENDANCE:IDEMPOTENCY-001'
  );
  IF v_attendance<>'BP33-TEST-ATTENDANCE-001' THEN
    RAISE EXCEPTION 'BP33 attendance writer returned an unexpected reference';
  END IF;
  IF sw_hr.record_actual_attendance(
    'BP33-TEST-ATTENDANCE-001',v_employment,'BP08:SHIFT:TEST-001',
    'present','verified',v_tick,v_tick+1,v_person,
    'BP33:TEST:ATTENDANCE:SOURCE',
    'NPC actual employment attendance verified against its source record.',
    'BP33:TEST:ATTENDANCE:IDEMPOTENCY-001'
  )<>'BP33-TEST-ATTENDANCE-001' THEN
    RAISE EXCEPTION 'BP33 exact attendance replay failed';
  END IF;

  IF (SELECT count(*) FROM sw_hr.actual_attendance_reference
      WHERE attendance_ref=v_attendance AND planned_shift_ref='BP08:SHIFT:TEST-001'
        AND attendance_status='present' AND verification_status='verified')<>1 THEN
    RAISE EXCEPTION 'BP33 actual attendance read reference is missing or incorrect';
  END IF;

  PERFORM sw_hr.cancel_approved_leave(
    v_approved,v_tick+3,v_person,'BP33:AUTHORITY:HR-LEAVE',
    'NPC leave cancelled prospectively after a changed work requirement.',
    'BP33:TEST:LEAVE:CANCELLED','BP33:TEST:LEAVE:CANCEL-IDEMPOTENCY-001'
  );
  PERFORM sw_hr.cancel_approved_leave(
    v_approved,v_tick+3,v_person,'BP33:AUTHORITY:HR-LEAVE',
    'NPC leave cancelled prospectively after a changed work requirement.',
    'BP33:TEST:LEAVE:CANCELLED','BP33:TEST:LEAVE:CANCEL-IDEMPOTENCY-001'
  );

  IF (SELECT count(*) FROM sw_hr.approved_leave_at_tick(v_tick+2)
      WHERE employment_id=v_employment AND leave_ref=v_approved)<>1
     OR (SELECT count(*) FROM sw_hr.approved_leave_at_tick(v_tick+3)
      WHERE employment_id=v_employment AND leave_ref=v_approved)<>0 THEN
    RAISE EXCEPTION 'BP33 leave interval/cancellation effective-time boundaries are incorrect';
  END IF;
  SELECT availability_status INTO v_status
  FROM sw_hr.employment_availability_at_tick(v_tick+3)
  WHERE employment_id=v_employment;
  IF v_status<>'not_on_approved_leave' THEN
    RAISE EXCEPTION 'BP33 cancellation did not restore employment availability';
  END IF;

  IF (SELECT employment_status FROM sw_hr.employment WHERE employment_id=v_employment)<>'active'
     OR (SELECT count(*) FROM sw_hr.employment_event WHERE employment_id=v_employment)<>1 THEN
    RAISE EXCEPTION 'BP33 leave/attendance incorrectly changed the employment episode';
  END IF;

  SELECT count(*) INTO v_after_employment_events FROM sw_hr.employment_event;
  SELECT count(*) INTO v_after_bp06 FROM sw_police.personnel_service_event;
  SELECT count(*) INTO v_after_bp08 FROM sw_police.unit_membership;
  IF to_regclass('sw_police.field_activity_attendance') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_police.field_activity_attendance' INTO v_after_bp10;
  END IF;
  IF (v_before_employment_events,v_before_bp06,v_before_bp08,v_before_bp10)
     IS DISTINCT FROM (v_after_employment_events,v_after_bp06,v_after_bp08,v_after_bp10) THEN
    RAISE EXCEPTION 'BP33 leave/attendance changed BP33 employment, BP06 service, BP08 roster or BP10 roll-call source records';
  END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_hr.actual_attendance SET reason='tampered'
    WHERE attendance_ref=v_attendance;
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP33 actual attendance history was mutable'; END IF;

  IF has_table_privilege('sw_game_command','sw_hr.leave_decision','INSERT')
     OR has_table_privilege('sw_game_command','sw_hr.actual_attendance','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_hr.leave_decision','SELECT')
     OR NOT has_table_privilege('sw_game_readonly','sw_hr.actual_attendance_reference','SELECT')
     OR NOT has_function_privilege('sw_game_command',
       'sw_hr.record_leave_decision(text,text,text,text,bigint,bigint,integer,text,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_hr.employment_availability_at_tick(bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP33 HR owner interface privilege boundary is incorrect';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_hr.approved_leave_at_tick(-1);
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP33 leave reader accepted a negative effective tick'; END IF;
END
$bp33$;

ROLLBACK;
SELECT 'BP33 minimum NPC leave availability, actual attendance and owner-boundary acceptance passed' AS result;
