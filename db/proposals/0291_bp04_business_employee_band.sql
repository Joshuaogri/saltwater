-- BP04/BP33 canonical business employee-band field.
-- Disposable PostgreSQL acceptance only. Do not apply to production Neon
-- without explicit production-write approval and a measured upload plan.
BEGIN;

ALTER TABLE sw_property.business
  ADD COLUMN employee_band text;

ALTER TABLE sw_property.business
  ADD CONSTRAINT business_employee_band_check
  CHECK (
    employee_band IS NULL
    OR employee_band IN ('1-4','5-19','20-99','100-499')
  );

COMMENT ON COLUMN sw_property.business.employee_band IS
  'Canonical fictional workforce-size band from the BP04 business registry; a band is a minimum-demand proxy, not an exact headcount.';

COMMIT;
