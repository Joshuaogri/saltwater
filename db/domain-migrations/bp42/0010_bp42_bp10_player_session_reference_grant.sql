BEGIN;
GRANT REFERENCES ON TABLE sw_auth.session TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_auth.active_session_person(uuid) TO sw_police_owner;

DO $bp42_bp10_consumer_grants$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_auth.session','REFERENCES')
     OR has_table_privilege('sw_police_owner','sw_auth.session','SELECT')
     OR has_table_privilege('sw_police_owner','sw_auth.principal','SELECT')
     OR NOT has_function_privilege('sw_police_owner','sw_auth.active_session_person(uuid)','EXECUTE')
     OR NOT has_function_privilege('sw_police_owner','sw_auth.is_player_person_bound(integer)','EXECUTE') THEN
    RAISE EXCEPTION 'BP42 BP10 player-session consumer grants are invalid';
  END IF;
END
$bp42_bp10_consumer_grants$;
COMMIT;
