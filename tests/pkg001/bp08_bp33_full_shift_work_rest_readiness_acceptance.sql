\set ON_ERROR_STOP on
DO $bp08_work_rest$
BEGIN
  IF to_regprocedure('sw_police.roster_slot_work_rest_readiness_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 full-shift work/rest readiness reader missing';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
      'sw_police.roster_slot_work_rest_readiness_at_tick(bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
      'sw_police.roster_slot_work_rest_readiness_at_tick(bigint)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
       WHERE p.oid='sw_police.roster_slot_work_rest_readiness_at_tick(bigint)'::regprocedure
         AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP08 work/rest reader grants are incorrect';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_police'
      AND p.proname='roster_slot_work_rest_readiness_at_tick'
      AND p.prosecdef
  ) THEN
    RAISE EXCEPTION 'BP08 work/rest reader must use controlled definer access for BP33 attendance evidence';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_hr.work_rest_policy_version
    WHERE lifecycle_state='approved'
      AND (approval_ref IS NULL OR approved_by_person_id IS NULL OR approved_tick IS NULL)
  ) THEN
    RAISE EXCEPTION 'Approved BP33 work/rest policy lacks approval provenance';
  END IF;
END
$bp08_work_rest$;

DO $bp08_work_rest_negative_tick$
BEGIN
  BEGIN
    PERFORM * FROM sw_police.roster_slot_work_rest_readiness_at_tick(-1);
    RAISE EXCEPTION 'negative tick was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='negative tick was accepted' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%non-negative simulation tick%' THEN RAISE; END IF;
  END;
END
$bp08_work_rest_negative_tick$;

SELECT 'BP08 BP33 full-shift work/rest readiness acceptance passed' AS result;
