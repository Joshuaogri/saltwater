-- Disposable acceptance for the canonical BP04 business employee-band field.
BEGIN;
DO $accept$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_property' AND table_name='business'
      AND column_name='employee_band' AND data_type='text'
  ) THEN
    RAISE EXCEPTION 'BP04 business.employee_band is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_property.business'::regclass
      AND conname='business_employee_band_check'
  ) THEN
    RAISE EXCEPTION 'BP04 employee-band domain constraint is missing';
  END IF;
END
$accept$;

INSERT INTO sw_property.business
  (business_id,display_name,sector,status,source_dataset,employee_band)
VALUES
  ('SWBIZ-TEST-BAND','Test Band Employer','retail_trade','active','bp33-test','5-19');

DO $invalid$
BEGIN
  BEGIN
    UPDATE sw_property.business SET employee_band='7-12'
    WHERE business_id='SWBIZ-TEST-BAND';
    RAISE EXCEPTION 'invalid employee band was unexpectedly accepted';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;
END
$invalid$;

ROLLBACK;
