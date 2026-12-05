\\set ON_ERROR_STOP on
DO $bp08_coverage_shortfalls$
DECLARE v_def text;
BEGIN
 IF to_regprocedure('sw_police.roster_coverage_shortfalls_at_tick(bigint)') IS NULL THEN
   RAISE EXCEPTION 'BP08 roster coverage shortfall reader is missing';
 END IF;
 SELECT pg_get_functiondef('sw_police.roster_coverage_shortfalls_at_tick(bigint)'::regprocedure)
 INTO v_def;
 IF position('roster_slot_eligibility_at_tick' IN v_def)=0
 OR position('eligible_for_controlled_assignment_only' IN v_def)=0
 OR position('career_status' IN v_def)=0
 OR position('identity_binding' IN v_def)=0
 OR position('effective_from_tick<=shift.start_tick' IN v_def)=0
 OR position('effective_to_tick>=shift.end_tick' IN v_def)=0
 OR position('GREATEST' IN v_def)=0 THEN
   RAISE EXCEPTION 'BP08 coverage reader omits full-shift, NPC-only or eligibility checks';
 END IF;
 IF NOT has_function_privilege('sw_game_readonly',
      'sw_police.roster_coverage_shortfalls_at_tick(bigint)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
      'sw_police.roster_coverage_shortfalls_at_tick(bigint)','EXECUTE')
 OR EXISTS (
   SELECT 1 FROM pg_proc p
   CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
   WHERE p.oid='sw_police.roster_coverage_shortfalls_at_tick(bigint)'::regprocedure
     AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
 ) THEN
   RAISE EXCEPTION 'BP08 coverage reader grants are incorrect';
 END IF;
 -- Execute the reader against the fully migrated disposable schema.
 -- This catches missing relations/columns and invalid dependent function calls;
 -- an empty roster dataset is valid and must return zero rows.
 PERFORM * FROM sw_police.roster_coverage_shortfalls_at_tick(0);
 BEGIN
   PERFORM * FROM sw_police.roster_coverage_shortfalls_at_tick(-1);
   RAISE EXCEPTION 'negative coverage tick accepted';
 EXCEPTION WHEN raise_exception THEN
   IF SQLERRM<>'BP08 roster coverage reader requires a non-negative simulation tick' THEN RAISE; END IF;
 END;
END
$bp08_coverage_shortfalls$;
SELECT 'BP08 roster coverage shortfall reader acceptance passed' AS result;
