-- BP06 migration 0008: controlled, append-only service-state transitions for BP07.
BEGIN;

CREATE UNIQUE INDEX IF NOT EXISTS personnel_one_open_primary_service_engagement
ON sw_police.personnel_service_engagement(personnel_id)
WHERE is_primary AND effective_to_tick IS NULL;

CREATE TRIGGER personnel_service_event_no_truncate
BEFORE TRUNCATE ON sw_police.personnel_service_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.transition_personnel_service_engagement(
  p_appointment_id uuid,
  p_new_state text,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp06$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_existing sw_police.personnel_service_event%ROWTYPE;
  v_allowed boolean:=false;
  v_terminal boolean:=false;
  v_event_id bigint;
BEGIN
  IF p_appointment_id IS NULL
     OR p_new_state IS NULL
     OR p_new_state NOT IN ('pending_start','probationary','active','leave','suspended',
                            'secondment_out','secondment_in','notice','separated',
                            'retired','deceased','rescinded')
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'appointment, supported state and bounded provenance are required';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(
    'saltwater:bp06:service-transition:'||p_source_ref,0
  ));

  SELECT * INTO v_existing
  FROM sw_police.personnel_service_event
  WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF v_existing.appointment_id IS DISTINCT FROM p_appointment_id
       OR v_existing.event_kind IS DISTINCT FROM 'service_state_changed'
       OR v_existing.new_state IS DISTINCT FROM p_new_state
       OR v_existing.actor_ref IS DISTINCT FROM p_actor_ref
       OR v_existing.authority_ref IS DISTINCT FROM p_authority_ref
       OR v_existing.reason IS DISTINCT FROM p_reason THEN
      RAISE EXCEPTION 'service transition source reference is already bound to different facts';
    END IF;
    RETURN v_existing.service_event_id;
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state
  WHERE singleton=1
  FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present OR v_runtime.bootstrap_open THEN
    RAISE EXCEPTION 'service transitions require a running, player-present, post-bootstrap simulation';
  END IF;

  SELECT * INTO STRICT v_engagement
  FROM sw_police.personnel_service_engagement
  WHERE appointment_id=p_appointment_id
  FOR UPDATE;
  IF v_engagement.effective_to_tick IS NOT NULL THEN
    RAISE EXCEPTION 'closed service engagement cannot be transitioned';
  END IF;
  IF v_engagement.service_state=p_new_state THEN
    RAISE EXCEPTION 'service transition must change the current state';
  END IF;

  v_allowed:=CASE v_engagement.service_state
    WHEN 'pending_start' THEN p_new_state IN ('probationary','active','rescinded')
    WHEN 'probationary' THEN p_new_state IN ('active','leave','suspended','notice','retired','separated','deceased')
    WHEN 'active' THEN p_new_state IN ('leave','suspended','secondment_out','notice','retired','separated','deceased')
    WHEN 'leave' THEN p_new_state IN ('active','suspended','notice','retired','separated','deceased')
    WHEN 'suspended' THEN p_new_state IN ('active','leave','notice','retired','separated','deceased')
    WHEN 'secondment_out' THEN p_new_state IN ('active','notice','retired','separated','deceased')
    WHEN 'secondment_in' THEN p_new_state IN ('active','notice','retired','separated','deceased')
    WHEN 'notice' THEN p_new_state IN ('active','retired','separated','deceased')
    ELSE false
  END;
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'unsupported personnel service transition: % -> %',
      v_engagement.service_state,p_new_state;
  END IF;

  v_terminal:=p_new_state IN ('separated','retired','deceased','rescinded');

  UPDATE sw_police.personnel_service_engagement
  SET service_state=p_new_state,
      effective_to_tick=CASE WHEN v_terminal THEN v_runtime.world_tick ELSE NULL END
  WHERE appointment_id=p_appointment_id;

  INSERT INTO sw_police.personnel_service_event(
    personnel_id,appointment_id,event_kind,prior_state,new_state,effective_tick,
    actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    v_engagement.personnel_id,p_appointment_id,'service_state_changed',
    v_engagement.service_state,p_new_state,v_runtime.world_tick,
    p_actor_ref,p_authority_ref,p_source_ref,p_reason
  ) RETURNING service_event_id INTO v_event_id;

  RETURN v_event_id;
END
$bp06$;

REVOKE ALL ON FUNCTION sw_police.transition_personnel_service_engagement(uuid,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.transition_personnel_service_engagement(uuid,text,text,text,text,text)
  TO sw_police_career_owner;

COMMENT ON FUNCTION sw_police.transition_personnel_service_engagement(uuid,text,text,text,text,text) IS
  'BP06-owned append-only service-state transition. Executable only by BP07 career orchestration; records a unique source-referenced event and closes terminal engagements at the committed tick.';

COMMIT;
