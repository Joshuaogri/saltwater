-- BP39-01 checkpoint and controlled abandoned-claim recovery acceptance.
-- Disposable PostgreSQL only. All state and fixtures roll back.
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

DO $bp39$
DECLARE
  tick bigint;
  v_event_id bigint;
  v_person integer;
  claimed record;
  result_status text;
  v_checkpoint_id uuid;
  report jsonb;
  temporal_fixture jsonb;
  unresolved_id bigint;
  unresolved_claim record;
  blocked boolean:=false;
  checkpoint_row_bytes integer;
  recovery_row_bytes integer;
  population_reconciled boolean:=true;
BEGIN
  UPDATE sw_runtime.state SET state=1,player_present=false
    WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false
    WHERE singleton=1 AND bootstrap_open=true;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  SELECT world_tick INTO tick FROM sw_runtime.state WHERE singleton=1;
  v_person:=sw_people.create_person(
    'BP03','RecoveryPopulation','BP39:BP03:RECOVERY:PERSON',
    'test:bp39','Person used to verify BP03 population ledger across recovery');
  PERFORM sw_people.set_population_qualifications(
    v_person,true,false,false,'BP39:BP03:RECOVERY:QUALIFICATION',
    'test:bp39','Include one canonical resident for recovery reconciliation');
  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>1 THEN
    RAISE EXCEPTION 'BP03 population ledger was not reconciled before recovery';
  END IF;
  BEGIN
    PERFORM sw_people.set_population_qualifications(
      v_person,false,false,false,'BP39:BP03:RECOVERY:ROLLBACK',
      'test:bp39','Rollback-only population departure');
    RAISE EXCEPTION 'BP39 population rollback marker';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP39 population rollback marker' THEN RAISE; END IF;
  END;
  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>1
    OR NOT EXISTS(SELECT 1 FROM sw_people.population_state
      WHERE person_id=v_person AND life_status=1 AND scope_status=1) THEN
    RAISE EXCEPTION 'BP03 population state did not recover after rollback';
  END IF;
  temporal_fixture:=jsonb_build_object(
    'format','saltwater.temporal-configuration','format_version',1,
    'configuration_id','bp39-fixture-calendar','configuration_version',1,
    'epoch_tick',0,'ticks_per_day',100,
    'calendar',jsonb_build_object('calendar_id','bp39-fixture-calendar','version',1,
      'epoch_year',100,'month_cycle',jsonb_build_array(jsonb_build_array(30,30,30))),
    'timezone',jsonb_build_object('timezone_id','bp39-fixture-zone','version',1,
      'initial_offset_ticks',0,'transitions','[]'::jsonb)
  );
  -- The test must honour BP30 authority rather than bypassing its decision gate.
  blocked:=false;
  BEGIN
    PERFORM sw_runtime.register_temporal_configuration(
      'bp39-fixture-calendar',1,temporal_fixture,'test:operator','approval:BP39-01','fixture:bp39'
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='temporal configuration registration requires an approved BP30 decision' THEN
      blocked:=true;
    ELSE RAISE; END IF;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'BP37 accepted an unapproved temporal registration'; END IF;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,effective_to_tick,subdelegation_allowed,
    source_decision_ref,source_ref
  ) VALUES
    ('bp39-grant-register-v1','test:governance','test:operator','BP30_TEST',
     'register_temporal_configuration','temporal_configuration','bp39-fixture-calendar:1',
     0,NULL,false,'BP39-TEST-REGISTER-V1','test:bp39:authority-grant'),
    ('bp39-grant-activate-v1','test:governance','test:operator','BP30_TEST',
     'activate_temporal_configuration','temporal_configuration','bp39-fixture-calendar:1',
     0,NULL,false,'BP39-TEST-ACTIVATE-V1','test:bp39:authority-grant'),
    ('bp39-grant-register-v2','test:governance','test:operator','BP30_TEST',
     'register_temporal_configuration','temporal_configuration','bp39-fixture-calendar:2',
     0,NULL,false,'BP39-TEST-REGISTER-V2','test:bp39:authority-grant'),
    ('bp39-grant-activate-v2','test:governance','test:operator','BP30_TEST',
     'activate_temporal_configuration','temporal_configuration','bp39-fixture-calendar:2',
     0,NULL,false,'BP39-TEST-ACTIVATE-V2','test:bp39:authority-grant');

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,authority_grant_id,
    scope_kind,scope_ref,effective_tick,expires_tick,rationale,conditions,source_ref,idempotency_key
  ) VALUES
    ('BP39-TEST-REGISTER-V1','register_temporal_configuration','approved','test:operator',
     'test:operator','bp39-grant-register-v1','temporal_configuration','bp39-fixture-calendar:1',
     0,NULL,'Disposable BP39 temporal registration fixture','{}','test:bp39:decision','bp39:register:v1'),
    ('BP39-TEST-ACTIVATE-V1','activate_temporal_configuration','approved','test:operator',
     'test:operator','bp39-grant-activate-v1','temporal_configuration','bp39-fixture-calendar:1',
     0,NULL,'Disposable BP39 temporal activation fixture','{}','test:bp39:decision','bp39:activate:v1'),
    ('BP39-TEST-REGISTER-V2','register_temporal_configuration','approved','test:operator',
     'test:operator','bp39-grant-register-v2','temporal_configuration','bp39-fixture-calendar:2',
     0,NULL,'Disposable BP39 temporal registration fixture','{}','test:bp39:decision','bp39:register:v2'),
    ('BP39-TEST-ACTIVATE-V2','activate_temporal_configuration','approved','test:operator',
     'test:operator','bp39-grant-activate-v2','temporal_configuration','bp39-fixture-calendar:2',
     0,NULL,'Disposable BP39 temporal activation fixture','{}','test:bp39:decision','bp39:activate:v2');

  PERFORM sw_runtime.register_temporal_configuration(
    'bp39-fixture-calendar',1,temporal_fixture,'test:operator','BP39-TEST-REGISTER-V1','fixture:bp39'
  );
  PERFORM sw_runtime.activate_temporal_configuration(
    'bp39-fixture-calendar',1,tick,'bp39-fixture-calendar-activation',
    'test:operator','BP39-TEST-ACTIVATE-V1'
  );

  v_event_id:=sw_runtime.submit_event_work(
    'GEO_CREATED','geography','geo.create',1,1,tick,0,'bp39-recovery-fixture',
    'test:actor','geography','fixture:recovery',NULL,NULL,'internal',3
  );
  SELECT * INTO claimed FROM sw_runtime.claim_due_event_work();
  IF claimed.event_id<>v_event_id THEN RAISE EXCEPTION 'recovery fixture was not claimed'; END IF;
  v_checkpoint_id:=sw_runtime.capture_checkpoint_manifest(
    'disposable-ci','saltwater','main','saltwater_test','test:operator','approval:BP39-01'
  );
  PERFORM sw_runtime.capture_domain_record_manifest(v_checkpoint_id);
  report:=sw_runtime.validate_domain_record_manifest(v_checkpoint_id);
  IF report->>'status'<>'pass' THEN
    RAISE EXCEPTION 'BP38 canonical record manifest did not validate: %',report;
  END IF;
  IF EXISTS (
      SELECT 1 FROM sw_core.record_schema_contract
      WHERE owner_domain='custody'
        AND record_type IN ('custody.episode','custody.handover_offer')
    ) AND (
      SELECT count(*) FROM sw_runtime.checkpoint_domain_record_manifest
      WHERE checkpoint_id=v_checkpoint_id AND owner_domain='custody'
        AND record_type IN ('custody.episode','custody.handover_offer')
    ) <> (
      SELECT count(DISTINCT record_type) FROM sw_core.record_schema_contract
      WHERE owner_domain='custody'
        AND record_type IN ('custody.episode','custody.handover_offer')
    ) THEN
    RAISE EXCEPTION 'BP39 checkpoint omitted a registered BP26 custody record type with zero records';
  END IF;
  PERFORM sw_runtime.register_temporal_configuration(
    'bp39-fixture-calendar',2,
    jsonb_set(temporal_fixture,'{configuration_version}','2'::jsonb),
    'test:operator','BP39-TEST-REGISTER-V2','fixture:bp39-v2'
  );
  PERFORM sw_runtime.activate_temporal_configuration(
    'bp39-fixture-calendar',2,tick,'bp39-fixture-calendar-activation-v2',
    'test:operator','BP39-TEST-ACTIVATE-V2'
  );

  PERFORM sw_runtime.begin_event_claim_recovery('test:operator','approval:BP39-01');
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)<>4
     OR (SELECT player_present FROM sw_runtime.state WHERE singleton=1) THEN
    RAISE EXCEPTION 'recovery did not freeze the runtime';
  END IF;
  result_status:=sw_runtime.reconcile_event_claim(
    v_event_id,claimed.claim_token,'effect_committed','geography',
    'owner:geography:reconciliation:fixture','domain:geography:outcome:fixture',
    'test:operator','approval:BP39-01','owner_confirmed_committed',
    'bp39-recovery-decision-1',NULL
  );
  IF result_status<>'completed' THEN RAISE EXCEPTION 'committed owner effect was not finalised'; END IF;
  IF (SELECT status FROM sw_runtime.event_work WHERE event_id=v_event_id)<>'completed'
     OR (SELECT outcome_ref FROM sw_runtime.event_work WHERE event_id=v_event_id)
       <>'domain:geography:outcome:fixture' THEN
    RAISE EXCEPTION 'recovery did not preserve the owner outcome reference';
  END IF;
  blocked:=false;
  BEGIN
    PERFORM sw_runtime.finish_event_claim_recovery(v_checkpoint_id);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='recovery checkpoint temporal configuration does not match the active configuration' THEN
      blocked:=true;
    ELSE RAISE; END IF;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'recovery resumed from a checkpoint with a different calendar'; END IF;
  v_checkpoint_id:=sw_runtime.capture_checkpoint_manifest(
    'disposable-ci','saltwater','main','saltwater_test','test:operator','approval:BP39-01'
  );
  IF NOT sw_runtime.finish_event_claim_recovery(v_checkpoint_id) THEN
    RAISE EXCEPTION 'valid recovery did not return runtime to ready';
  END IF;
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)<>1
     OR (SELECT player_present FROM sw_runtime.state WHERE singleton=1) THEN
    RAISE EXCEPTION 'recovery completion did not leave runtime safely ready and absent';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.event_work_attempt
      WHERE event_id=v_event_id AND attempt_status='completed')<>1 THEN
    RAISE EXCEPTION 'recovery completion attempt history missing';
  END IF;
  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>1
    OR NOT EXISTS(SELECT 1 FROM sw_people.person WHERE person_id=v_person) THEN
    RAISE EXCEPTION 'BP03 population ledger or canonical person link changed during checkpoint recovery';
  END IF;

  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  unresolved_id:=sw_runtime.submit_event_work(
    'GEO_CREATED','geography','geo.create',1,1,tick,0,'bp39-indeterminate-fixture',
    'test:actor','geography','fixture:indeterminate',NULL,NULL,'internal',3
  );
  SELECT * INTO unresolved_claim FROM sw_runtime.claim_due_event_work();
  IF unresolved_claim.event_id<>unresolved_id THEN
    RAISE EXCEPTION 'indeterminate fixture was not claimed';
  END IF;
  PERFORM sw_runtime.begin_event_claim_recovery('test:operator','approval:BP39-01');
  result_status:=sw_runtime.reconcile_event_claim(
    unresolved_id,unresolved_claim.claim_token,'indeterminate','geography',
    'owner:geography:reconciliation:indeterminate',NULL,
    'test:operator','approval:BP39-01','owner_cannot_determine',
    'bp39-indeterminate-decision',NULL
  );
  IF result_status<>'quarantined' THEN
    RAISE EXCEPTION 'indeterminate effect was not quarantined';
  END IF;
  v_checkpoint_id:=sw_runtime.capture_checkpoint_manifest(
    'disposable-ci','saltwater','main','saltwater_test','test:operator','approval:BP39-01'
  );
  BEGIN
    PERFORM sw_runtime.finish_event_claim_recovery(v_checkpoint_id);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unresolved or quarantined event claims block recovery completion' THEN
      blocked:=true;
    ELSE RAISE; END IF;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'quarantined work did not block recovery completion'; END IF;
  result_status:=sw_runtime.resolve_quarantined_event_claim(
    unresolved_id,unresolved_claim.claim_token,'effect_absent','geography',
    'owner:geography:reconciliation:resolved-absent',NULL,
    'test:operator','approval:BP39-01','owner_confirmed_absent',
    'bp39-indeterminate-resolution',NULL
  );
  IF result_status<>'failed' THEN
    RAISE EXCEPTION 'conclusive absence did not safely release work for retry';
  END IF;
  v_checkpoint_id:=sw_runtime.capture_checkpoint_manifest(
    'disposable-ci','saltwater','main','saltwater_test','test:operator','approval:BP39-01'
  );
  IF NOT sw_runtime.finish_event_claim_recovery(v_checkpoint_id) THEN
    RAISE EXCEPTION 'resolved recovery did not finish';
  END IF;

  v_checkpoint_id:=sw_runtime.capture_checkpoint_manifest(
    'disposable-ci','saltwater','main','saltwater_test',
    'test:operator','approval:BP39-01'
  );
  SELECT pg_column_size(m) INTO checkpoint_row_bytes
    FROM sw_runtime.checkpoint_manifest m WHERE m.checkpoint_id=v_checkpoint_id;
  SELECT pg_column_size(r) INTO recovery_row_bytes
    FROM sw_runtime.event_claim_recovery r
    WHERE r.event_id=unresolved_id ORDER BY r.recovery_id DESC LIMIT 1;
  RAISE NOTICE 'BP39_CHECKPOINT_ROW_BYTES=%',checkpoint_row_bytes;
  RAISE NOTICE 'BP39_RECOVERY_ROW_BYTES=%',recovery_row_bytes;
  report:=sw_runtime.validate_checkpoint_manifest(v_checkpoint_id);
  IF report->'gates'->'schema_watermark'->>'status'<>'pass'
     OR report->'gates'->'runtime_and_tick'->>'status'<>'pass'
     OR report->'gates'->'event_work'->>'status'<>'pass'
     OR report->'gates'->'append_only_history'->>'status'<>'pass' THEN
    RAISE EXCEPTION 'matching checkpoint failed a required measured gate: %',report;
  END IF;
  -- This fixture does not provision the full business registry, so its
  -- business-minimum gate is outside this recovery-specific acceptance.
  IF report->'gates'->'permission_hidden_truth'->>'status'<>'pass' THEN
    RAISE EXCEPTION 'ordinary game roles can access recovery artifacts: %',report;
  END IF;

  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  report:=sw_runtime.validate_checkpoint_manifest(v_checkpoint_id);
  IF report->'gates'->'runtime_and_tick'->>'status'<>'fail'
     OR COALESCE((report->>'valid')::boolean,true) THEN
    RAISE EXCEPTION 'mismatched restored tick was not rejected: %',report;
  END IF;

  -- Checkpoint artifacts and recovery functions are not directly readable or
  -- executable by ordinary game roles.
  IF has_table_privilege('sw_game_readonly','sw_runtime.checkpoint_manifest','SELECT')
     OR has_table_privilege('sw_game_command','sw_runtime.checkpoint_manifest','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_runtime.event_claim_recovery','SELECT')
     OR has_table_privilege('sw_game_command','sw_runtime.event_claim_recovery','SELECT')
     OR has_function_privilege('sw_game_readonly',
       'sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_command',
       'sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_runtime.validate_checkpoint_manifest(uuid)','EXECUTE')
     OR has_function_privilege('sw_game_command',
       'sw_runtime.validate_checkpoint_manifest(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'ordinary game roles can access protected recovery artifacts or functions';
  END IF;

  -- Deliberate digest corruption must be visible in the manifest integrity gate.
  ALTER TABLE sw_runtime.checkpoint_manifest DISABLE TRIGGER checkpoint_manifest_validation_guard;
  UPDATE sw_runtime.checkpoint_manifest
    SET manifest_digest=repeat('0',32)
    WHERE checkpoint_id=v_checkpoint_id;
  ALTER TABLE sw_runtime.checkpoint_manifest ENABLE TRIGGER checkpoint_manifest_validation_guard;
  report:=sw_runtime.validate_checkpoint_manifest(v_checkpoint_id);
  IF report->'gates'->'manifest_identity'->>'status'<>'fail' THEN
    RAISE EXCEPTION 'tampered recovery manifest digest was not detected: %',report;
  END IF;
END
$bp39$;

SELECT relname,pg_relation_size(c.oid) AS heap_bytes,
       pg_indexes_size(c.oid) AS index_bytes,
       pg_total_relation_size(c.oid) AS total_bytes
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='sw_runtime'
  AND c.relname IN ('checkpoint_manifest','event_claim_recovery')
ORDER BY c.relname;

ROLLBACK;
