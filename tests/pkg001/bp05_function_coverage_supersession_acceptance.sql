\set ON_ERROR_STOP on
BEGIN;
DO $bp05$
DECLARE
  v_prior sw_police.police_function_coverage%ROWTYPE;
  v_new_id text := 'SWPS-FC-TEST-SUPERSESSION';
  v_before integer;
  v_at integer;
  v_after integer;
  v_support_before bigint;
  v_support_after bigint;
BEGIN
  SELECT * INTO v_prior
  FROM sw_police.police_function_coverage
  WHERE function_code='LOCAL_POLICING' AND version_no=1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'baseline LOCAL_POLICING coverage missing';
  END IF;

  INSERT INTO sw_police.police_function_coverage(
    coverage_id,function_code,version_no,accountable_owner_component_id,
    operational_performer_component_id,supervisor_component_id,
    service_coverage,escalation_route,continuity_plan,effective_from_tick,source_ref
  ) VALUES (
    v_new_id,v_prior.function_code,v_prior.version_no+1,
    v_prior.accountable_owner_component_id,v_prior.operational_performer_component_id,
    v_prior.supervisor_component_id,v_prior.service_coverage,
    v_prior.escalation_route,v_prior.continuity_plan,10,'BP05:test-supersession'
  );

  INSERT INTO sw_police.police_function_coverage_supersession(
    prior_coverage_id,replacement_coverage_id,effective_tick,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_prior.coverage_id,v_new_id,10,'test:bp05','test:bp05',
    'Verify immutable function coverage version replacement','BP05:test-supersession'
  );

  SELECT version_no INTO v_before
  FROM sw_police.police_function_coverage_at_tick(9)
  WHERE function_code='LOCAL_POLICING';
  SELECT version_no INTO v_at
  FROM sw_police.police_function_coverage_at_tick(10)
  WHERE function_code='LOCAL_POLICING';
  SELECT version_no INTO v_after
  FROM sw_police.police_function_coverage_at_tick(11)
  WHERE function_code='LOCAL_POLICING';

  IF v_before<>1 OR v_at<>2 OR v_after<>2 THEN
    RAISE EXCEPTION 'coverage temporal resolution incorrect: before %, at %, after %',
      v_before,v_at,v_after;
  END IF;

  SELECT count(*) INTO v_support_before
  FROM sw_police.police_function_support_at_tick(9)
  WHERE function_code='LOCAL_POLICING';
  SELECT count(*) INTO v_support_after
  FROM sw_police.police_function_support_at_tick(10)
  WHERE function_code='LOCAL_POLICING';
  IF v_support_before=0 OR v_support_after<>0 THEN
    RAISE EXCEPTION 'support rows did not follow the selected immutable coverage version';
  END IF;

  IF has_table_privilege('sw_game_command',
       'sw_police.police_function_coverage_supersession','INSERT')
     OR has_table_privilege('sw_game_readonly',
       'sw_police.police_function_coverage_supersession','INSERT') THEN
    RAISE EXCEPTION 'supersession ledger exposes direct INSERT';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
       'sw_police.police_function_coverage_at_tick(bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'read-only temporal coverage resolver grant missing';
  END IF;
END
$bp05$;
ROLLBACK;
