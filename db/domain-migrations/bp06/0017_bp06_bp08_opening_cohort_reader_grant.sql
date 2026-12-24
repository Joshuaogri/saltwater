-- BP06-owned cohort membership reader contract for BP08 integrated acceptance.
-- BP08 receives SELECT only; personnel cohort provisioning remains BP06-owned.
BEGIN;
GRANT USAGE ON SCHEMA sw_police TO sw_police_owner;
GRANT SELECT ON sw_police.opening_personnel_cohort_member TO sw_police_owner;
COMMIT;
