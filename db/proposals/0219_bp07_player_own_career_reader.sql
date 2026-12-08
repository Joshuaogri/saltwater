-- BP07 player-facing read of the authenticated player's own career only.
-- Reuses BP06 identity binding and existing BP07/BP05 effective-tick readers.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.player_own_career(p_player_id uuid)
RETURNS TABLE(
  career_id uuid,
  career_stage text,
  career_status text,
  started_tick bigint,
  substantive_rank_code text,
  rank_effective_from_tick bigint,
  current_post_id text,
  current_position_id text,
  post_effective_from_tick bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_auth
AS $bp07$
DECLARE
  v_person_id integer;
  v_binding_count integer;
BEGIN
  IF p_player_id IS NULL THEN
    RAISE EXCEPTION 'player own-career read requires a player identity';
  END IF;

  SELECT count(*),min(binding.person_id)
    INTO v_binding_count,v_person_id
  FROM sw_player.identity_binding binding
  JOIN sw_auth.principal principal
    ON principal.principal_id=binding.principal_id
   AND principal.person_id=binding.person_id
  WHERE binding.player_id=p_player_id
    AND principal.principal_kind='player'
    AND principal.status='active';

  IF v_binding_count<>1 OR v_person_id IS NULL THEN
    RAISE EXCEPTION 'player has no unique active authenticated identity binding';
  END IF;

  RETURN QUERY
  SELECT career.career_id,career.career_stage,career.career_status,
         career.started_tick,rank.rank_code,rank.effective_from_tick,
         post.post_id,post.position_id,post.effective_from_tick
  FROM sw_police.career_episode career
  JOIN sw_police.personnel personnel
    ON personnel.personnel_id=career.personnel_id
   AND personnel.person_id=v_person_id
  LEFT JOIN sw_police.career_current_rank rank
    ON rank.career_id=career.career_id
  LEFT JOIN sw_police.career_current_post post
    ON post.career_id=career.career_id
  ORDER BY career.started_tick DESC,career.career_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.player_own_career(uuid)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.player_own_career(uuid)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.player_own_career(uuid) IS
  'Returns only career episode, current substantive rank and current authorised post for the person bound to the supplied active single-player identity. It exposes no other NPC career or confidential panel evidence.';

COMMIT;
