DO $bp11$
DECLARE
  v_transition text;
  v_handover text;
  v_route text;
BEGIN
  IF to_regprocedure('sw_police.transition_unit_deployment(uuid,text,text,text,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP11 deployment transition writer missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_police' AND p.proname='transition_unit_deployment'
      AND p.prosecdef=false
  ) THEN RAISE EXCEPTION 'BP11 transition writer must not be SECURITY DEFINER'; END IF;

  SELECT pg_get_functiondef(
    'sw_police.transition_unit_deployment(uuid,text,text,text,text,text,text,text,bigint)'::regprocedure
  ) INTO v_transition;
  IF position('FOR UPDATE' IN v_transition)=0
     OR position('INSERT INTO sw_police.unit_deployment_event' IN v_transition)=0
     OR position('actual_end_tick' IN v_transition)=0
     OR position('p_resulting_status=''cancelled''' IN v_transition)=0
     OR position('p_expected_status IN (''issued'',''acknowledged'',''mobilising'',''active'')' IN v_transition)=0
     OR position('p_resulting_status=''reassigned''' IN v_transition)=0
     OR position('(p_expected_status=''issued'' AND p_resulting_status=''rejected'' AND p_event_kind=''rejected'')' IN v_transition)=0
     OR position('(p_expected_status=''acknowledged'' AND p_resulting_status=''rejected'' AND p_event_kind=''rejected'')' IN v_transition)=0
     OR position('''completed'',''cancelled'',''stood_down'',''rejected''' IN v_transition)=0
     OR position('WHEN ''rejected'' THEN ''UNIT_DEPLOYMENT_CHANGED''' IN v_transition)=0 THEN
    RAISE EXCEPTION 'BP11 dispatch lifecycle must durably record refusal from issued/acknowledged, close the rejected deployment, preserve append-only history, and support cancellation/reassignment before and after departure';
  END IF;

  IF to_regprocedure('sw_police.record_dispatch_reassignment_handover(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regclass('sw_police.dispatch_reassignment_handover') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_trigger t
       WHERE t.tgrelid='sw_police.dispatch_reassignment_handover'::regclass
         AND t.tgname='dispatch_reassignment_handover_append_only'
         AND NOT t.tgisinternal
     ) THEN
    RAISE EXCEPTION 'BP11 acknowledged replacement handover ledger or append-only guard missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.record_dispatch_reassignment_handover(uuid,uuid,text,text,text,text,bigint)'::regprocedure
  ) INTO v_handover;
  IF position('v_prior.status<>''reassigned''' IN v_handover)=0
     OR position('v_replacement.status<>''acknowledged''' IN v_handover)=0
     OR position('v_prior.task_ref IS DISTINCT FROM v_replacement.task_ref' IN v_handover)=0
     OR position('event_kind=''acknowledged''' IN v_handover)=0
     OR position('pg_advisory_xact_lock' IN v_handover)=0 THEN
    RAISE EXCEPTION 'BP11 handover must require a reassigned prior unit, acknowledged distinct replacement, same incident and concurrency-safe idempotency';
  END IF;

  IF to_regprocedure('sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)') IS NULL THEN
    RAISE EXCEPTION 'BP11 route reassessment writer missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)'::regprocedure
  ) INTO v_route;
  IF position('world_tick' IN v_route)=0
     OR position('route_leg_ticks' IN v_route)=0
     OR position('FOR UPDATE' IN v_route)=0
     OR position('idempotency_key' IN v_route)=0 THEN
    RAISE EXCEPTION 'BP11 route reassessment must be tick-bound, reconciled and concurrency-safe';
  END IF;
END
$bp11$;
SELECT 'BP11 dispatch lifecycle, reassignment handover and route reassessment acceptance passed' AS result;
completed','cancelled','stood_down','rejected'$needle$ IN v_transition)=0
     OR position('WHEN ''rejected'' THEN ''UNIT_DEPLOYMENT_CHANGED''' IN v_transition)=0 THEN
    RAISE EXCEPTION 'BP11 dispatch lifecycle must durably record refusal from issued/acknowledged, close the rejected deployment, preserve append-only history, and support cancellation/reassignment before and after departure';
  END IF;

  IF to_regprocedure('sw_police.record_dispatch_reassignment_handover(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regclass('sw_police.dispatch_reassignment_handover') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_trigger t
       WHERE t.tgrelid='sw_police.dispatch_reassignment_handover'::regclass
         AND t.tgname='dispatch_reassignment_handover_append_only'
         AND NOT t.tgisinternal
     ) THEN
    RAISE EXCEPTION 'BP11 acknowledged replacement handover ledger or append-only guard missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.record_dispatch_reassignment_handover(uuid,uuid,text,text,text,text,bigint)'::regprocedure
  ) INTO v_handover;
  IF position('v_prior.status<>''reassigned''' IN v_handover)=0
     OR position('v_replacement.status<>''acknowledged''' IN v_handover)=0
     OR position('v_prior.task_ref IS DISTINCT FROM v_replacement.task_ref' IN v_handover)=0
     OR position('event_kind=''acknowledged''' IN v_handover)=0
     OR position('pg_advisory_xact_lock' IN v_handover)=0 THEN
    RAISE EXCEPTION 'BP11 handover must require a reassigned prior unit, acknowledged distinct replacement, same incident and concurrency-safe idempotency';
  END IF;

  IF to_regprocedure('sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)') IS NULL THEN
    RAISE EXCEPTION 'BP11 route reassessment writer missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)'::regprocedure
  ) INTO v_route;
  IF position('world_tick' IN v_route)=0
     OR position('route_leg_ticks' IN v_route)=0
     OR position('FOR UPDATE' IN v_route)=0
     OR position('idempotency_key' IN v_route)=0 THEN
    RAISE EXCEPTION 'BP11 route reassessment must be tick-bound, reconciled and concurrency-safe';
  END IF;
END
$bp11$;
SELECT 'BP11 dispatch lifecycle, reassignment handover and route reassessment acceptance passed' AS result;
