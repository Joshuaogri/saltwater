\set ON_ERROR_STOP on
-- BP05 controlled structure-change writer acceptance.
-- Run after proposals 0023, 0041 and 0043 on disposable PostgreSQL.
DO $bp05$
DECLARE
  v_event_id bigint;
  v_replay_id bigint;
  v_rejected boolean;
  v_manifest jsonb:=jsonb_build_object(
    'open_cases_preserved',true,
    'assignments_preserved',true,
    'resources_preserved',true,
    'historical_records_preserved',true,
    'review_ref','BP05-TEST-IMPACT-REVIEW'
  );
BEGIN
  -- Rename is effective-dated; prior snapshots retain the former name.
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

  -- Suspension, reactivation and closure are effective-dated lifecycle
  -- operations for a component with no remaining posts or active children.
  SELECT sw_police.apply_organisation_component_change(
    'SWPS-UNIT-PERF','component_suspended',15,NULL,NULL,NULL,
    'npc:structure-test','BP30:TEST-AUTHORITY',
    'Disposable acceptance suspension',v_manifest,
    'BP05:TEST:SUSPEND','BP05-SUSPEND-0001'
  ) INTO v_event_id;
  IF (SELECT activation_status FROM sw_police.organisation_component_at_tick(14)
      WHERE component_id='SWPS-UNIT-PERF')<>'active'
     OR (SELECT activation_status FROM sw_police.organisation_component_at_tick(15)
      WHERE component_id='SWPS-UNIT-PERF')<>'suspended' THEN
    RAISE EXCEPTION 'component suspension did not preserve the prior state and apply at its effective tick';
  END IF;

  -- A suspended component can return to service under an active parent.
  SELECT sw_police.apply_organisation_component_change(
    'SWPS-UNIT-PERF','component_reactivated',20,NULL,NULL,NULL,
    'npc:structure-test','BP30:TEST-AUTHORITY',
    'Disposable acceptance reactivation',v_manifest,
    'BP05:TEST:REACTIVATE','BP05-REACTIVATE-0001'
  ) INTO v_event_id;
  IF (SELECT activation_status FROM sw_police.organisation_component_at_tick(19)
      WHERE component_id='SWPS-UNIT-PERF')<>'suspended'
     OR (SELECT activation_status FROM sw_police.organisation_component_at_tick(20)
      WHERE component_id='SWPS-UNIT-PERF')<>'active' THEN
    RAISE EXCEPTION 'component reactivation did not resolve at its effective tick';
  END IF;

  -- A leaf component with no posts, positions or critical function ownership
  -- can close; its historical identity and previous snapshots remain intact.
  SELECT sw_police.apply_organisation_component_change(
    'SWPS-UNIT-PERF','component_closed',25,NULL,NULL,NULL,
    'npc:structure-test','BP30:TEST-AUTHORITY',
    'Disposable acceptance closure',v_manifest,
    'BP05:TEST:CLOSE-SAFE','BP05-CLOSE-SAFE-01'
  ) INTO v_event_id;
  IF (SELECT activation_status FROM sw_police.organisation_component_at_tick(24)
      WHERE component_id='SWPS-UNIT-PERF')<>'active'
     OR (SELECT activation_status FROM sw_police.organisation_component_at_tick(25)
      WHERE component_id='SWPS-UNIT-PERF')<>'closed' THEN
    RAISE EXCEPTION 'component closure did not preserve history and apply at its effective tick';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.organisation_reporting_at_tick(25)
    WHERE from_component_id='SWPS-UNIT-PERF'
      AND relationship_type IN ('administrative','command')
  ) THEN
    RAISE EXCEPTION 'closed component retained an active organisational reporting link';
  END IF;

  -- Missing impact confirmations must prevent any structural write.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PERF','component_renamed',15,NULL,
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

  -- Closing a component that still owns authorised posts is blocked.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.apply_organisation_component_change(
      'SWPS-UNIT-PATROL','component_closed',15,NULL,NULL,NULL,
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
