-- BP42/auth owner grants the canonical player-binding reader to the BP07 career owner.
BEGIN;
SET LOCAL ROLE sw_auth_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_career_owner') IS NULL
     OR to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NULL THEN
    RAISE EXCEPTION 'BP07 career owner and canonical BP42 player-binding reader must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_auth TO sw_police_career_owner;
GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer) TO sw_police_career_owner;
DO $verify$
BEGIN
  IF NOT has_function_privilege('sw_police_career_owner','sw_auth.is_player_person_bound(integer)','EXECUTE')
     OR has_table_privilege('sw_police_career_owner','sw_auth.principal','SELECT')
     OR has_table_privilege('sw_police_career_owner','sw_auth.session','SELECT') THEN
    RAISE EXCEPTION 'BP07 career owner must receive only the boolean player-binding reader';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
