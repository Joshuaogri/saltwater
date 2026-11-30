-- BP05 controlled evidence writers and deterministic NPC policy contract.
BEGIN;
DO $test$
DECLARE
  v_review text;
  v_intention text;
  v_policy text;
  v_guard text;
BEGIN
  IF to_regprocedure('sw_police.record_chief_term_review(uuid,text,text,jsonb)') IS NULL
     OR to_regprocedure('sw_police.record_npc_chief_career_intention(uuid,text,bigint,bigint,text,text)') IS NULL
     OR to_regprocedure('sw_police.evaluate_npc_chief_renewal(uuid)') IS NULL
     OR to_regclass('sw_police.npc_chief_renewal_decision') IS NULL THEN
    RAISE EXCEPTION 'BP05 controlled evidence writers and NPC decision ledger are missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.record_chief_term_review(uuid,text,text,jsonb)'::regprocedure) INTO v_review;
  SELECT pg_get_functiondef('sw_police.record_npc_chief_career_intention(uuid,text,bigint,bigint,text,text)'::regprocedure) INTO v_intention;
  SELECT pg_get_functiondef('sw_police.evaluate_npc_chief_renewal(uuid)'::regprocedure) INTO v_policy;
  SELECT pg_get_functiondef('sw_police.guard_npc_career_intention()'::regprocedure) INTO v_guard;
  IF v_review NOT ILIKE '%SECURITY DEFINER%' OR v_review NOT ILIKE '%six valid%'
     OR v_review NOT ILIKE '%integrity_conduct%' OR v_review NOT ILIKE '%evidence_event_id%' THEN
    RAISE EXCEPTION 'incumbent review writer must validate six evidence-backed dimensions and defer integrity scoring';
  END IF;
  IF v_intention NOT ILIKE '%sw_player.identity_binding%'
     OR v_intention NOT ILIKE '%FOR UPDATE%' OR v_guard NOT ILIKE '%int8range%' THEN
    RAISE EXCEPTION 'NPC intention writer must exclude player-bound personnel and reject concurrent overlapping records';
  END IF;
  IF v_policy NOT ILIKE '%willing_to_continue%' OR v_policy NOT ILIKE '%needs_improvement%'
     OR v_policy NOT ILIKE '%npc_career_intention_current%'
     OR v_policy NOT ILIKE '%renewal_accepted%' OR v_policy NOT ILIKE '%renewal_rejected%'
     OR v_policy NOT ILIKE '%player-bound incumbent%' THEN
    RAISE EXCEPTION 'NPC policy must be deterministic, evidence-based and exclude player incumbents';
  END IF;
  IF NOT has_function_privilege('sw_game_command','sw_police.record_chief_term_review(uuid,text,text,jsonb)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command','sw_police.record_npc_chief_career_intention(uuid,text,bigint,bigint,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command','sw_police.evaluate_npc_chief_renewal(uuid)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) acl
       WHERE p.oid='sw_police.evaluate_npc_chief_renewal(uuid)'::regprocedure
         AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP05 evidence and policy functions must be command-role-only';
  END IF;
END
$test$;
ROLLBACK;
