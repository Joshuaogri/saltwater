-- BP05 controlled, attributable Chief-term lifecycle event writer.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES (
  'CHIEF_TERM_LIFECYCLE_RECORDED',
  'A Police Chief term offer, decision or terminal event was recorded'
)
ON CONFLICT(event_code) DO NOTHING;

CREATE OR REPLACE FUNCTION sw_police.record_chief_term_event(
  p_term_id uuid,
  p_event_kind text,
  p_actor_ref text,
  p_source_ref text,
  p_reason text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $function$
DECLARE
  v_tick bigint;
  v_runtime_state integer;
  v_player_present boolean;
  v_term sw_police.chief_term%ROWTYPE;
  v_existing sw_police.chief_term_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_effective_tick bigint;
  v_existing_key text;
  v_incumbent_person_id integer;
  v_actor_uuid uuid;
  v_player_actor boolean := false;
BEGIN
  IF p_term_id IS NULL
     OR p_event_kind IS NULL
     OR p_event_kind NOT IN (
       'renewal_offered','renewal_accepted','renewal_rejected',
       'term_ended_retirement','term_ended_terminal'
     )
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 240
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 1 AND 180 THEN
    RAISE EXCEPTION 'Chief term lifecycle event requires valid type, actor, reason and provenance';
  END IF;

  SELECT world_tick,state,player_present
    INTO v_tick,v_runtime_state,v_player_present
  FROM sw_runtime.state
  WHERE singleton=1
  FOR UPDATE;
  IF NOT FOUND OR v_runtime_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'Chief term lifecycle events require running player-present runtime';
  END IF;
  v_effective_tick:=v_tick;

  SELECT * INTO STRICT v_term
  FROM sw_police.chief_term
  WHERE term_id=p_term_id
  FOR UPDATE;

  -- A renewal decision must be attributable to the actual incumbent. A player
  -- acts through the immutable principal/person binding; an NPC acts through
  -- the incumbent personnel UUID, and only when that person is not player-bound.
  IF p_event_kind IN ('renewal_accepted','renewal_rejected') THEN
    BEGIN
      v_actor_uuid := p_actor_ref::uuid;
    EXCEPTION WHEN invalid_text_representation THEN
      RAISE EXCEPTION 'Chief renewal decision actor must be a canonical player-principal or NPC-personnel UUID';
    END;

    SELECT person_id INTO STRICT v_incumbent_person_id
    FROM sw_police.personnel
    WHERE personnel_id=v_term.personnel_id
    FOR SHARE;

    SELECT EXISTS (
      SELECT 1
      FROM sw_auth.principal principal
      JOIN sw_player.identity_binding binding
        ON binding.principal_id=principal.principal_id
       AND binding.person_id=v_incumbent_person_id
      WHERE principal.principal_id=v_actor_uuid
        AND principal.principal_kind='player'
        AND principal.status='active'
        AND principal.person_id=v_incumbent_person_id
    ) INTO v_player_actor;

    IF NOT v_player_actor
       AND NOT (
         v_actor_uuid=v_term.personnel_id
         AND NOT EXISTS (
           SELECT 1 FROM sw_player.identity_binding binding
           WHERE binding.person_id=v_incumbent_person_id
         )
       ) THEN
      RAISE EXCEPTION 'Chief renewal decision actor is not the incumbent player character or unbound NPC';
    END IF;
  END IF;

  IF p_event_kind IN ('renewal_offered','renewal_accepted','renewal_rejected')
     AND v_effective_tick<>v_term.ends_at_tick_exclusive-1 THEN
    RAISE EXCEPTION 'Chief renewal offer and decision must occur on the final tick of the term';
  END IF;
  IF p_event_kind='term_ended_retirement'
     AND v_effective_tick<>v_term.ends_at_tick_exclusive THEN
    RAISE EXCEPTION 'mandatory retirement must end the Chief term at its exclusive boundary';
  END IF;
  IF p_event_kind='term_ended_terminal'
     AND v_effective_tick>=v_term.ends_at_tick_exclusive THEN
    RAISE EXCEPTION 'other terminal service events must end a Chief term before its scheduled boundary';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.chief_term_event
  WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF v_existing.term_id<>p_term_id
       OR v_existing.event_kind<>p_event_kind
       OR v_existing.effective_tick<>v_effective_tick
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason THEN
      RAISE EXCEPTION 'Chief term event source reference is already bound to different content';
    END IF;
    SELECT idempotency_key INTO v_existing_key
    FROM sw_core.simulation_event
    WHERE event_id=v_existing.source_event_id;
    IF v_existing_key IS DISTINCT FROM 'SW-BP05:CHIEF-TERM:'||p_idempotency_key THEN
      RAISE EXCEPTION 'Chief term event source reference is bound to a different idempotency key';
    END IF;
    RETURN v_existing.source_event_id;
  END IF;

  SELECT event_id INTO v_event_id
  FROM sw_core.simulation_event
  WHERE idempotency_key='SW-BP05:CHIEF-TERM:'||p_idempotency_key;
  IF FOUND THEN
    RAISE EXCEPTION 'Chief term event idempotency key exists without its matching lifecycle record';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type
  WHERE event_code='CHIEF_TERM_LIFECYCLE_RECORDED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_tick,'personnel',p_source_ref,
    jsonb_build_object(
      'term_id',p_term_id,'event_kind',p_event_kind,
      'actor_ref',p_actor_ref,'reason',p_reason
    ),
    'SW-BP05:CHIEF-TERM:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.chief_term_event(
    term_id,event_kind,effective_tick,actor_ref,source_event_id,
    source_ref,reason
  ) VALUES (
    p_term_id,p_event_kind,v_effective_tick,p_actor_ref,v_event_id,
    p_source_ref,p_reason
  );

  UPDATE sw_runtime.state SET last_event_id=v_event_id WHERE singleton=1;
  RETURN v_event_id;
END
$function$;

REVOKE ALL ON FUNCTION sw_police.record_chief_term_event(uuid,text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.record_chief_term_event(uuid,text,text,text,text,text) TO sw_game_command;

COMMENT ON FUNCTION sw_police.record_chief_term_event(uuid,text,text,text,text,text) IS
  'Records an attributable, idempotent Chief term lifecycle event at the committed BP37 tick. Renewal acceptance/rejection requires the active player principal bound to the incumbent person or the unbound incumbent NPC personnel UUID. It does not invent decisions or create successor appointments.';

COMMIT;
