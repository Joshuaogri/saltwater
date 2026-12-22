-- BP03-owned read/reference grant for the BP33 employment owner.
BEGIN;
SET LOCAL ROLE sw_people_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_hr_owner') IS NULL OR to_regclass('sw_people.person') IS NULL THEN
    RAISE EXCEPTION 'BP33 owner role and canonical BP03 person relation must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_people TO sw_hr_owner;
GRANT SELECT,REFERENCES ON TABLE sw_people.person TO sw_hr_owner;
RESET ROLE;
COMMIT;
