\set ON_ERROR_STOP on
DO $bp08_leave_coverage$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('sw_police.roster_slot_leave_coverage_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 full-shift leave coverage reader missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.roster_slot_leave_coverage_at_tick(bigint)'::regprocedure)
    INTO v_def;
  IF position('sw_hr.leave_decision' in v_def)=0
     OR position('sw_hr.leave_cancellation_event' in v_def)=0
     OR position('approved_leave_overlaps_shift' in v_def)=0
     OR position('employment_episode_does_not_cover_full_shift' in v_def)=0
     OR position('d.effective_from_tick<c.end_tick' in v_def)=0 THEN
    RAISE EXCEPTION 'BP08 leave coverage does not evaluate full interval and cancellation history';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
       'sw_police.roster_slot_leave_coverage_at_tick(bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.roster_slot_leave_coverage_at_tick(bigint)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
       WHERE p.oid='sw_police.roster_slot_leave_coverage_at_tick(bigint)'::regprocedure
         AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP08 leave coverage reader grants are incorrect';
  END IF;
  BEGIN
    PERFORM * FROM sw_police.roster_slot_leave_coverage_at_tick(-1);
    RAISE EXCEPTION 'negative leave coverage tick accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 leave coverage requires a non-negative simulation tick' THEN RAISE; END IF;
  END;
END
$bp08_leave_coverage$;
SELECT 'BP08 full-shift leave coverage acceptance passed' AS result;
