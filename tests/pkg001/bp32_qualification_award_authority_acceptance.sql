\set ON_ERROR_STOP on
BEGIN;
DO $bp32_award_gate$
BEGIN
  IF EXISTS(SELECT 1 FROM sw_training.qualification_award_authority) THEN
    RAISE EXCEPTION 'BP32 must not seed an unapproved qualification award';
  END IF;

  IF has_table_privilege('sw_game_command',
       'sw_training.qualification_award_authority','INSERT')
     OR has_table_privilege('sw_game_readonly',
       'sw_training.qualification_award_authority','SELECT') THEN
    RAISE EXCEPTION 'BP32 award-authority ledger exposes unintended game-role privileges';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.personnel_qualification_reference'::regclass
      AND tgname='personnel_qualification_requires_bp32_award'
      AND NOT tgisinternal AND tgenabled<>'D'
  ) THEN
    RAISE EXCEPTION 'BP06 verified qualification guard is missing or disabled';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_training.qualification_award_authority
    WHERE qualification_ref='SWPS-QUAL-INVESTIGATIVE-PRACTICE'
  ) THEN
    RAISE EXCEPTION 'unapproved Investigator qualification was seeded as an award';
  END IF;
END
$bp32_award_gate$;
ROLLBACK;
SELECT 'BP32 qualification award authority gate acceptance passed' AS result;
