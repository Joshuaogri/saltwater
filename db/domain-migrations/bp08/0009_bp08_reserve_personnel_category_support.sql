BEGIN;
SET LOCAL ROLE sw_police_owner;

-- Reserve officers are a distinct personnel/service category, not sworn-officer rows with a reserve allocation label.
ALTER TABLE sw_police.opening_personnel_allocation
  DROP CONSTRAINT IF EXISTS opening_personnel_allocation_personnel_category_check,
  DROP CONSTRAINT IF EXISTS opening_personnel_allocation_check1;

ALTER TABLE sw_police.opening_personnel_allocation
  ADD CONSTRAINT opening_personnel_allocation_personnel_category_check
    CHECK(personnel_category IN ('sworn_officer','reserve','civilian_employee')),
  ADD CONSTRAINT opening_personnel_allocation_category_role_check
    CHECK (
      (personnel_category='civilian_employee' AND allocation_role='unit_post' AND classification_code IS NOT NULL)
      OR
      (personnel_category='sworn_officer' AND allocation_role IN ('unit_post','progression_pool') AND classification_code IS NULL)
      OR
      (personnel_category='reserve' AND allocation_role='reserve' AND classification_code IS NULL)
    );

COMMENT ON CONSTRAINT opening_personnel_allocation_category_role_check
  ON sw_police.opening_personnel_allocation IS
  'Sworn officers, reserve personnel and civilian employees must retain distinct category/allocation-role combinations.';

COMMIT;
