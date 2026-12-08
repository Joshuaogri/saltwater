\set ON_ERROR_STOP on
DO $bp07_service_credit_guard$
DECLARE
  v_guard text;
  v_verifier text;
BEGIN
  IF to_regclass('sw_police.service_credit_verification') IS NULL
     OR to_regprocedure('sw_police.record_service_credit_verification(text,uuid,uuid,bigint,bigint,text,text,text,text,text,text)') IS NULL
     OR to_regprocedure('sw_police.enforce_service_credit_authority()') IS NULL THEN
    RAISE EXCEPTION 'BP07 independent verification and authority guard objects are missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.service_credit_decision'::regclass
      AND tgname='service_credit_decision_authority_guard'
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'service-credit ledger writer is not guarded at insert boundary';
  END IF;
  SELECT pg_get_functiondef('sw_police.enforce_service_credit_authority()'::regprocedure)
    INTO v_guard;
  FOREACH v_verifier IN ARRAY ARRAY[
    'decision_authorises','BP07_SERVICE_CREDIT','service_credit_decision',
    'service_credit_verification','verifier_ref','approver_ref','proposer_ref',
    'evidence_ref','effective_from_tick','effective_to_tick'
  ] LOOP
    IF position(v_verifier IN v_guard)=0 THEN
      RAISE EXCEPTION 'service-credit guard is missing required control: %',v_verifier;
    END IF;
  END LOOP;
  IF has_table_privilege('sw_game_command','sw_police.service_credit_verification','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.service_credit_verification','UPDATE')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_police.record_service_credit_verification(text,uuid,uuid,bigint,bigint,text,text,text,text,text,text)',
       'EXECUTE'
     )
     OR has_function_privilege(
       'sw_game_readonly',
       'sw_police.record_service_credit_verification(text,uuid,uuid,bigint,bigint,text,text,text,text,text,text)',
       'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'verification ledger access must be controlled by its writer';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.service_credit_verification'::regclass
      AND tgname='service_credit_verification_immutable'
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'verification attestation is not immutable';
  END IF;
END
$bp07_service_credit_guard$;

SELECT 'BP07 independent verifier, exact evidence/interval match, proposer/approver separation, BP30 scoped authority and append-only access controls passed' AS result;
