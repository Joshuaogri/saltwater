-- BP05 Chief-term full-stack disposable acceptance contract.
BEGIN;
DO $test$
DECLARE
  v_function oid;
  v_definition text;
  v_count integer;
BEGIN
  IF to_regclass('sw_police.chief_term') IS NULL
     OR to_regclass('sw_police.chief_term_event') IS NULL
     OR to_regclass('sw_police.chief_term_at_tick') IS NULL THEN
    RAISE EXCEPTION 'Chief term authoritative records are missing';
  END IF;

  SELECT count(*) INTO v_count FROM pg_trigger
  WHERE tgrelid='sw_police.chief_term'::regclass AND NOT tgisinternal
    AND tgname IN ('chief_term_insert_guard','chief_term_immutable');
  IF v_count<>2 THEN RAISE EXCEPTION 'Chief term validation and immutability triggers missing'; END IF;

  SELECT pg_get_functiondef('sw_police.guard_chief_term_insert()'::regprocedure) INTO v_definition;
  IF v_definition NOT ILIKE '%two-term maximum%'
     OR v_definition NOT ILIKE '%sw_runtime.anniversary_tick%'
     OR v_definition NOT ILIKE '%exactly five configured calendar years%'
     OR v_definition NOT ILIKE '%renewal_accepted%'
     OR v_definition NOT ILIKE '%v_prior.term_number<>1%' THEN
    RAISE EXCEPTION 'Chief term guard must enforce one renewal maximum and require accepted renewal';
  END IF;

  SELECT count(*) INTO v_count FROM pg_trigger
  WHERE tgrelid='sw_police.chief_term_event'::regclass AND NOT tgisinternal
    AND tgname IN ('chief_term_event_guard','chief_term_event_immutable');
  IF v_count<>2 THEN RAISE EXCEPTION 'Lifecycle sequencing and append-only triggers missing'; END IF;

  v_function:=to_regprocedure(
    'sw_police.respond_to_player_chief_renewal(uuid,uuid,text,text,text,text)'
  );
  IF v_function IS NULL THEN RAISE EXCEPTION 'Session-bound player renewal writer missing'; END IF;
  SELECT pg_get_functiondef(v_function) INTO v_definition;
  IF v_definition NOT ILIKE '%sw_auth.active_session_person%'
     OR v_definition NOT ILIKE '%sw_auth.matching_permission_grants%'
     OR v_definition ILIKE '%FROM sw_auth.session%'
     OR v_definition NOT ILIKE '%police.chief.renewal.respond%'
     OR v_definition ILIKE '%sw_player.identity_binding%' THEN
    RAISE EXCEPTION 'Player renewal must bind to the authenticated active character and scoped BP42 permission';
  END IF;

  v_function:=to_regprocedure('sw_auth.active_session_person(uuid)');
  IF v_function IS NULL THEN RAISE EXCEPTION 'BP42 active-session character reader missing'; END IF;
  SELECT pg_get_functiondef(v_function) INTO v_definition;
  IF v_definition NOT ILIKE '%active_person_id%'
     OR v_definition NOT ILIKE '%revoked_at%'
     OR v_definition NOT ILIKE '%expires_at%'
     OR v_definition NOT ILIKE '%status%' THEN
    RAISE EXCEPTION 'BP42 active-session reader must verify session lifecycle and return active character identity';
  END IF;

  v_function:=to_regprocedure(
    'sw_police.record_chief_term_event(uuid,text,text,text,text,text)'
  );
  IF v_function IS NULL THEN RAISE EXCEPTION 'Trusted lifecycle system writer missing'; END IF;
  SELECT pg_get_functiondef(v_function) INTO v_definition;
  IF v_definition NOT ILIKE '%FOR UPDATE%'
     OR v_definition NOT ILIKE '%SW-BP05:CHIEF-TERM:%'
     OR v_definition NOT ILIKE '%CHIEF_TERM_LIFECYCLE_RECORDED%'
     OR v_definition NOT ILIKE '%SWPS:BP05:CHIEF-TERM-SCHEDULER%' THEN
    RAISE EXCEPTION 'System writer must lock runtime, emit canonical events and enforce source provenance';
  END IF;
  IF has_function_privilege('sw_game_command',v_function,'EXECUTE')
     OR NOT has_function_privilege('sw_runtime_owner',v_function,'EXECUTE') THEN
    RAISE EXCEPTION 'Trusted system writer must be runtime-owner-only, not player-command callable';
  END IF;

  IF NOT has_function_privilege('sw_police_owner','sw_runtime.world_date_at_tick(bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_police_owner','sw_runtime.anniversary_tick(bigint,integer)','EXECUTE')
     OR NOT has_schema_privilege('sw_police_owner','sw_auth','USAGE')
     OR NOT has_function_privilege('sw_police_owner','sw_auth.active_session_person(uuid)','EXECUTE')
     OR has_table_privilege('sw_police_owner','sw_auth.session','SELECT')
     OR has_table_privilege('sw_police_owner','sw_auth.principal','SELECT')
     OR NOT has_function_privilege(
       'sw_police_owner',
       'sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)',
       'EXECUTE'
     )
     OR has_table_privilege('sw_police_owner','sw_auth.permission_grant','SELECT') THEN
    RAISE EXCEPTION 'BP42 must grant the BP05 owner only scoped-reader access, not grant-catalogue access';
  END IF;

  IF NOT has_schema_privilege('sw_police_owner','sw_core','USAGE')
     OR NOT has_table_privilege('sw_police_owner','sw_core.event_type','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_core.simulation_event','INSERT')
     OR NOT has_column_privilege('sw_police_owner','sw_core.simulation_event','event_id','SELECT')
     OR NOT has_column_privilege('sw_police_owner','sw_core.simulation_event','idempotency_key','SELECT')
     OR NOT has_column_privilege('sw_police_owner','sw_core.simulation_event','event_id','REFERENCES')
     OR NOT has_sequence_privilege('sw_police_owner',pg_get_serial_sequence('sw_core.simulation_event','event_id'),'USAGE')
     OR NOT EXISTS (
       SELECT 1 FROM pg_constraint
       WHERE conrelid='sw_police.chief_term'::regclass
         AND conname='chief_term_source_event_fk'
         AND contype='f' AND confrelid='sw_core.simulation_event'::regclass
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_constraint
       WHERE conrelid='sw_police.chief_term_event'::regclass
         AND conname='chief_term_event_source_event_fk'
         AND contype='f' AND confrelid='sw_core.simulation_event'::regclass
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_core.event_type
       WHERE event_code='CHIEF_TERM_LIFECYCLE_RECORDED'
     ) THEN
    RAISE EXCEPTION 'BP35 must provide the narrow canonical event writer and source FK';
  END IF;

  IF has_table_privilege('sw_game_command','sw_police.chief_term','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.chief_term_event','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.chief_term','INSERT') THEN
    RAISE EXCEPTION 'Game roles must not bypass controlled term writers';
  END IF;
END
$test$;
ROLLBACK;
