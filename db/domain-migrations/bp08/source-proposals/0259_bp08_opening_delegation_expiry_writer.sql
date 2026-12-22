-- Controlled early close/revocation of a tick-zero opening delegation.
BEGIN;

CREATE FUNCTION sw_police.end_bp08_opening_command_delegation(
  p_delegation_id uuid,p_chief_personnel_id uuid,p_event_kind text,
  p_actor_ref text,p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_player
AS $bp08$
DECLARE
  v_tick bigint;
  v_player_present boolean;
  v_row sw_police.bp08_opening_command_delegation%ROWTYPE;
  v_existing sw_police.bp08_opening_command_delegation_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF p_delegation_id IS NULL OR p_chief_personnel_id IS NULL
     OR p_event_kind NOT IN ('expired','revoked')
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 3 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 240
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'opening delegation close requires Chief authority and complete event provenance';
  END IF;
  SELECT world_tick,player_present INTO STRICT v_tick,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_tick<>0 THEN
    RAISE EXCEPTION 'opening delegation close is limited to the tick-zero initialisation window';
  END IF;
  SELECT * INTO STRICT v_row
  FROM sw_police.bp08_opening_command_delegation
  WHERE delegation_id=p_delegation_id FOR UPDATE;
  IF v_row.chief_personnel_id<>p_chief_personnel_id
     OR p_actor_ref<>'officer-person:'||(SELECT person_id::text FROM sw_police.personnel
       WHERE personnel_id=p_chief_personnel_id)
     OR p_authority_ref<>v_row.chief_term_id::text THEN
    RAISE EXCEPTION 'opening delegation close must be authorised by its recorded Chief';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.chief_term t
    WHERE t.term_id=v_row.chief_term_id AND t.personnel_id=p_chief_personnel_id
      AND t.starts_at_tick=0
      AND NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event e
        WHERE e.term_id=t.term_id
          AND e.event_kind IN ('term_ended_retirement','term_ended_terminal'))) THEN
    RAISE EXCEPTION 'recorded Chief authority is no longer active';
  END IF;
  SELECT * INTO v_existing FROM sw_police.bp08_opening_command_delegation_event
  WHERE idempotency_key=p_idempotency_key OR delegation_id=p_delegation_id;
  IF FOUND THEN
    IF v_existing.delegation_id<>p_delegation_id
       OR v_existing.event_kind<>p_event_kind
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'opening delegation close idempotency conflict';
    END IF;
    RETURN v_existing.event_id;
  END IF;
  INSERT INTO sw_police.bp08_opening_command_delegation_event(
    delegation_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref,idempotency_key
  ) VALUES (
    p_delegation_id,p_event_kind,v_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref,p_idempotency_key
  ) RETURNING event_id INTO v_event_id;
  RETURN v_event_id;
END
$bp08$;

REVOKE ALL ON FUNCTION sw_police.end_bp08_opening_command_delegation(uuid,uuid,text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.end_bp08_opening_command_delegation(uuid,uuid,text,text,text,text,text,text)
 TO sw_game_command;

COMMIT;
