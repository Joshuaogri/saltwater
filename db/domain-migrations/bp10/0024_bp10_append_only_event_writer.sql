-- BP10-owned append-only bridge to the canonical BP35 simulation event log.
-- This overload replaces the retired runtime event-work queue contract.
BEGIN;

CREATE FUNCTION sw_police.record_bp10_event(
  p_event_type_code text,
  p_owner_domain text,
  p_handler_key text,
  p_handler_version integer,
  p_schema_version integer,
  p_due_tick bigint,
  p_priority integer,
  p_idempotency_key text,
  p_actor_ref text,
  p_source_division text,
  p_source_ref text,
  p_prerequisite_event_id bigint,
  p_correlation_id uuid,
  p_subject_kind text,
  p_subject_id bigint
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10_event$
DECLARE
  v_event_type_id smallint;
  v_event_id bigint;
  v_existing_type_id smallint;
  v_existing_tick bigint;
  v_existing_causation bigint;
  v_existing_correlation uuid;
  v_existing_subject_kind text;
  v_existing_subject_id bigint;
  v_existing_source_ref text;
  v_world_tick bigint;
  v_state smallint;
  v_player_present boolean;
BEGIN
  IF p_event_type_code IS NULL OR p_event_type_code !~ '^[A-Z][A-Z0-9_]{1,63}$'
     OR p_owner_domain IS DISTINCT FROM 'police'
     OR p_handler_key IS NULL OR length(btrim(p_handler_key)) NOT BETWEEN 1 AND 120
     OR p_handler_version IS NULL OR p_handler_version<1
     OR p_schema_version IS NULL OR p_schema_version<1
     OR p_due_tick IS NULL OR p_due_tick<0
     OR p_priority IS NULL OR p_priority NOT BETWEEN 0 AND 100
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 8 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
     OR p_source_division IS DISTINCT FROM 'bp10'
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 3 AND 200
     OR p_correlation_id IS NULL
     OR p_subject_kind IS NULL OR length(btrim(p_subject_kind)) NOT BETWEEN 1 AND 80
     OR p_subject_id IS NULL OR p_subject_id<0 THEN
    RAISE EXCEPTION 'invalid BP10 event envelope';
  END IF;

  v_world_tick:=sw_runtime.lock_committed_world_tick(p_due_tick);
  SELECT state,player_present INTO v_state,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF v_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'BP10 event requires a running, player-present simulation';
  END IF;

  SELECT event_type_id INTO v_event_type_id
  FROM sw_core.event_type WHERE event_code=p_event_type_code;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP10 event type is not registered: %',p_event_type_code;
  END IF;

  SELECT event_id,event_type_id,world_tick,causation_event_id,correlation_id,
         subject_kind,subject_id,source_ref
  INTO v_event_id,v_existing_type_id,v_existing_tick,v_existing_causation,
       v_existing_correlation,v_existing_subject_kind,v_existing_subject_id,
       v_existing_source_ref
  FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key
  FOR SHARE;
  IF FOUND THEN
    IF v_existing_type_id<>v_event_type_id OR v_existing_tick<>v_world_tick
       OR v_existing_causation IS DISTINCT FROM p_prerequisite_event_id
       OR v_existing_correlation IS DISTINCT FROM p_correlation_id
       OR v_existing_subject_kind IS DISTINCT FROM p_subject_kind
       OR v_existing_subject_id IS DISTINCT FROM p_subject_id
       OR v_existing_source_ref IS DISTINCT FROM p_source_ref THEN
      RAISE EXCEPTION 'BP10 event idempotency key conflicts with prior event';
    END IF;
    RETURN v_event_id;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,causation_event_id,correlation_id,
    idempotency_key,subject_kind,subject_id,source_ref,attributes
  ) VALUES (
    v_event_type_id,clock_timestamp(),v_world_tick,p_prerequisite_event_id,
    p_correlation_id,p_idempotency_key,p_subject_kind,p_subject_id,p_source_ref,
    jsonb_build_object(
      'owner_domain',p_owner_domain,
      'handler_key',p_handler_key,
      'handler_version',p_handler_version,
      'schema_version',p_schema_version,
      'due_tick',p_due_tick,
      'priority',p_priority,
      'actor_ref',p_actor_ref,
      'source_division',p_source_division,
      'source_ref',p_source_ref,
      'prerequisite_event_id',p_prerequisite_event_id
    )
  )
  RETURNING event_id INTO v_event_id;
  RETURN v_event_id;
END
$bp10_event$;

REVOKE ALL ON FUNCTION sw_police.record_bp10_event(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,bigint
) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_bp10_event(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,bigint
) TO sw_police_owner;

COMMIT;
