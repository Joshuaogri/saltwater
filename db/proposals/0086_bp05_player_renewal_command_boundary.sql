-- BP42-scoped player-facing Chief renewal read and decision boundary.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.player_chief_renewal_offer(p_player_id uuid)
RETURNS TABLE(term_id uuid,due_tick bigint,offer_reason text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_auth,sw_runtime
AS $bp05$
  SELECT t.term_id,e.effective_tick,e.reason
  FROM sw_police.chief_term t
  JOIN sw_police.personnel incumbent ON incumbent.personnel_id=t.personnel_id
  JOIN sw_player.identity_binding binding
    ON binding.person_id=incumbent.person_id AND binding.player_id=p_player_id
  JOIN sw_auth.principal principal
    ON principal.principal_id=binding.principal_id
   AND principal.person_id=binding.person_id
   AND principal.principal_kind='player' AND principal.status='active'
  JOIN sw_police.chief_term_event e
    ON e.term_id=t.term_id AND e.event_kind='renewal_offered'
  CROSS JOIN sw_runtime.state runtime
  WHERE p_player_id IS NOT NULL
    AND runtime.singleton=1 AND runtime.state=2 AND runtime.player_present
    AND runtime.world_tick=e.effective_tick
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.chief_term_event decision
      WHERE decision.term_id=t.term_id
        AND decision.event_kind IN (
          'renewal_accepted','renewal_rejected',
          'term_ended_retirement','term_ended_terminal'
        )
    )
  ORDER BY e.effective_tick DESC,e.chief_term_event_id DESC
$bp05$;

CREATE OR REPLACE FUNCTION sw_police.respond_to_player_chief_renewal(
  p_player_id uuid,
  p_decision text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_auth,sw_runtime
AS $bp05$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_person_id integer;
  v_actor_ref text;
  v_binding_count integer;
  v_offer_count integer;
  v_term_id uuid;
  v_latest_term_id uuid;
  v_event_kind text;
  v_source_ref text;
  v_reason text;
  v_event_id bigint;
  v_existing_kind text;
  v_existing_actor text;
BEGIN
  IF p_player_id IS NULL OR p_decision NOT IN ('accept','reject') THEN
    RAISE EXCEPTION 'player Chief renewal requires a player ID and accept/reject decision';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'player Chief renewal decisions require a running, player-present game';
  END IF;

  SELECT count(*) INTO v_binding_count
  FROM sw_player.identity_binding binding
  JOIN sw_auth.principal principal
    ON principal.principal_id=binding.principal_id
   AND principal.person_id=binding.person_id
  WHERE binding.player_id=p_player_id
    AND principal.principal_kind='player' AND principal.status='active';
  IF v_binding_count=0 THEN
    RAISE EXCEPTION 'player has no active authenticated personnel binding';
  ELSIF v_binding_count<>1 THEN
    RAISE EXCEPTION 'player has ambiguous active personnel bindings';
  END IF;

  SELECT binding.person_id,principal.principal_id::text
    INTO STRICT v_person_id,v_actor_ref
  FROM sw_player.identity_binding binding
  JOIN sw_auth.principal principal
    ON principal.principal_id=binding.principal_id
   AND principal.person_id=binding.person_id
  WHERE binding.player_id=p_player_id
    AND principal.principal_kind='player' AND principal.status='active';

  SELECT count(*) INTO v_offer_count
  FROM sw_police.player_chief_renewal_offer(p_player_id);
  IF v_offer_count>1 THEN
    RAISE EXCEPTION 'more than one active Chief renewal offer is bound to this player';
  ELSIF v_offer_count=0 THEN
    -- A retry of the same command on the current term returns the original
    -- event. A different decision or a later term is not treated as a replay.
    SELECT t.term_id INTO v_latest_term_id
    FROM sw_police.chief_term t
    JOIN sw_police.personnel incumbent ON incumbent.personnel_id=t.personnel_id
    WHERE incumbent.person_id=v_person_id
      AND t.starts_at_tick<=v_runtime.world_tick
    ORDER BY t.starts_at_tick DESC,t.term_number DESC
    LIMIT 1;
    IF v_latest_term_id IS NOT NULL THEN
      v_source_ref:='bp05:chief-term-player-decision:'||v_latest_term_id::text||':'||p_decision;
      SELECT e.event_kind,e.actor_ref,e.chief_term_event_id
        INTO v_existing_kind,v_existing_actor,v_event_id
      FROM sw_police.chief_term_event e
      WHERE e.term_id=v_latest_term_id AND e.source_ref=v_source_ref;
      IF FOUND THEN
        v_event_kind:=CASE WHEN p_decision='accept' THEN 'renewal_accepted' ELSE 'renewal_rejected' END;
        IF v_existing_kind<>v_event_kind OR v_existing_actor<>v_actor_ref THEN
          RAISE EXCEPTION 'player Chief renewal replay source is bound to different decision content';
        END IF;
        RETURN v_event_id;
      END IF;
    END IF;
    RAISE EXCEPTION 'no current Chief renewal offer is available to this player';
  END IF;

  SELECT term_id INTO STRICT v_term_id
  FROM sw_police.player_chief_renewal_offer(p_player_id);
  v_event_kind:=CASE WHEN p_decision='accept' THEN 'renewal_accepted' ELSE 'renewal_rejected' END;
  v_source_ref:='bp05:chief-term-player-decision:'||v_term_id::text||':'||p_decision;
  v_reason:=CASE
    WHEN p_decision='accept' THEN 'The player incumbent accepted the five-year Chief renewal offer.'
    ELSE 'The player incumbent rejected the five-year Chief renewal offer.'
  END;

  SELECT sw_police.record_chief_term_event(
    v_term_id,v_event_kind,v_actor_ref,v_source_ref,v_reason,v_source_ref
  ) INTO v_event_id;
  RETURN v_event_id;
END
$bp05$;

REVOKE ALL ON FUNCTION sw_police.player_chief_renewal_offer(uuid)
  FROM PUBLIC,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.respond_to_player_chief_renewal(uuid,text)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.player_chief_renewal_offer(uuid)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.respond_to_player_chief_renewal(uuid,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.player_chief_renewal_offer(uuid) IS
  'BP42-scoped player-purpose read: returns only the authenticated player incumbent current Chief renewal offer.';
COMMENT ON FUNCTION sw_police.respond_to_player_chief_renewal(uuid,text) IS
  'BP42-scoped player-purpose command: derives the active principal from identity binding, records the player decision and supports same-term idempotent replay.';

COMMIT;
