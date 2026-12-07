\set ON_ERROR_STOP on
DO $bp11$
DECLARE v_definition text;
BEGIN
  IF to_regprocedure('sw_police.transition_unit_deployment(uuid,text,text,text,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP11 deployment transition writer missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.transition_unit_deployment(uuid,text,text,text,text,text,text,text,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('unit_status_event' IN v_definition)=0
     OR position('committed' IN v_definition)=0
     OR position('deployed' IN v_definition)=0
     OR position('unit_deployment_member' IN v_definition)=0
     OR position('released_tick' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 transition writer must synchronise unit status and release assigned crew at terminal states';
  END IF;
  IF position('bool_or(d.status IN (''mobilising'',''active'',''paused''))' IN v_definition)=0
     OR position('unit_profile' IN v_definition)=0
     OR position('FOR UPDATE' IN v_definition)=0
     OR position('prior_unit_status IN (''available'',''committed'',''deployed'')' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 lifecycle must serialise per unit, recompute outstanding commitments and preserve independent unit states';
  END IF;
  IF position('status IN' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 deployment commitment reconciliation must use canonical deployment status';
  END IF;
  IF position('prior_unit_location' IN v_definition)=0
     OR position('ORDER BY effective_tick DESC,unit_status_event_id DESC' IN v_definition)=0
     OR position('p_reason,prior_unit_location,p_source_ref' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 cancel/reassign/stand-down must preserve last recorded unit location and must not substitute the incident destination';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_police' AND p.proname='transition_unit_deployment'
      AND p.prosecdef
  ) THEN RAISE EXCEPTION 'BP11 transition writer must remain invoker-scoped'; END IF;
END
$bp11$;
SELECT 'BP11 deployment/unit state synchronisation acceptance passed' AS result;
