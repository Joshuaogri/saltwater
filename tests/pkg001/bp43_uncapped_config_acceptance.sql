-- Disposable-only acceptance for SW_CORE migration 0029.
\set ON_ERROR_STOP on
DO $uncapped_config_acceptance$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_core' AND table_name='world_config'
      AND column_name='living_population_limit' AND is_nullable='YES'
  ) THEN
    RAISE EXCEPTION 'legacy living_population_limit column is not nullable';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_core.world_config WHERE living_population_limit IS NOT NULL) THEN
    RAISE EXCEPTION 'legacy living_population_limit retains an active value';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_core.world_config'::regclass
      AND contype='c'
      AND pg_get_constraintdef(oid) ILIKE '%living_population_limit%'
  ) THEN
    RAISE EXCEPTION 'legacy population admission ceiling constraint remains';
  END IF;
END
$uncapped_config_acceptance$;
SELECT 'SW_CORE uncapped population configuration acceptance passed' AS result;
