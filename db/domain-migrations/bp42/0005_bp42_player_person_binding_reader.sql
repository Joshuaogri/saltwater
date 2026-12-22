-- BP42-owned, privacy-preserving player-character binding predicate for NPC eligibility.
-- Returns only a boolean; game command roles cannot read principal or session records.
BEGIN;

CREATE FUNCTION sw_auth.is_player_person_bound(p_person_id integer)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_auth
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM sw_auth.principal p
    WHERE p.person_id=p_person_id
      AND p.principal_kind='player'
  )
$function$;

REVOKE ALL ON FUNCTION sw_auth.is_player_person_bound(integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer)
  TO sw_game_command;

COMMENT ON FUNCTION sw_auth.is_player_person_bound(integer) IS
  'Returns only whether a person is permanently bound to a player principal; used to prevent NPC Director assignment of the player character.';

DO $verify$
BEGIN
  IF NOT to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NOT NULL
     OR NOT has_function_privilege('sw_game_command','sw_auth.is_player_person_bound(integer)','EXECUTE')
     OR has_function_privilege('sw_game_readonly','sw_auth.is_player_person_bound(integer)','EXECUTE')
     OR has_function_privilege('public','sw_auth.is_player_person_bound(integer)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_auth.principal','SELECT')
     OR has_table_privilege('sw_game_command','sw_auth.session','SELECT') THEN
    RAISE EXCEPTION 'BP42 player-person binding reader ACL or definition failed';
  END IF;
END
$verify$;

COMMIT;
