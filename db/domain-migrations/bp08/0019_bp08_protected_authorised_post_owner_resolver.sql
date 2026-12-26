BEGIN;
SET LOCAL ROLE sw_police_owner;
CREATE OR REPLACE FUNCTION sw_police.authorised_post_component_owner_at(
 p_post_id text,p_tick bigint
) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08_post_owner$
 SELECT COALESCE(
   (SELECT t.to_component_id
      FROM sw_police.authorised_post_component_transfer t
     WHERE t.post_id=p_post_id AND t.effective_tick<=p_tick
     ORDER BY t.effective_tick DESC,t.transfer_id DESC LIMIT 1),
   (SELECT p.component_id FROM sw_police.authorised_post p
     WHERE p.post_id=p_post_id)
 )
$bp08_post_owner$;
REVOKE ALL ON FUNCTION sw_police.authorised_post_component_owner_at(text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.authorised_post_component_owner_at(text,bigint)
 TO sw_game_command,sw_game_readonly;
COMMIT;
