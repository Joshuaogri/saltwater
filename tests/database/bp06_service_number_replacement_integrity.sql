-- BP06 production-schema service-number replacement acceptance.
-- Uses the live table contract: no core event_type or personnel_service_event.event_id.
\set ON_ERROR_STOP on
BEGIN;
DO $bp06_service_number$
DECLARE
  v_personnel uuid:=gen_random_uuid();
  v_appointment uuid:=gen_random_uuid();
  v_tick bigint;
  v_result text;
  v_rejected boolean:=false;
  v_error text;
  v_function text:='sw_police.replace_personnel_service_number(uuid,text,bigint,text,text,text,text,text)';
BEGIN
  UPDATE sw_runtime.state SET state=2,player_present=true,bootstrap_open=false WHERE singleton=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  INSERT INTO sw_police.personnel(
    personnel_id,person_id,personnel_category,service_classification,
    created_tick,source_ref,created_by_ref
  ) VALUES(
    v_personnel,1001,'sworn_officer','sworn',v_tick,
    'BP06:TEST:SN-PERSONNEL','simulation:bp06-disposable-test'
  );

  INSERT INTO sw_police.personnel_service_engagement(
    appointment_id,personnel_id,personnel_category,appointment_type,
    service_state,is_primary,effective_from_tick,source_ref
  ) VALUES(
    v_appointment,v_personnel,'sworn_officer','direct_entry',
    'active',true,v_tick,'BP06:TEST:SN-APPOINTMENT'
  );

  INSERT INTO sw_police.service_number_history(
    personnel_id,service_number,event_kind,effective_tick,source_ref
  ) VALUES(
    v_personnel,'SWP-TEST-001','issued',v_tick,'BP06:TEST:SN-ISSUED'
  );

  v_result:=sw_police.replace_personnel_service_number(
    v_personnel,'SWP-TEST-002',v_tick,
    'simulation:personnel-admin','BP06:TEST:AUTHORITY',
    'Correct an incorrectly issued service number',
    'BP06:TEST:SN-CHANGE-001','bp06-sn-replace-0001'
  );
  IF v_result<>'SWP-TEST-002' THEN
    RAISE EXCEPTION 'service-number replacement returned wrong number';
  END IF;

  -- Exact replay returns the original result without a second event/history row.
  v_result:=sw_police.replace_personnel_service_number(
    v_personnel,'SWP-TEST-002',v_tick,
    'simulation:personnel-admin','BP06:TEST:AUTHORITY',
    'Correct an incorrectly issued service number',
    'BP06:TEST:SN-CHANGE-001','bp06-sn-replace-0001'
  );
  IF v_result<>'SWP-TEST-002'
     OR (SELECT service_number FROM sw_police.personnel WHERE personnel_id=v_personnel)<>'SWP-TEST-002'
     OR (SELECT count(*) FROM sw_police.personnel_service_event
         WHERE personnel_id=v_personnel AND event_kind='service_number_changed')<>1
     OR (SELECT count(*) FROM sw_police.service_number_history
         WHERE personnel_id=v_personnel AND service_number='SWP-TEST-002' AND event_kind='changed')<>1
     OR NOT EXISTS(SELECT 1 FROM sw_police.service_number_history
                   WHERE personnel_id=v_personnel AND service_number='SWP-TEST-001' AND event_kind='issued') THEN
    RAISE EXCEPTION 'replacement replay duplicated history or failed to reserve the old number';
  END IF;

  -- A conflicting replay must fail even when it reuses the same idempotency key.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.replace_personnel_service_number(
      v_personnel,'SWP-TEST-003',v_tick,
      'simulation:personnel-admin','BP06:TEST:AUTHORITY',
      'Conflicting replay','BP06:TEST:SN-CHANGE-CONFLICT','bp06-sn-replace-0001'
    );
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error<>'service-number idempotency key replayed with a different or incomplete payload' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'conflicting service-number idempotency replay was accepted';
  END IF;

  -- A retired/previously issued number cannot be reused.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.replace_personnel_service_number(
      v_personnel,'SWP-TEST-001',v_tick,
      'simulation:personnel-admin','BP06:TEST:AUTHORITY',
      'Attempt to reuse reserved number','BP06:TEST:SN-CHANGE-REUSE','bp06-sn-replace-0002'
    );
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error<>'service number is already current or reserved in immutable history' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'previously issued service number was reused';
  END IF;

  IF NOT has_schema_privilege('sw_game_command','sw_police','USAGE')
     OR has_schema_privilege('sw_game_readonly','sw_police','USAGE')
     OR NOT has_column_privilege('sw_police_personnel_owner','sw_runtime.state','singleton','UPDATE')
     OR NOT has_function_privilege('sw_game_command',v_function,'EXECUTE')
     OR has_function_privilege('sw_game_readonly',v_function,'EXECUTE')
     OR EXISTS(SELECT 1 FROM pg_proc p, LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
               WHERE p.oid=to_regprocedure(v_function) AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'service-number replacement function ACL is not command-only';
  END IF;
END
$bp06_service_number$;
ROLLBACK;
SELECT 'BP06 production-schema service-number replacement acceptance passed' AS result;
