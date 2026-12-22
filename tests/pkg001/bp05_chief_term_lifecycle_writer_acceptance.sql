-- BP05 controlled Chief term lifecycle writer contract.
BEGIN;

DO $test$
DECLARE
  v_function oid;
  v_definition text;
BEGIN
  v_function := to_regprocedure(
    'sw_police.record_chief_term_event(uuid,text,text,text,text,text)'
  );
  IF v_function IS NULL THEN
    RAISE EXCEPTION 'controlled Chief term lifecycle writer is missing';
  END IF;

  SELECT pg_get_functiondef(v_function) INTO v_definition;
  IF v_definition NOT ILIKE '%FOR UPDATE%'
     OR v_definition NOT ILIKE '%CHIEF_TERM_LIFECYCLE_RECORDED%'
     OR v_definition NOT ILIKE '%SW-BP05:CHIEF-TERM:%'
     OR v_definition NOT ILIKE '%sw_auth.principal%'
     OR v_definition NOT ILIKE '%sw_player.identity_binding%'
     OR v_definition NOT ILIKE '%incumbent player character or unbound NPC%' THEN
    RAISE EXCEPTION 'Chief term lifecycle writer must lock runtime, emit a canonical event, enforce idempotency and bind renewal decisions to the incumbent identity';
  END IF;

  IF NOT has_function_privilege(
       'sw_game_command',
       'sw_police.record_chief_term_event(uuid,text,text,text,text,text)',
       'EXECUTE'
     )
     OR EXISTS (
       SELECT 1
       FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(
         COALESCE(p.proacl,acldefault('f',p.proowner))
       ) acl
       WHERE p.oid=v_function
         AND acl.grantee=0
         AND acl.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'Chief term lifecycle writer must be command-role-only';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_core.event_type
    WHERE event_code='CHIEF_TERM_LIFECYCLE_RECORDED'
  ) THEN
    RAISE EXCEPTION 'Chief term lifecycle event type is missing';
  END IF;
END
$test$;

ROLLBACK;
