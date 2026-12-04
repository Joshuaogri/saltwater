-- BP06 controlled service-number replacement.
-- Old numbers remain reserved in immutable history; no identity/personnel dossier is duplicated.
BEGIN;

CREATE FUNCTION sw_police.replace_personnel_service_number(
  p_personnel_id uuid,
  p_new_service_number text,
  p_effective_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp06$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_existing sw_core.simulation_event%ROWTYPE;
  v_source_ref text;
BEGIN
  IF p_personnel_id IS NULL
     OR p_new_service_number IS NULL
     OR p_new_service_number !~ '^SWP-[A-Z0-9-]{3,40}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'service-number replacement requires a valid person, SWP number and complete provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp06:service-number:'||p_idempotency_key,0));

  SELECT * INTO v_existing
  FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.event_type_id<>(SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSONNEL_SERVICE_CHANGED')
       OR v_existing.subject_kind<>'person'
       OR v_existing.attributes->>'personnel_id'<>p_personnel_id::text
       OR v_existing.attributes->>'new_service_number'<>p_new_service_number
       OR v_existing.attributes->>'actor_ref'<>p_actor_ref
       OR v_existing.attributes->>'authority_ref'<>p_authority_ref
       OR v_existing.attributes->>'reason'<>p_reason
       OR v_existing.attributes->>'source_ref'<>p_source_ref
       OR v_existing.world_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'service-number idempotency key reused with different payload';
    END IF;
    RETURN p_new_service_number;
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'service-number replacement requires a running player-present game';
  END IF;
  IF p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'service-number replacement must use the committed current tick';
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown BP06 personnel dossier'; END IF;
  IF v_personnel.service_number=p_new_service_number THEN
    RAISE EXCEPTION 'new service number must differ from current number';
  END IF;

  SELECT * INTO v_engagement
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=p_personnel_id
    AND is_primary
    AND effective_to_tick IS NULL
    AND service_state IN ('active','leave','suspended','notice')
  ORDER BY effective_from_tick DESC,appointment_id
  LIMIT 1
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'service-number replacement requires a current primary personnel engagement';
  END IF;

  IF EXISTS(SELECT 1 FROM sw_police.personnel WHERE service_number=p_new_service_number)
     OR EXISTS(SELECT 1 FROM sw_police.service_number_history WHERE service_number=p_new_service_number) THEN
    RAISE EXCEPTION 'service number is already current or reserved in immutable history';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_SERVICE_CHANGED';
  v_source_ref:='BP06:SERVICE-NUMBER-CHANGE:'||p_source_ref;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    v_source_ref,
    jsonb_build_object(
      'operation','personnel_service_number_replaced',
      'personnel_id',p_personnel_id,
      'prior_service_number',v_personnel.service_number,
      'new_service_number',p_new_service_number,
      'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,
      'reason',p_reason,
      'source_ref',p_source_ref
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  UPDATE sw_police.personnel
  SET service_number=p_new_service_number
  WHERE personnel_id=p_personnel_id;

  INSERT INTO sw_police.personnel_service_event(
    event_id,personnel_id,appointment_id,event_kind,prior_state,new_state,
    effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    v_event_id,p_personnel_id,v_engagement.appointment_id,'service_number_changed',
    v_personnel.service_number,p_new_service_number,p_effective_tick,
    p_actor_ref,p_authority_ref,v_source_ref,p_reason
  );

  INSERT INTO sw_police.service_number_history(
    personnel_id,service_number,event_kind,effective_tick,source_ref
  ) VALUES (
    p_personnel_id,p_new_service_number,'changed',p_effective_tick,v_source_ref
  );

  RETURN p_new_service_number;
END
$bp06$;

REVOKE ALL ON FUNCTION sw_police.replace_personnel_service_number(
  uuid,text,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.replace_personnel_service_number(
  uuid,text,bigint,text,text,text,text,text
) TO sw_game_command;

COMMIT;
