-- BP11 wrong-recipient disclosure incident and corrective-message linkage.
-- Original delivery facts remain intact; correction is a separate text message.
BEGIN;

ALTER TABLE sw_comms.message_recipient
  ADD COLUMN disclosure_flagged boolean NOT NULL DEFAULT false;

CREATE TABLE sw_comms.message_misdirection (
  misdirection_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  message_id uuid NOT NULL REFERENCES sw_comms.message(message_id),
  actual_recipient_ref text NOT NULL,
  intended_recipient_ref text NOT NULL,
  actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK(actual_recipient_ref<>intended_recipient_ref),
  UNIQUE(message_id,actual_recipient_ref)
);

CREATE TABLE sw_comms.message_misdirection_correction (
  correction_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  misdirection_id uuid NOT NULL UNIQUE
    REFERENCES sw_comms.message_misdirection(misdirection_id),
  correction_message_id uuid NOT NULL REFERENCES sw_comms.message(message_id),
  actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_message_misdirection_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 message misdirection and correction history is append-only';
END
$guard$;
CREATE TRIGGER message_misdirection_append_only
BEFORE UPDATE OR DELETE ON sw_comms.message_misdirection
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_message_misdirection_mutation();
CREATE TRIGGER message_misdirection_correction_append_only
BEFORE UPDATE OR DELETE ON sw_comms.message_misdirection_correction
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_message_misdirection_mutation();

CREATE FUNCTION sw_comms.record_message_misdirection(
  p_message_id uuid,p_actual_recipient_ref text,p_intended_recipient_ref text,
  p_actor_ref text,p_effective_tick bigint,p_reason text,p_source_ref text,
  p_idempotency_key text
) RETURNS TABLE(misdirection_id uuid,message_id uuid,disclosure_flagged boolean,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $misdirection$
DECLARE
  v_message sw_comms.message%ROWTYPE;
  v_recipient sw_comms.message_recipient%ROWTYPE;
  v_existing sw_comms.message_misdirection%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 message misdirection requires an authorised game role';
  END IF;
  IF p_message_id IS NULL
    OR p_actual_recipient_ref IS NULL OR length(btrim(p_actual_recipient_ref)) NOT BETWEEN 1 AND 200
    OR p_intended_recipient_ref IS NULL OR length(btrim(p_intended_recipient_ref)) NOT BETWEEN 1 AND 200
    OR p_actual_recipient_ref=p_intended_recipient_ref
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_idempotency_key IS NULL
    OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 message misdirection report';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 message misdirection requires the current running player-present tick';
  END IF;
  SELECT * INTO v_message FROM sw_comms.message m
  WHERE m.message_id=p_message_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 message not found'; END IF;
  SELECT * INTO v_recipient FROM sw_comms.message_recipient r
  WHERE r.message_id=p_message_id AND r.recipient_ref=p_actual_recipient_ref FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 actual recipient is not in the original message delivery record'; END IF;

  SELECT * INTO v_existing FROM sw_comms.message_misdirection m
  WHERE m.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.message_id<>p_message_id
      OR v_existing.actual_recipient_ref<>p_actual_recipient_ref
      OR v_existing.intended_recipient_ref<>p_intended_recipient_ref
      OR v_existing.actor_ref<>p_actor_ref
      OR v_existing.reason<>p_reason
      OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP11 message misdirection idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.misdirection_id,p_message_id,true,true;
    RETURN;
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_comms.message_misdirection m
    WHERE m.message_id=p_message_id AND m.actual_recipient_ref=p_actual_recipient_ref
  ) THEN
    RAISE EXCEPTION 'BP11 actual recipient already has a recorded misdirection incident';
  END IF;

  INSERT INTO sw_comms.message_misdirection(
    message_id,actual_recipient_ref,intended_recipient_ref,actor_ref,
    effective_tick,reason,source_ref,idempotency_key
  ) VALUES (
    p_message_id,p_actual_recipient_ref,p_intended_recipient_ref,p_actor_ref,
    p_effective_tick,p_reason,p_source_ref,p_idempotency_key
  ) RETURNING message_misdirection.misdirection_id INTO v_id;

  UPDATE sw_comms.message_recipient mr
  SET disclosure_flagged=true
  WHERE mr.message_id=p_message_id AND mr.recipient_ref=p_actual_recipient_ref;

  INSERT INTO sw_comms.message_event(
    message_id,event_type,recipient_ref,actor_ref,effective_tick,
    source_ref,reason,idempotency_key,payload
  ) VALUES (
    p_message_id,'MessageMisdeliveryReported',p_actual_recipient_ref,p_actor_ref,
    p_effective_tick,p_source_ref,p_reason,p_idempotency_key,
    jsonb_build_object(
      'misdirection_id',v_id,
      'intended_recipient_ref',p_intended_recipient_ref,
      'disclosure_flagged',true
    )
  );
  RETURN QUERY SELECT v_id,p_message_id,true,false;
END
$misdirection$;

CREATE FUNCTION sw_comms.record_message_misdirection_correction(
  p_misdirection_id uuid,p_correction_message_id uuid,p_actor_ref text,
  p_effective_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(misdirection_id uuid,correction_message_id uuid,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $correction$
DECLARE
  v_misdirection sw_comms.message_misdirection%ROWTYPE;
  v_message sw_comms.message%ROWTYPE;
  v_existing sw_comms.message_misdirection_correction%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 message misdirection correction requires an authorised game role';
  END IF;
  IF p_misdirection_id IS NULL OR p_correction_message_id IS NULL
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_idempotency_key IS NULL
    OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 message misdirection correction';
  END IF;
  SELECT * INTO v_misdirection FROM sw_comms.message_misdirection m
  WHERE m.misdirection_id=p_misdirection_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 message misdirection record not found'; END IF;
  SELECT * INTO v_existing FROM sw_comms.message_misdirection_correction c
  WHERE c.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.misdirection_id<>p_misdirection_id
      OR v_existing.correction_message_id<>p_correction_message_id
      OR v_existing.actor_ref<>p_actor_ref
      OR v_existing.reason<>p_reason
      OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP11 message misdirection correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_misdirection_id,p_correction_message_id,true;
    RETURN;
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 corrective message linkage requires the current running player-present tick';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_comms.message_misdirection_correction c
    WHERE c.misdirection_id=p_misdirection_id
  ) THEN
    RAISE EXCEPTION 'BP11 message misdirection already has a corrective message';
  END IF;
  SELECT * INTO v_message FROM sw_comms.message m
  WHERE m.message_id=p_correction_message_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 corrective message not found'; END IF;
  IF NOT (v_misdirection.intended_recipient_ref=ANY(v_message.recipient_refs))
    OR v_misdirection.actual_recipient_ref=ANY(v_message.recipient_refs) THEN
    RAISE EXCEPTION 'BP11 corrective message must target the intended recipient and exclude the misdirected recipient';
  END IF;
  INSERT INTO sw_comms.message_misdirection_correction(
    misdirection_id,correction_message_id,actor_ref,effective_tick,
    reason,source_ref,idempotency_key
  ) VALUES (
    p_misdirection_id,p_correction_message_id,p_actor_ref,p_effective_tick,
    p_reason,p_source_ref,p_idempotency_key
  );
  INSERT INTO sw_comms.message_event(
    message_id,event_type,recipient_ref,actor_ref,effective_tick,
    source_ref,reason,idempotency_key,payload
  ) VALUES (
    v_misdirection.message_id,'MessageMisdeliveryCorrectionSent',
    v_misdirection.intended_recipient_ref,p_actor_ref,p_effective_tick,
    p_source_ref,p_reason,p_idempotency_key,
    jsonb_build_object(
      'misdirection_id',p_misdirection_id,
      'correction_message_id',p_correction_message_id,
      'actual_recipient_ref',v_misdirection.actual_recipient_ref
    )
  );
  RETURN QUERY SELECT p_misdirection_id,p_correction_message_id,false;
END
$correction$;

REVOKE ALL ON sw_comms.message_misdirection,sw_comms.message_misdirection_correction FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_comms.record_message_misdirection(uuid,text,text,text,bigint,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_comms.record_message_misdirection_correction(uuid,uuid,text,bigint,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.record_message_misdirection(uuid,text,text,text,bigint,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.record_message_misdirection_correction(uuid,uuid,text,bigint,text,text,text) TO sw_game_command;
COMMENT ON TABLE sw_comms.message_misdirection IS
 'Append-only BP11 disclosure incident for a message routed to an unintended recipient; the original receipt is retained and the recipient is flagged against acknowledgement.';
COMMENT ON TABLE sw_comms.message_misdirection_correction IS
 'Append-only proof that a separate corrective message was sent to the intended recipient and excluded the misdirected recipient.';

COMMIT;
