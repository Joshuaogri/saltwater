-- BP05 Chief term-ledger schema contract.
BEGIN;

DO $test$
DECLARE
  v_count integer;
  v_definition text;
BEGIN
  IF to_regclass('sw_police.chief_term') IS NULL
     OR to_regclass('sw_police.chief_term_event') IS NULL
     OR to_regclass('sw_police.chief_term_at_tick') IS NULL THEN
    RAISE EXCEPTION 'Chief term ledger tables and current-tick view must exist';
  END IF;

  SELECT count(*) INTO v_count
  FROM pg_trigger
  WHERE tgrelid='sw_police.chief_term'::regclass
    AND NOT tgisinternal
    AND tgname IN ('chief_term_insert_guard','chief_term_immutable');
  IF v_count<>2 THEN
    RAISE EXCEPTION 'Chief term insert validation and immutability triggers are required';
  END IF;

  SELECT count(*) INTO v_count
  FROM pg_trigger
  WHERE tgrelid='sw_police.chief_term_event'::regclass
    AND NOT tgisinternal
    AND tgname IN ('chief_term_event_guard','chief_term_event_immutable');
  IF v_count<>2 THEN
    RAISE EXCEPTION 'Chief term event sequencing and append-only triggers are required';
  END IF;

  SELECT pg_get_viewdef('sw_police.chief_term_at_tick'::regclass,true)
  INTO v_definition;
  IF v_definition NOT ILIKE '%term_boundary_due%'
     OR v_definition NOT ILIKE '%world_tick%' THEN
    RAISE EXCEPTION 'Chief term status must be derived from the committed world tick';
  END IF;

  SELECT count(*) INTO v_count
  FROM information_schema.columns
  WHERE table_schema='sw_police' AND table_name='chief_term'
    AND column_name IN (
      'starts_at_tick','ends_at_tick_exclusive',
      'temporal_configuration_id','temporal_configuration_version',
      'position_appointment_id','source_event_id'
    );
  IF v_count<>6 THEN
    RAISE EXCEPTION 'Chief term must preserve exclusive boundaries, BP37 configuration and appointment provenance';
  END IF;

  SELECT count(*) INTO v_count
  FROM information_schema.columns
  WHERE table_schema='sw_police' AND table_name='chief_term_event'
    AND column_name IN ('event_kind','effective_tick','actor_ref','source_event_id','source_ref');
  IF v_count<>5 THEN
    RAISE EXCEPTION 'Chief term lifecycle must preserve attributable, effective-dated event provenance';
  END IF;

  IF has_table_privilege('sw_game_readonly','sw_police.chief_term','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.chief_term_event','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.chief_term','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.chief_term_event','INSERT') THEN
    RAISE EXCEPTION 'game roles must not bypass the controlled Chief term lifecycle writer';
  END IF;
END
$test$;

ROLLBACK;
