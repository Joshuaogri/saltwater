-- BP06 forward-only controlled service-number replacement for the installed production schema.
-- Uses BP06's existing immutable personnel_service_event and service_number_history.
-- Does not add a core event type or alter BP35's global event catalogue.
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
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp06$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_history sw_police.service_number_history%ROWTYPE;
  v_event sw_police.personnel_service_event%ROWTYPE;
  v_idempotency_ref text;
BEGIN
  IF p_personnel_id IS NULL
     OR p_new_service_number IS NULL
     OR p_new_service_number !~ '^SWP-[A-Z0-9-]{3,35}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'service-number replacement requires a valid SWP number and complete provenance';
  END IF;

  v_idempotency_ref:='BP06:SN-CHANGE-IDEMPOTENCY:'||p_idempotency_key;
  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp06:service-number:'||p_idempotency_key,0));

  -- The unique history source_ref is the durable idempotency anchor. The
  -- corresponding immutable service event stores the complete request facts.
  SELECT * INTO v_history
  FROM sw_police.service_number_history
  WHERE source_ref=v_idempotency_ref;
  IF FOUND THEN
    SELECT * INTO v_event
    FROM sw_police.personnel_service_event
    WHERE source_ref=p_source_ref;
    IF NOT FOUND
       OR v_history.personnel_id<>p_personnel_id
       OR v_history.service_number<>p_new_service_number
       OR v_history.event_kind<>'changed'
       OR v_history.effective_tick<>p_effective_tick
       OR v_event.personnel_id<>p_personnel_id
       OR v_event.event_kind<>'service_number_changed'
       OR v_event.new_state<>p_new_service_number
       OR v_event.effective_tick<>p_effective_tick
       OR v_event.actor_ref<>p_actor_ref
       OR coalesce(v_event.authority_ref,'')<>p_authority_ref
       OR v_event.reason<>p_reason THEN
      RAISE EXCEPTION 'service-number idempotency key replayed with a different or incomplete payload';
    END IF;
    RETURN p_new_service_number;
  END IF;

  IF EXISTS(SELECT 1 FROM sw_police.personnel_service_event WHERE source_ref=p_source_ref) THEN
    RAISE EXCEPTION 'service-number source reference already exists without its idempotency history row';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present OR v_runtime.bootstrap_open THEN
    RAISE EXCEPTION 'service-number replacement requires a running player-present simulation';
  END IF;
  IF p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'service-number replacement must use the committed current tick';
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown BP06 personnel dossier'; END IF;
  IF v_personnel.service_number IS NULL THEN
    RAISE EXCEPTION 'service-number replacement requires an existing current service number';
  END IF;
  IF v_personnel.dossier_state<>'serving' OR v_personnel.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'service-number replacement requires a serving dossier with verified identity';
  END IF;
  IF v_personnel.service_number=p_new_service_number THEN
    RAISE EXCEPTION 'new service number must differ from current number';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.service_number_history
    WHERE personnel_id=p_personnel_id
      AND service_number=v_personnel.service_number
      AND event_kind IN ('issued','changed')
  ) THEN
    RAISE EXCEPTION 'current service number is missing its immutable issuance history';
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
    RAISE EXCEPTION 'service-number replacement requires a current primary service engagement';
  END IF;

  IF EXISTS(SELECT 1 FROM sw_police.personnel WHERE service_number=p_new_service_number)
     OR EXISTS(SELECT 1 FROM sw_police.service_number_history WHERE service_number=p_new_service_number) THEN
    RAISE EXCEPTION 'service number is already current or reserved in immutable history';
  END IF;

  INSERT INTO sw_police.personnel_service_event(
    personnel_id,appointment_id,event_kind,prior_state,new_state,
    effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    p_personnel_id,v_engagement.appointment_id,'service_number_changed',
    v_personnel.service_number,p_new_service_number,p_effective_tick,
    p_actor_ref,p_authority_ref,p_source_ref,p_reason
  );

  -- The existing immutable-history projection trigger updates personnel.service_number.
  INSERT INTO sw_police.service_number_history(
    personnel_id,service_number,event_kind,effective_tick,source_ref
  ) VALUES (
    p_personnel_id,p_new_service_number,'changed',p_effective_tick,v_idempotency_ref
  );

  RETURN p_new_service_number;
END
$bp06$;

ALTER FUNCTION sw_police.replace_personnel_service_number(
  uuid,text,bigint,text,text,text,text,text
) OWNER TO sw_police_personnel_owner;

REVOKE ALL ON FUNCTION sw_police.replace_personnel_service_number(
  uuid,text,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.replace_personnel_service_number(
  uuid,text,bigint,text,text,text,text,text
) TO sw_game_command;

COMMIT;
