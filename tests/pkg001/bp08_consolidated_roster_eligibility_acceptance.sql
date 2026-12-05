\set ON_ERROR_STOP on
DO $bp08_consolidated_eligibility$
DECLARE v_def text; v_leave_def text;
BEGIN
  IF to_regprocedure('sw_police.roster_slot_eligibility_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 consolidated roster eligibility reader missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.roster_slot_eligibility_at_tick(bigint)'::regprocedure)
    INTO v_def;
  FOREACH v_def SLICE 0 IN ARRAY ARRAY[v_def] LOOP
    NULL;
  END LOOP;
  IF position('roster_slot_npc_candidates_at_tick' in v_def)=0
     OR position('roster_slot_leave_coverage_at_tick' in v_def)=0
     OR position('roster_slot_work_rest_readiness_at_tick' in v_def)=0
     OR position('eligible_for_controlled_assignment_only' in v_def)=0
     OR position('leave_coverage_unavailable' in v_def)=0
     OR position('work_rest_evaluation_unavailable' in v_def)=0 THEN
    RAISE EXCEPTION 'BP08 consolidated eligibility does not fail closed across all required readers';
  END IF;
  SELECT pg_get_functiondef('sw_police.roster_slot_leave_coverage_at_tick(bigint)'::regprocedure)
    INTO v_leave_def;
  IF position('x.effective_tick<=p_tick' in v_leave_def)=0 THEN
    RAISE EXCEPTION 'BP08 leave coverage does not respect historical cancellation effective tick';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
       'sw_police.roster_slot_eligibility_at_tick(bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.roster_slot_eligibility_at_tick(bigint)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
       WHERE p.oid='sw_police.roster_slot_eligibility_at_tick(bigint)'::regprocedure
         AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP08 consolidated eligibility grants are incorrect';
  END IF;
  BEGIN
    PERFORM * FROM sw_police.roster_slot_eligibility_at_tick(-1);
    RAISE EXCEPTION 'negative eligibility tick accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 roster eligibility requires a non-negative simulation tick' THEN RAISE; END IF;
  END;
END
$bp08_consolidated_eligibility$;
SELECT 'BP08 consolidated roster eligibility acceptance passed' AS result;
