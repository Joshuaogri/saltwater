\set ON_ERROR_STOP on
-- All runtime/structure fixture changes are transactional and leave later suites pristine.
BEGIN;
-- BP05 controlled structure-change writer acceptance.
-- Run after proposals 0023, 0041 and 0043 on disposable PostgreSQL.
DO $bp05$
DECLARE
  v_event_id bigint;
  v_replay_id bigint;
  v_rejected boolean;
  v_tick bigint;
  v_manifest jsonb:=jsonb_build_object(
    'open_cases_preserved',true,
    'assignments_preserved',true,
    'resources_preserved',true,
    'historical_records_preserved',true,
    'review_ref','BP05-TEST-IMPACT-REVIEW'
  );
BEGIN
  -- Structural writes are game actions: initialise the disposable runtime in
  -- running/player-present state and advance only through committed ticks.
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;

  -- Rename is effective-dated; prior snapshots retain the former name.
  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<5 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;
  SELECT sw_police.apply_organisation_component_change(
    'SWPS-UNIT-PERF','component_renamed',5,NULL,
    'Performance Assurance Test Name','PATN',
    'npc:structure-test','BP30:TEST-AUTHORITY','Disposable acceptance rename',
    v_manifest,'BP05:TEST:RENAME','BP05-RENAME-0001'
  ) INTO v_event_id;
  IF (SELECT official_name FROM sw_police.organisation_component_at_tick(4)
      WHERE component_id='SWPS-UNIT-PERF')='Performance Assurance Test Name' THEN
    RAISE EXCEPTION 'future rename leaked into pre-change component snapshot';
  END IF;
  IF (SELECT official_name FROM sw_police.organisation_component_at_tick(5)
      WHERE component_id='SWPS-UNIT-PERF')<>'Performance Assurance Test Name' THEN
    RAISE EXCEPTION 'component rename did not resolve at its effective tick';
  END IF;

  SELECT sw_police.apply_organisation_component_change(
    'SWPS-UNIT-PERF','component_renamed',5,NULL,
    'Performance Assurance Test Name','PATN',
    'npc:structure-test','BP30:TEST-AUTHORITY','Disposable acceptance rename',
    v_manifest,'BP05:TEST:RENAME','BP05-RENAME-0001'
  ) INTO v_replay_id;
  IF v_replay_id<>v_event_id THEN
    RAISE EXCEPTION 'same idempotent structure-change request did not return its original event';
  END IF;

  -- Reuse of an idempotency key for different content must fail closed.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PERF','component_renamed',5,NULL,
      'Different Name','DIFF',
      'npc:structure-test','BP30:TEST-AUTHORITY','Conflicting request',
      v_manifest,'BP05:TEST:RENAME','BP05-RENAME-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'conflicting structure-change idempotency key was accepted';
  END IF;

  -- A leaf component with no posts/positions can be reparented without
  -- orphaning personnel posts or active child components.
  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<10 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;
  SELECT sw_police.apply_organisation_component_change(
    'SWPS-UNIT-PERF','component_reparented',10,'SWPS-DIV-EXEC',
    NULL,NULL,'npc:structure-test','BP30:TEST-AUTHORITY',
    'Disposable acceptance reparent',v_manifest,
    'BP05:TEST:REPARENT','BP05-REPARENT-0001'
  ) INTO v_event_id;
  IF (SELECT parent_component_id FROM sw_police.organisation_component_at_tick(9)
      WHERE component_id='SWPS-UNIT-PERF')<>'SWPS-DIV-RECORDS' THEN
    RAISE EXCEPTION 'prior parent relationship was not preserved historically';
  END IF;
  IF (SELECT parent_component_id FROM sw_police.organisation_component_at_tick(10)
      WHERE component_id='SWPS-UNIT-PERF')<>'SWPS-DIV-EXEC' THEN
    RAISE EXCEPTION 'new parent relationship did not resolve at the change tick';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.organisation_reporting_at_tick(10)
    WHERE from_component_id='SWPS-UNIT-PERF'
      AND to_component_id='SWPS-DIV-RECORDS'
      AND relationship_type='administrative'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_police.organisation_reporting_at_tick(10)
    WHERE from_component_id='SWPS-UNIT-PERF'
      AND to_component_id='SWPS-DIV-EXEC'
      AND relationship_type='administrative'
  ) THEN
    RAISE EXCEPTION 'component reporting link did not terminate and replace at the effective tick';
  END IF;
  IF (SELECT count(*) FROM sw_police.organisation_reporting_at_tick(9))<>47
     OR (SELECT count(*) FROM sw_police.organisation_reporting_at_tick(10))<>47 THEN
    RAISE EXCEPTION 'effective reporting snapshot count changed unexpectedly after one-for-one reparent';
  END IF;

  -- Reparenting a staffed or positioned component is blocked until a
  -- separate post/position migration has been implemented.
  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<11 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PATROL','component_reparented',11,'SWPS-DIV-EXEC',
      NULL,NULL,'npc:structure-test','BP30:TEST-AUTHORITY',
      'Must be blocked because post links require migration',v_manifest,
      'BP05:TEST:UNSAFE-REPARENT','BP05-UNSAFE-REPARENT-01'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'reparenting a component with authorised posts was not blocked';
  END IF;

  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<12 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  -- Create an isolated, unstaffed leaf team in the disposable fixture.
  -- It has no positions, posts or critical functional responsibilities, so
  -- lifecycle transitions can be tested without disabling a live baseline unit.
  INSERT INTO sw_police.structure_version(
    structure_version_id,version_no,effective_tick,change_reason,source_ref
  ) VALUES (
    'SWPS-ORG-TEST-LIFECYCLE',4,12,'Disposable lifecycle fixture','BP05:TEST:LIFECYCLE'
  );
  INSERT INTO sw_police.organisation_component(
    component_id,component_code,component_type,created_tick,source_ref
  ) VALUES (
    'SWPS-TEST-LIFECYCLE','TEST_LIFECYCLE','team',12,'BP05:TEST:LIFECYCLE'
  );
  INSERT INTO sw_police.organisation_component_version(
    component_id,version_no,structure_version_id,parent_component_id,
    official_name,abbreviation,mission,functional_remit,geographic_scope,
    activation_status,effective_from_tick,source_ref
  ) VALUES (
    'SWPS-TEST-LIFECYCLE',1,'SWPS-ORG-TEST-LIFECYCLE','SWPS-DIV-EXEC',
    'Disposable Lifecycle Test Team','DLTT','Test-only lifecycle fixture',
    'No production function ownership','SALTWATER_CITY_STATE',
    'active',12,'BP05:TEST:LIFECYCLE'
  );
  INSERT INTO sw_police.reporting_relationship(
    relationship_id,from_component_id,to_component_id,relationship_type,
    effective_from_tick,relationship_scope,source_ref,authority_ref,actor_ref,reason
  ) VALUES (
    'BP05-TEST-LIFECYCLE-PARENT','SWPS-TEST-LIFECYCLE','SWPS-DIV-EXEC',
    'administrative',12,'COMPONENT','BP05:TEST:LIFECYCLE',
    'BP30:TEST-AUTHORITY','test:bp05','Disposable lifecycle fixture parent'
  );

  -- Reverse the child-to-parent edge: the reporting relationship trigger must
  -- reject this multi-node cycle, not merely rely on later hierarchy readers.
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.reporting_relationship(
      relationship_id,from_component_id,to_component_id,relationship_type,
      effective_from_tick,relationship_scope,source_ref,authority_ref,actor_ref,reason
    ) VALUES (
      'BP05-TEST-LIFECYCLE-CYCLE','SWPS-DIV-EXEC','SWPS-TEST-LIFECYCLE',
      'administrative',12,'COMPONENT','BP05:TEST:LIFECYCLE:CYCLE',
      'BP30:TEST-AUTHORITY','test:bp05','Cycle rejection acceptance'
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'reporting relationship would create a circular command hierarchy%' THEN
      v_rejected:=true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_rejected OR EXISTS(
    SELECT 1 FROM sw_police.reporting_relationship
    WHERE relationship_id='BP05-TEST-LIFECYCLE-CYCLE'
  ) THEN
    RAISE EXCEPTION 'circular command hierarchy edge was not atomically rejected';
  END IF;

  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<15 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  -- Suspension, reactivation and closure are effective-dated lifecycle
  -- operations for a component with no remaining posts or active children.
  SELECT sw_police.apply_organisation_component_change(
    'SWPS-TEST-LIFECYCLE','component_suspended',15,NULL,NULL,NULL,
    'npc:structure-test','BP30:TEST-AUTHORITY',
    'Disposable acceptance suspension',v_manifest,
    'BP05:TEST:SUSPEND','BP05-SUSPEND-0001'
  ) INTO v_event_id;
  IF (SELECT activation_status FROM sw_police.organisation_component_at_tick(14)
      WHERE component_id='SWPS-TEST-LIFECYCLE')<>'active'
     OR (SELECT activation_status FROM sw_police.organisation_component_at_tick(15)
      WHERE component_id='SWPS-TEST-LIFECYCLE')<>'suspended' THEN
    RAISE EXCEPTION 'component suspension did not preserve the prior state and apply at its effective tick';
  END IF;

  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<20 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  -- A suspended component can return to service under an active parent.
  SELECT sw_police.apply_organisation_component_change(
    'SWPS-TEST-LIFECYCLE','component_reactivated',20,NULL,NULL,NULL,
    'npc:structure-test','BP30:TEST-AUTHORITY',
    'Disposable acceptance reactivation',v_manifest,
    'BP05:TEST:REACTIVATE','BP05-REACTIVATE-0001'
  ) INTO v_event_id;
  IF (SELECT activation_status FROM sw_police.organisation_component_at_tick(19)
      WHERE component_id='SWPS-TEST-LIFECYCLE')<>'suspended'
     OR (SELECT activation_status FROM sw_police.organisation_component_at_tick(20)
      WHERE component_id='SWPS-TEST-LIFECYCLE')<>'active' THEN
    RAISE EXCEPTION 'component reactivation did not resolve at its effective tick';
  END IF;

  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<25 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  -- A leaf component with no posts, positions or critical function ownership
  -- can close; its historical identity and previous snapshots remain intact.
  SELECT sw_police.apply_organisation_component_change(
    'SWPS-TEST-LIFECYCLE','component_closed',25,NULL,NULL,NULL,
    'npc:structure-test','BP30:TEST-AUTHORITY',
    'Disposable acceptance closure',v_manifest,
    'BP05:TEST:CLOSE-SAFE','BP05-CLOSE-SAFE-01'
  ) INTO v_event_id;
  IF (SELECT activation_status FROM sw_police.organisation_component_at_tick(24)
      WHERE component_id='SWPS-TEST-LIFECYCLE')<>'active'
     OR (SELECT activation_status FROM sw_police.organisation_component_at_tick(25)
      WHERE component_id='SWPS-TEST-LIFECYCLE')<>'closed' THEN
    RAISE EXCEPTION 'component closure did not preserve history and apply at its effective tick';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.organisation_reporting_at_tick(25)
    WHERE from_component_id='SWPS-TEST-LIFECYCLE'
      AND relationship_type IN ('administrative','command')
  ) THEN
    RAISE EXCEPTION 'closed component retained an active organisational reporting link';
  END IF;

  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<26 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  -- Missing impact confirmations must prevent any structural write.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PERF','component_renamed',26,NULL,
      'Unsafe Rename','UNSAFE',
      'npc:structure-test','BP30:TEST-AUTHORITY','Missing impact confirmation',
      jsonb_build_object('open_cases_preserved',true),
      'BP05:TEST:UNSAFE','BP05-UNSAFE-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'structure change without complete impact manifest was accepted';
  END IF;

  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<30 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  -- Closing a component that still owns authorised posts is blocked.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PATROL','component_closed',30,NULL,NULL,NULL,
      'npc:structure-test','BP30:TEST-AUTHORITY',
      'Must be blocked while authorised posts remain',v_manifest,
      'BP05:TEST:CLOSE','BP05-CLOSE-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'closing a component with authorised posts was not blocked';
  END IF;

  -- BP05 deliberately does not implement atomic unit merger/split. Such a
  -- change requires a separately designed multi-component migration plan; BP08
  -- must fail closed rather than partially moving posts, staff or coverage.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PERF','component_merged',30,NULL,NULL,NULL,
      'npc:structure-test','BP30:TEST-AUTHORITY','Merger is not an approved single-component operation',
      v_manifest,'BP05:TEST:MERGE','BP05-MERGE-UNSUPPORTED'
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'unsupported single-component change kind%' THEN
      v_rejected:=true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'unsupported unit merger was not rejected'; END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PERF','component_split',30,NULL,NULL,NULL,
      'npc:structure-test','BP30:TEST-AUTHORITY','Split is not an approved single-component operation',
      v_manifest,'BP05:TEST:SPLIT','BP05-SPLIT-UNSUPPORTED'
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'unsupported single-component change kind%' THEN
      v_rejected:=true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'unsupported unit split was not rejected'; END IF;

  -- Future-effective requests are rejected even while running.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PERF','component_renamed',31,NULL,
      'Future Rename','FUT',
      'npc:structure-test','BP30:TEST-AUTHORITY','Future tick must not execute',
      v_manifest,'BP05:TEST:FUTURE','BP05-FUTURE-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS(
    SELECT 1 FROM sw_police.structure_change_event
    WHERE idempotency_key='BP05-FUTURE-0001'
  ) THEN
    RAISE EXCEPTION 'future-effective structural change was not atomically rejected';
  END IF;

  -- Paused and player-absent runtimes cannot execute structural changes.
  UPDATE sw_runtime.state SET state=3 WHERE singleton=1;
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PERF','component_renamed',30,NULL,
      'Paused Rename','PAU',
      'npc:structure-test','BP30:TEST-AUTHORITY','Paused clock must freeze changes',
      v_manifest,'BP05:TEST:PAUSED','BP05-PAUSED-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS(
    SELECT 1 FROM sw_police.structure_change_event
    WHERE idempotency_key='BP05-PAUSED-0001'
  ) THEN
    RAISE EXCEPTION 'paused structural change was not atomically rejected';
  END IF;

  UPDATE sw_runtime.state SET state=0,player_present=false WHERE singleton=1;
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PERF','component_renamed',30,NULL,
      'Absent Rename','ABS',
      'npc:structure-test','BP30:TEST-AUTHORITY','Absent player must freeze changes',
      v_manifest,'BP05:TEST:ABSENT','BP05-ABSENT-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS(
    SELECT 1 FROM sw_police.structure_change_event
    WHERE idempotency_key='BP05-ABSENT-0001'
  ) THEN
    RAISE EXCEPTION 'player-absent structural change was not atomically rejected';
  END IF;

  IF (SELECT count(*) FROM sw_police.structure_change_event
      WHERE idempotency_key='BP05-RENAME-0001')<>1
     OR (SELECT count(*) FROM sw_police.structure_change_event
      WHERE idempotency_key='BP05-REPARENT-0001')<>1 THEN
    RAISE EXCEPTION 'structure change event provenance or idempotency record is incomplete';
  END IF;
  IF (SELECT count(*) FROM sw_police.reporting_relationship_termination
      WHERE idempotency_key LIKE 'BP05-REPARENT-0001:end:%')<>1 THEN
    RAISE EXCEPTION 'reparent did not append exactly one prior-link termination event';
  END IF;
END
$bp05$;
SELECT 'BP05 controlled structure-change acceptance passed' AS result;
ROLLBACK;
