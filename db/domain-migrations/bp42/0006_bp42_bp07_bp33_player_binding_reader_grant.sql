-- BP42/auth owner grants the canonical player-binding reader to BP07 and BP33 owners.
BEGIN;
SET LOCAL ROLE sw_auth_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_hr_owner') IS NULL
     OR to_regrole('sw_police_career_owner') IS NULL
     OR to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NULL THEN
    RAISE EXCEPTION 'BP07/BP33 owner roles and canonical BP42 player-binding reader must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_auth TO sw_hr_owner,sw_police_career_owner;
GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer)
  TO sw_hr_owner,sw_police_career_owner;
RESET ROLE;
COMMIT;
