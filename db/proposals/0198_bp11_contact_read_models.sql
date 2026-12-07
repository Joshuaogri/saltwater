-- BP11 audited read models for the durable contact queue.
-- Contact content is returned only through authorised command functions and
-- is field-redacted by the Python service using BP42 policy.
BEGIN;

CREATE TABLE sw_comms.contact_access_event (
  access_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contact_id uuid REFERENCES sw_comms.contact(contact_id),
  resource_ref text NOT NULL,
  action_code text NOT NULL CHECK (action_code IN ('read','queue_read')),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  purpose text NOT NULL CHECK (length(trim(purpose)) BETWEEN 1 AND 300),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_contact_access_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact access history is append-only';
END
$guard$;

CREATE TRIGGER contact_access_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_access_mutation();

CREATE FUNCTION sw_comms.read_contact(
  p_contact_id uuid,p_actor_ref text,p_purpose text,
  p_effective_tick bigint,p_idempotency_key text
) RETURNS SETOF sw_comms.contact
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $read$
DECLARE
  v_existing sw_comms.contact_access_event%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact read requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_purpose IS NULL OR length(trim(p_purpose)) NOT BETWEEN 1 AND 300
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact read request';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 contact reads require the current running player-present simulation tick';
  END IF;
  SELECT * INTO v_existing FROM sw_comms.contact_access_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.contact_id IS DISTINCT FROM p_contact_id
      OR v_existing.action_code<>'read' OR v_existing.actor_ref<>p_actor_ref
      OR v_existing.purpose<>p_purpose OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 contact read idempotency conflict';
    END IF;
  ELSE
    INSERT INTO sw_comms.contact_access_event(
      contact_id,resource_ref,action_code,actor_ref,purpose,effective_tick,idempotency_key
    ) VALUES (
      p_contact_id,'contact:'||p_contact_id::text,'read',p_actor_ref,
      p_purpose,p_effective_tick,p_idempotency_key
    ) ON CONFLICT(idempotency_key) DO NOTHING;
    IF NOT FOUND THEN
      SELECT * INTO v_existing FROM sw_comms.contact_access_event
      WHERE idempotency_key=p_idempotency_key;
      IF NOT FOUND OR v_existing.contact_id IS DISTINCT FROM p_contact_id
        OR v_existing.action_code<>'read' OR v_existing.actor_ref<>p_actor_ref
        OR v_existing.purpose<>p_purpose OR v_existing.effective_tick<>p_effective_tick THEN
        RAISE EXCEPTION 'BP11 concurrent contact read idempotency conflict';
      END IF;
    END IF;
  END IF;
  RETURN QUERY SELECT * FROM sw_comms.contact c WHERE c.contact_id=p_contact_id;
END
$read$;

CREATE FUNCTION sw_comms.read_contact_queue(
  p_actor_ref text,p_purpose text,p_effective_tick bigint,
  p_idempotency_key text,p_limit integer
) RETURNS SETOF sw_comms.contact
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $queue$
DECLARE
  v_existing sw_comms.contact_access_event%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact queue read requires an authorised game role';
  END IF;
  IF p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_purpose IS NULL OR length(trim(p_purpose)) NOT BETWEEN 1 AND 300
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'invalid BP11 contact queue read request';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 contact queue reads require the current running player-present simulation tick';
  END IF;
  SELECT * INTO v_existing FROM sw_comms.contact_access_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.contact_id IS NOT NULL OR v_existing.resource_ref<>'contact-queue'
      OR v_existing.action_code<>'queue_read' OR v_existing.actor_ref<>p_actor_ref
      OR v_existing.purpose<>p_purpose OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 contact queue read idempotency conflict';
    END IF;
  ELSE
    INSERT INTO sw_comms.contact_access_event(
      contact_id,resource_ref,action_code,actor_ref,purpose,effective_tick,idempotency_key
    ) VALUES (
      NULL,'contact-queue','queue_read',p_actor_ref,p_purpose,
      p_effective_tick,p_idempotency_key
    ) ON CONFLICT(idempotency_key) DO NOTHING;
    IF NOT FOUND THEN
      SELECT * INTO v_existing FROM sw_comms.contact_access_event
      WHERE idempotency_key=p_idempotency_key;
      IF NOT FOUND OR v_existing.contact_id IS NOT NULL
        OR v_existing.resource_ref<>'contact-queue'
        OR v_existing.action_code<>'queue_read' OR v_existing.actor_ref<>p_actor_ref
        OR v_existing.purpose<>p_purpose OR v_existing.effective_tick<>p_effective_tick THEN
        RAISE EXCEPTION 'BP11 concurrent contact queue read idempotency conflict';
      END IF;
    END IF;
  END IF;
  RETURN QUERY SELECT * FROM sw_comms.contact c
    WHERE c.current_state IN ('received','queued','answered','assessed','transfer_pending')
    ORDER BY c.priority ASC NULLS LAST,c.received_tick,c.contact_id
    LIMIT p_limit;
END
$queue$;

REVOKE ALL ON TABLE sw_comms.contact_access_event FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.read_contact(uuid,text,text,bigint,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.read_contact_queue(text,text,bigint,text,integer) TO sw_game_command;
COMMENT ON TABLE sw_comms.contact_access_event IS 'Append-only BP11 contact detail and queue access audit.';

COMMIT;
