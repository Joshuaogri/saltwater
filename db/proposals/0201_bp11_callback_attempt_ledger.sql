-- BP11 explicit callback-attempt chronology. Callback references are not identity proof.
-- Each attempt is an operator-recorded event; no callback is assumed or auto-scheduled.
BEGIN;

CREATE TABLE sw_comms.contact_callback_attempt (
  callback_attempt_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contact_id uuid NOT NULL REFERENCES sw_comms.contact(contact_id),
  callback_ref text NOT NULL,
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  outcome text NOT NULL CHECK (outcome IN ('connected','no_answer','busy','failed','invalid','declined')),
  source_ref text NOT NULL,
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  reason text NOT NULL,
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_callback_attempt_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP11 callback attempt history is append-only'; END
$guard$;

CREATE TRIGGER contact_callback_attempt_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_callback_attempt
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_callback_attempt_mutation();

CREATE FUNCTION sw_comms.record_callback_attempt(
  p_contact_id uuid,p_callback_ref text,p_actor_ref text,p_outcome text,
  p_source_ref text,p_effective_tick bigint,p_reason text,p_idempotency_key text
) RETURNS TABLE(callback_attempt_id bigint,outcome text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $callback$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_prior sw_comms.contact_callback_attempt%ROWTYPE;
  v_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 callback attempt role denied';
  END IF;
  IF p_contact_id IS NULL OR p_callback_ref IS NULL OR length(trim(p_callback_ref))=0
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_outcome NOT IN ('connected','no_answer','busy','failed','invalid','declined')
    OR p_source_ref IS NULL OR length(trim(p_source_ref))=0
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 callback attempt';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('callback-attempt:'||p_contact_id::text,0));
  SELECT * INTO v_contact FROM sw_comms.contact c
  WHERE c.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 callback contact not found'; END IF;
  IF v_contact.callback_ref IS NULL OR v_contact.callback_ref<>p_callback_ref THEN
    RAISE EXCEPTION 'BP11 callback reference does not match the source contact';
  END IF;
  SELECT * INTO v_prior FROM sw_comms.contact_callback_attempt a
  WHERE a.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.contact_id<>p_contact_id OR v_prior.callback_ref<>p_callback_ref
      OR v_prior.actor_ref<>p_actor_ref OR v_prior.outcome<>p_outcome
      OR v_prior.source_ref<>p_source_ref OR v_prior.effective_tick<>p_effective_tick
      OR v_prior.reason<>p_reason THEN
      RAISE EXCEPTION 'BP11 callback attempt idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_prior.callback_attempt_id,v_prior.outcome,true; RETURN;
  END IF;
  INSERT INTO sw_comms.contact_callback_attempt(
    contact_id,callback_ref,actor_ref,outcome,source_ref,effective_tick,reason,idempotency_key
  ) VALUES (
    p_contact_id,p_callback_ref,p_actor_ref,p_outcome,p_source_ref,
    p_effective_tick,p_reason,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact_callback_attempt.callback_attempt_id INTO v_id;
  IF v_id IS NULL THEN
    SELECT * INTO v_prior FROM sw_comms.contact_callback_attempt a
    WHERE a.idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_prior.contact_id<>p_contact_id OR v_prior.callback_ref<>p_callback_ref
      OR v_prior.actor_ref<>p_actor_ref OR v_prior.outcome<>p_outcome
      OR v_prior.source_ref<>p_source_ref OR v_prior.effective_tick<>p_effective_tick
      OR v_prior.reason<>p_reason THEN
      RAISE EXCEPTION 'BP11 concurrent callback attempt idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_prior.callback_attempt_id,v_prior.outcome,true; RETURN;
  END IF;
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'CallbackAttemptRecorded',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'callback_attempt_id',v_id,'outcome',p_outcome,'source_ref',p_source_ref
    )
  );
  RETURN QUERY SELECT v_id,p_outcome,false;
END
$callback$;

REVOKE ALL ON TABLE sw_comms.contact_callback_attempt FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.record_callback_attempt(uuid,text,text,text,text,bigint,text,text) TO sw_game_command;
COMMENT ON TABLE sw_comms.contact_callback_attempt IS 'Append-only callback attempts and outcomes; caller ID is not identity proof.';

COMMIT;
