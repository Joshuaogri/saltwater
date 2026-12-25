-- BP07 exposes the read-only post-occupancy projection to the police schema owner
-- so BP08's integrated acceptance check can verify all unit-post vacancies.
BEGIN;
SET LOCAL ROLE sw_police_career_owner;
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)') IS NULL
     OR to_regrole('sw_police_owner') IS NULL THEN
    RAISE EXCEPTION 'BP07 post occupancy reader or BP08 schema owner is missing';
  END IF;
END
$preflight$;
GRANT EXECUTE ON FUNCTION sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)
  TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_function_privilege('sw_police_owner',
       'sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'BP07 did not grant BP08 read-only post occupancy execution';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
