-- BP33 owner migration 0012 (promoted from 0285_bp33_civilian_assignment_attributes.sql).
-- Proposal only: validate against the exact BP33 migration chain on disposable PostgreSQL.
-- Do not apply to production Neon without explicit approval.
BEGIN;

ALTER TABLE sw_hr.employment
  ADD COLUMN IF NOT EXISTS occupation_id text,
  ADD COLUMN IF NOT EXISTS specialisation text,
  ADD COLUMN IF NOT EXISTS career_level text,
  ADD COLUMN IF NOT EXISTS skill_ids text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS qualification_refs text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS schedule_template_id text,
  ADD COLUMN IF NOT EXISTS weekly_hours numeric(5,2);

DO $bp33_assignment_constraints$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_hr.employment'::regclass
      AND conname='employment_civilian_assignment_shape'
  ) THEN
    ALTER TABLE sw_hr.employment
      ADD CONSTRAINT employment_civilian_assignment_shape CHECK (
        occupation_id IS NULL OR (
          occupation_id ~ '^OCC-[A-Z]{3}-[0-9]{3}$'
          AND specialisation IS NOT NULL AND length(trim(specialisation)) BETWEEN 1 AND 120
          AND career_level IS NOT NULL
          AND career_level IN ('entry','junior','experienced','senior','lead')
          AND schedule_template_id IS NOT NULL
          AND schedule_template_id IN (
            'standard_day','early_shift','late_shift',
            'rotating_shift','part_time','flexible'
          )
          AND weekly_hours IS NOT NULL AND weekly_hours > 0 AND weekly_hours <= 80
        )
      );
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_hr.employment'::regclass
      AND conname='employment_civilian_assignment_arrays'
  ) THEN
    ALTER TABLE sw_hr.employment
      ADD CONSTRAINT employment_civilian_assignment_arrays CHECK (
        array_position(skill_ids, NULL) IS NULL
        AND array_position(qualification_refs, NULL) IS NULL
      );
  END IF;
END
$bp33_assignment_constraints$;

COMMENT ON COLUMN sw_hr.employment.occupation_id IS
  'BP33 occupation catalogue ID; catalogue definitions remain version-controlled in runtime.';
COMMENT ON COLUMN sw_hr.employment.schedule_template_id IS
  'Reusable BP33 work-pattern template; not a BP37 due-event schedule ID or employee roster.';
COMMENT ON COLUMN sw_hr.employment.weekly_hours IS
  'Contracted weekly hours; actual shift instances and conflicts require a future roster interface.';

COMMIT;
