\set ON_ERROR_STOP on
DO $bp08_roster_foundation$
DECLARE
  v_constraints integer;
BEGIN
  IF to_regclass('sw_police.duty_roster_plan') IS NULL
     OR to_regclass('sw_police.duty_shift_instance') IS NULL
     OR to_regclass('sw_police.duty_roster_coverage_slot') IS NULL THEN
    RAISE EXCEPTION 'BP08 roster planning tables are missing';
  END IF;
  SELECT count(*) INTO v_constraints
  FROM pg_constraint
  WHERE conrelid IN (
    'sw_police.duty_roster_plan'::regclass,
    'sw_police.duty_shift_instance'::regclass,
    'sw_police.duty_roster_coverage_slot'::regclass
  ) AND contype IN ('c','f','u','p');
  IF v_constraints<15 THEN
    RAISE EXCEPTION 'BP08 roster planning constraints are incomplete: %',v_constraints;
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.duty_roster_plan','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.duty_roster_plan','INSERT') THEN
    RAISE EXCEPTION 'BP08 roster foundation must not expose direct table writes';
  END IF;
END
$bp08_roster_foundation$;
SELECT 'BP08 roster planning foundation acceptance passed' AS result;
