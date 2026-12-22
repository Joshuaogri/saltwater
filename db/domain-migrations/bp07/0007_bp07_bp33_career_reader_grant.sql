-- BP07-owned read-only career history contract for BP33 employment materialisation.
BEGIN;
SET LOCAL ROLE sw_police_career_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_hr_owner') IS NULL
     OR to_regclass('sw_police.career_episode') IS NULL
     OR to_regclass('sw_police.career_post_appointment') IS NULL THEN
    RAISE EXCEPTION 'BP33 HR owner role and canonical BP07 career relations must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_police TO sw_hr_owner;
GRANT SELECT ON TABLE sw_police.career_episode,sw_police.career_post_appointment
  TO sw_hr_owner;
RESET ROLE;
COMMIT;
