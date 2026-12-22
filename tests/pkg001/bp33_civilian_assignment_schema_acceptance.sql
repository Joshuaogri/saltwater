-- BP33 civilian assignment extension schema acceptance.
-- Runs only against the disposable PostgreSQL database in database-validation.yml.
DO $bp33_civilian_assignment_acceptance$
DECLARE
  v_missing text[];
  v_bad_constraint_count integer;
BEGIN
  SELECT array_agg(required.column_name)
    INTO v_missing
  FROM (VALUES
    ('occupation_id'),('specialisation'),('career_level'),('skill_ids'),
    ('qualification_refs'),('schedule_template_id'),('weekly_hours')
  ) AS required(column_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns c
    WHERE c.table_schema='sw_hr' AND c.table_name='employment'
      AND c.column_name=required.column_name
  );
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'BP33 civilian assignment columns missing: %',v_missing;
  END IF;

  SELECT count(*) INTO v_bad_constraint_count
  FROM pg_constraint
  WHERE conrelid='sw_hr.employment'::regclass
    AND conname IN ('employment_civilian_assignment_shape','employment_civilian_assignment_arrays')
    AND contype='c';
  IF v_bad_constraint_count<>2 THEN
    RAISE EXCEPTION 'Expected both BP33 civilian assignment constraints; found %',v_bad_constraint_count;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_hr.employment
    WHERE occupation_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Proposal unexpectedly assigned occupations to existing employment rows';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_hr' AND table_name='employment'
      AND column_name='skill_ids' AND column_default LIKE '%{}%'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_hr' AND table_name='employment'
      AND column_name='qualification_refs' AND column_default LIKE '%{}%'
  ) THEN
    RAISE EXCEPTION 'Existing employment rows must receive empty reference arrays, not invented data';
  END IF;
END
$bp33_civilian_assignment_acceptance$;

SELECT 'PASS: BP33 civilian assignment attributes exist; existing employment records were not populated' AS result;
