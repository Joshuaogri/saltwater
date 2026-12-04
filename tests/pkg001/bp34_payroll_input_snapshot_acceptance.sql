\set ON_ERROR_STOP on
BEGIN;

DO $bp34_runtime$
DECLARE v_state smallint; v_present boolean; v_bootstrap boolean;
BEGIN
  SELECT state,player_present,bootstrap_open INTO v_state,v_present,v_bootstrap
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_state=0 THEN
    UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
    v_state:=1;
  END IF;
  IF v_bootstrap THEN
    IF v_state<>1 OR (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>0 THEN
      RAISE EXCEPTION 'BP34 payroll fixture cannot close bootstrap outside ready tick zero';
    END IF;
    UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
  END IF;
  IF v_state IN (1,3) THEN
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_state=2 AND v_present THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'BP34 payroll input acceptance requires ready, paused or running disposable runtime';
  END IF;
END
$bp34_runtime$;

CREATE FUNCTION pg_temp.bp34_test_person(p_family_name text,p_source_ref text,p_tick bigint)
RETURNS integer LANGUAGE plpgsql AS $bp34_person$
DECLARE v_event_type smallint; v_event bigint; v_person integer;
BEGIN
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,transaction_timestamp(),p_tick,'person',p_source_ref,
    jsonb_build_object('fixture',true,'family_name',p_family_name),
    'BP34:PERSON:'||p_source_ref
  ) RETURNING event_id INTO v_event;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES('NPC',p_family_name,p_tick,p_source_ref,v_event)
  RETURNING person_id INTO v_person;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person,1,1,p_tick,v_event,true,false,false);
  RETURN v_person;
END
$bp34_person$;

