-- BP05 incumbent review and NPC intention evidence-ledger contract.
BEGIN;
DO $test$
DECLARE
  v_review_guard text;
  v_intention_guard text;
BEGIN
  IF to_regclass('sw_police.chief_term_review') IS NULL
     OR to_regclass('sw_police.chief_term_review_dimension') IS NULL
     OR to_regclass('sw_police.npc_career_intention') IS NULL THEN
    RAISE EXCEPTION 'BP05 incumbent review and NPC intention ledgers are missing';
  END IF;

  IF (SELECT count(*) FROM pg_constraint
      WHERE conrelid='sw_police.chief_term_review_dimension'::regclass
        AND contype='c')<2 THEN
    RAISE EXCEPTION 'review dimensions must constrain the six supported dimensions and categorical assessments';
  END IF;

  SELECT pg_get_functiondef('sw_police.guard_chief_term_review()'::regprocedure)
    INTO v_review_guard;
  IF v_review_guard NOT ILIKE '%v_term.personnel_id<>NEW.personnel_id%'
     OR v_review_guard NOT ILIKE '%ends_at_tick_exclusive%' THEN
    RAISE EXCEPTION 'review must be tied to the actual incumbent and term interval';
  END IF;

  SELECT pg_get_functiondef('sw_police.guard_npc_career_intention()'::regprocedure)
    INTO v_intention_guard;
  IF v_intention_guard NOT ILIKE '%sw_player.identity_binding%'
     OR v_intention_guard NOT ILIKE '%int8range%'
     OR v_intention_guard NOT ILIKE '%FOR UPDATE%' THEN
    RAISE EXCEPTION 'NPC intention must exclude player-bound personnel and prevent concurrent overlapping intervals';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_police.chief_term_review_dimension'::regclass
      AND pg_get_constraintdef(oid) ILIKE '%integrity_conduct%'
      AND pg_get_constraintdef(oid) ILIKE '%insufficient_evidence%'
      AND pg_get_constraintdef(oid) ILIKE '%not_applicable%'
  ) THEN
    RAISE EXCEPTION 'integrity/conduct assessment must remain unscored until authoritative BP31 findings exist';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.chief_term_review'::regclass
      AND tgname='chief_term_review_immutable' AND NOT tgisinternal
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.chief_term_review_dimension'::regclass
      AND tgname='chief_term_review_dimension_immutable' AND NOT tgisinternal
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.npc_career_intention'::regclass
      AND tgname='npc_career_intention_immutable' AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'all evidence ledgers must reject update/delete';
  END IF;

  IF has_table_privilege('sw_game_command','sw_police.chief_term_review','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.npc_career_intention','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.chief_term_review','SELECT') THEN
    RAISE EXCEPTION 'direct evidence-ledger writes and raw readonly access must remain restricted';
  END IF;

  IF NOT has_table_privilege('sw_game_command','sw_police.chief_term_review_completeness','SELECT')
     OR NOT has_table_privilege('sw_game_command','sw_police.npc_career_intention_current','SELECT') THEN
    RAISE EXCEPTION 'command role must be able to read the safe review and intention projections';
  END IF;
END
$test$;
ROLLBACK;
