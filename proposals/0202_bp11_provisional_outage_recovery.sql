-- BP11 provisional outage recovery is not full service recovery.
-- A separate authoritative confirmation is still required.
BEGIN;

CREATE FUNCTION sw_comms.record_service_recovery_provisional(
  p_outage_id uuid,
  p_actor_ref text,
  p_source_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text
) RETURNS TABLE(outage_id uuid,state text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $provisional$
DECLARE
  v_outage sw_comms.service_outage%ROWTYPE;
  v_event sw_comms.service_outage_event%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 provisional recovery role denied';
  END IF;
  IF p_outage_id IS NULL
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL
      OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 provisional recovery request';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('BP11:OUTAGE:PROVISIONAL:'||p_idempotency_key,0)
  );
  SELECT * INTO v_event FROM sw_comms.service_outage_event e
  WHERE e.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.outage_id<>p_outage_id
      OR v_event.event_type<>'ServiceRecoveryProvisional'
      OR v_event.actor_ref<>p_actor_ref
      OR v_event.source_ref<>p_source_ref
      OR v_event.effective_tick<>p_effective_tick
      OR v_event.reason<>p_reason THEN
      RAISE EXCEPTION 'BP11 provisional recovery idempotency conflict';
    END IF;
    SELECT * INTO STRICT v_outage FROM sw_comms.service_outage o
    WHERE o.outage_id=p_outage_id;
    RETURN QUERY SELECT v_outage.outage_id,v_outage.state,true;
    RETURN;
  END IF;

  SELECT * INTO v_outage FROM sw_comms.service_outage o
  WHERE o.outage_id=p_outage_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 outage not found'; END IF;
  IF v_outage.state<>'open' THEN
    RAISE EXCEPTION 'BP11 provisional recovery can only be recorded for an open outage';
  END IF;

  INSERT INTO sw_comms.service_outage_event(
    outage_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,source_ref,reason,idempotency_key
  ) VALUES (
    p_outage_id,'ServiceRecoveryProvisional','open','open',
    p_actor_ref,p_effective_tick,p_source_ref,p_reason,p_idempotency_key
  );

  RETURN QUERY SELECT p_outage_id,'open'::text,false;
END
$provisional$;

REVOKE ALL ON FUNCTION sw_comms.record_service_recovery_provisional(
  uuid,text,text,bigint,text,text
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_comms.record_service_recovery_provisional(
  uuid,text,text,bigint,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_comms.record_service_recovery_provisional(
  uuid,text,text,bigint,text,text
) IS 'Append a provisional recovery observation without changing the outage state; a separate authoritative confirmation is required to mark the service recovered.';


CREATE FUNCTION sw_comms.guard_outage_recovery_chronology()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_comms
AS $chronology$
DECLARE
  v_outage_tick bigint;
  v_provisional_tick bigint;
BEGIN
  IF NEW.event_type IN ('ServiceRecoveryProvisional','ServiceOutageRecovered') THEN
    SELECT effective_tick INTO STRICT v_outage_tick
    FROM sw_comms.service_outage
    WHERE outage_id=NEW.outage_id;
    IF NEW.effective_tick<v_outage_tick THEN
      RAISE EXCEPTION 'BP11 recovery event cannot predate the outage';
    END IF;
    IF NEW.event_type='ServiceOutageRecovered' THEN
      SELECT max(effective_tick) INTO v_provisional_tick
      FROM sw_comms.service_outage_event
      WHERE outage_id=NEW.outage_id
        AND event_type='ServiceRecoveryProvisional';
      IF v_provisional_tick IS NOT NULL AND NEW.effective_tick<v_provisional_tick THEN
        RAISE EXCEPTION 'BP11 confirmed recovery cannot predate provisional recovery';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END
$chronology$;

CREATE TRIGGER service_outage_recovery_chronology
BEFORE INSERT ON sw_comms.service_outage_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_outage_recovery_chronology();

COMMIT;
