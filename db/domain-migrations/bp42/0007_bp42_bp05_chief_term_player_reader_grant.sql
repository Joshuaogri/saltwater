-- BP42/auth owner grants the player-binding reader to BP05's Chief-term writer.
BEGIN;
SET LOCAL ROLE sw_auth_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_owner') IS NULL
     OR to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NULL THEN
    RAISE EXCEPTION 'BP05 owner and canonical BP42 player-binding reader must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_auth TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer) TO sw_police_owner;
RESET ROLE;
COMMIT;
