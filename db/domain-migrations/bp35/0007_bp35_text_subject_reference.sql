-- BP35 adds a stable text subject reference alongside the legacy numeric subject ID.
-- BP15 case IDs are canonical text identifiers and must not be coerced into numeric IDs.
BEGIN;

ALTER TABLE sw_core.simulation_event
  ADD COLUMN subject_ref text
  CHECK (subject_ref IS NULL OR length(btrim(subject_ref)) BETWEEN 1 AND 200);

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_core' AND table_name='simulation_event'
      AND column_name='subject_ref' AND data_type='text'
  ) THEN
    RAISE EXCEPTION 'BP35 simulation event text subject reference was not installed';
  END IF;
END
$verify$;

COMMIT;