DO $bp34_payroll$
DECLARE
  v_tick bigint;
  v_event_type smallint;
  v_person_leave integer;
  v_person_attendance integer;
  v_org text:='BP34-PAYROLL-TEST-EMPLOYER';
  v_employment_leave text:='BP34-PAYROLL-EMPLOYMENT-LEAVE';
  v_employment_attendance text:='BP34-PAYROLL-EMPLOYMENT-ATTENDANCE';
  v_snapshot text;
  v_status text;
  v_before_leave bigint;
  v_before_attendance bigint;
  v_after_leave bigint;
  v_after_attendance bigint;
  v_rejected boolean:=false;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present;

  INSERT INTO sw_property.organisation(
    organisation_id,display_name,organisation_type,registered_city,status,source_dataset,source_record
  ) VALUES(
    v_org,'BP34 Disposable Payroll Employer','public_institution','Saltwater','active',
    'bp34-payroll-input-acceptance','{"fixture":true}'::jsonb
  );

  v_person_leave:=pg_temp.bp34_test_person(
    'Payroll Leave NPC','BP34:PERSON:PAYROLL-LEAVE',v_tick
  );
  v_person_attendance:=pg_temp.bp34_test_person(
    'Payroll Attendance NPC','BP34:PERSON:PAYROLL-ATTENDANCE',v_tick
  );

  INSERT INTO sw_hr.employment(
    employment_id,person_id,employer_organisation_id,role_title,employment_status,
    effective_from_tick,effective_to_tick,recorded_tick,source_ref,actor_ref,
    evidence_class,idempotency_key
  ) VALUES
  (v_employment_leave,v_person_leave,v_org,'NPC payroll leave fixture','active',
   v_tick,NULL,v_tick,'BP34:EMPLOYMENT:LEAVE','npc:hr','generated_fictional_canon',
   'BP34:EMPLOYMENT:IDEMPOTENCY:LEAVE'),
  (v_employment_attendance,v_person_attendance,v_org,'NPC payroll attendance fixture','active',
   v_tick,NULL,v_tick,'BP34:EMPLOYMENT:ATTENDANCE','npc:hr','generated_fictional_canon',
   'BP34:EMPLOYMENT:IDEMPOTENCY:ATTENDANCE');

  SELECT count(*) INTO v_before_leave FROM sw_hr.leave_decision;
  SELECT count(*) INTO v_before_attendance FROM sw_hr.actual_attendance;

  PERFORM sw_hr.record_leave_decision(
    'BP34:LEAVE:APPROVED',v_employment_leave,'annual','approved',
    v_tick,v_tick+1,v_person_leave,'BP33:AUTHORITY:HR-LEAVE',
    'BP33:POLICY:PAYROLL-INPUT-TEST',
    'Approved NPC leave interval supplied as a distinct payroll input.',
    'BP34:SOURCE:LEAVE','BP34:IDEMPOTENCY:LEAVE'
  );

  UPDATE sw_runtime.state SET world_tick=v_tick+1 WHERE singleton=1;

  PERFORM sw_hr.record_actual_attendance(
    'BP34:ATTENDANCE:VERIFIED',v_employment_attendance,'BP08:SHIFT:PAYROLL-VERIFIED',
    'present','verified',v_tick,v_tick+1,v_person_attendance,
    'BP34:SOURCE:ATTENDANCE:VERIFIED',
    'Verified NPC attendance is eligible for payroll input intake.',
    'BP34:IDEMPOTENCY:ATTENDANCE:VERIFIED'
  );
  PERFORM sw_hr.record_actual_attendance(
    'BP34:ATTENDANCE:UNVERIFIED',v_employment_attendance,'BP08:SHIFT:PAYROLL-UNVERIFIED',
    'present','unverified',v_tick,v_tick+1,v_person_attendance,
    'BP34:SOURCE:ATTENDANCE:UNVERIFIED',
    'Unverified NPC attendance must not be accepted as payable input.',
    'BP34:IDEMPOTENCY:ATTENDANCE:UNVERIFIED'
  );

  v_snapshot:=sw_finance.capture_payroll_input_snapshot(
    'BP34:PAYROLL:SNAPSHOT:001',v_tick,v_tick+1,
    'npc:finance-payroll-intake','BP34:PAYROLL:SOURCE:001','BP34:PAYROLL:IDEMPOTENCY:001'
  );
  IF v_snapshot<>'BP34:PAYROLL:SNAPSHOT:001' THEN
    RAISE EXCEPTION 'BP34 payroll input capture returned an unexpected snapshot reference';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_finance.payroll_input_snapshot_read
    WHERE snapshot_ref=v_snapshot AND period_start_tick=v_tick
      AND period_end_tick=v_tick+1 AND captured_tick=v_tick+1
      AND input_count=2 AND snapshot_status='captured_pending_pay_basis'
      AND source_watermark LIKE 'BP33:CAPTURE_TICK:%'
  ) THEN
    RAISE EXCEPTION 'BP34 did not capture the expected bounded BP33 payroll input snapshot';
  END IF;

  IF (SELECT count(*) FROM sw_finance.payroll_input_item_read
      WHERE snapshot_ref=v_snapshot)<>2
     OR NOT EXISTS(
       SELECT 1 FROM sw_finance.payroll_input_item_read
       WHERE snapshot_ref=v_snapshot AND input_kind='approved_leave'
         AND source_ref='BP34:LEAVE:APPROVED'
         AND source_verification_status='approved'
         AND calculation_status='held_pay_basis_not_configured'
     )
     OR NOT EXISTS(
       SELECT 1 FROM sw_finance.payroll_input_item_read
       WHERE snapshot_ref=v_snapshot AND input_kind='verified_attendance'
         AND source_ref='BP34:ATTENDANCE:VERIFIED'
         AND source_verification_status='verified'
         AND calculation_status='held_pay_basis_not_configured'
     )
     OR EXISTS(
       SELECT 1 FROM sw_finance.payroll_input_item_read
       WHERE snapshot_ref=v_snapshot AND source_ref='BP34:ATTENDANCE:UNVERIFIED'
     ) THEN
    RAISE EXCEPTION 'BP34 did not preserve approved/verified source boundaries or excluded unverified attendance';
  END IF;

  IF sw_finance.capture_payroll_input_snapshot(
    'BP34:PAYROLL:SNAPSHOT:001',v_tick,v_tick+1,
    'npc:finance-payroll-intake','BP34:PAYROLL:SOURCE:001','BP34:PAYROLL:IDEMPOTENCY:001'
  )<>v_snapshot OR (SELECT count(*) FROM sw_finance.payroll_input_item_read
    WHERE snapshot_ref=v_snapshot)<>2 THEN
    RAISE EXCEPTION 'BP34 payroll input exact replay duplicated or changed the snapshot';
  END IF;

  BEGIN
    PERFORM sw_finance.capture_payroll_input_snapshot(
      'BP34:PAYROLL:SNAPSHOT:FUTURE',v_tick+1,v_tick+2,
      'npc:finance-payroll-intake','BP34:PAYROLL:SOURCE:FUTURE','BP34:PAYROLL:IDEMPOTENCY:FUTURE'
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='BP34 payroll input period must be complete at the committed capture tick' THEN
      v_rejected:=true;
    ELSE RAISE; END IF;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'BP34 accepted an incomplete future payroll period';
  END IF;

  BEGIN
    UPDATE sw_finance.payroll_input_snapshot
      SET snapshot_status='captured_empty' WHERE snapshot_ref=v_snapshot;
    RAISE EXCEPTION 'BP34 payroll input snapshot was mutable';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='BP34 payroll input snapshot was mutable' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE sw_finance.payroll_input_item
      SET units_ticks=units_ticks+1 WHERE snapshot_ref=v_snapshot;
    RAISE EXCEPTION 'BP34 payroll input item was mutable';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='BP34 payroll input item was mutable' THEN RAISE; END IF;
  END;

  SELECT count(*) INTO v_after_leave FROM sw_hr.leave_decision;
  SELECT count(*) INTO v_after_attendance FROM sw_hr.actual_attendance;
  IF v_after_leave<>v_before_leave+1 OR v_after_attendance<>v_before_attendance+2 THEN
    RAISE EXCEPTION 'BP34 payroll intake changed BP33 source-record ownership or duplicated source inputs';
  END IF;

  IF to_regclass('sw_finance.payroll_calculation') IS NOT NULL
     OR to_regclass('sw_finance.payroll_run') IS NOT NULL
     OR to_regclass('sw_finance.payroll_payment') IS NOT NULL THEN
    RAISE EXCEPTION 'BP34 minimum input intake must not silently create a payroll engine';
  END IF;

  IF has_table_privilege('sw_game_command','sw_finance.payroll_input_snapshot','INSERT')
     OR has_table_privilege('sw_game_command','sw_finance.payroll_input_item','INSERT')
     OR NOT has_function_privilege('sw_game_command',
       'sw_finance.capture_payroll_input_snapshot(text,bigint,bigint,text,text,text)','EXECUTE')
     OR NOT has_table_privilege('sw_game_readonly','sw_finance.payroll_input_snapshot_read','SELECT')
     OR NOT has_table_privilege('sw_game_readonly','sw_finance.payroll_input_item_read','SELECT') THEN
    RAISE EXCEPTION 'BP34 payroll input interface permissions do not preserve controlled-write/read-only boundaries';
  END IF;
END
$bp34_payroll$;

ROLLBACK;
