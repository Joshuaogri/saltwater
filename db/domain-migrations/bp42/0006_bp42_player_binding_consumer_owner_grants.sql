-- BP42 provider-owned grants for BP08 and BP33 player-binding checks.
-- Consumers receive only a boolean predicate, never principal/session table access.
BEGIN;
SET LOCAL ROLE sw_auth_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_owner') IS NULL OR to_regrole('sw_hr_owner') IS NULL
     OR to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NULL THEN
    RAISE EXCEPTION 'BP08/BP33 consumer roles or BP42 player-binding reader are absent';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_auth TO sw_police_owner,sw_hr_owner;
GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer) TO sw_police_owner,sw_hr_owner;
DO $verify$
BEGIN
  IF NOT has_function_privilege('sw_police_owner','sw_auth.is_player_person_bound(integer)','EXECUTE')
     OR NOT has_function_privilege('sw_hr_owner','sw_auth.is_player_person_bound(integer)','EXECUTE')
     OR has_table_privilege('sw_police_owner','sw_auth.principal','SELECT')
     OR has_table_privilege('sw_police_owner','sw_auth.session','SELECT')
     OR has_table_privilege('sw_hr_owner','sw_auth.principal','SELECT')
     OR has_table_privilege('sw_hr_owner','sw_auth.session','SELECT') THEN
    RAISE EXCEPTION 'BP42 consumer grants exceed the boolean-only player-binding contract';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
