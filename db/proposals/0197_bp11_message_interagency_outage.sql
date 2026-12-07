-- BP11 text radio/message, interagency request and service outage ledgers.
-- No audio/bodycam media. Apply in disposable PostgreSQL for acceptance only.
-- Delivery, acknowledgement, interagency acceptance and outage recovery are distinct audited events.
BEGIN;

CREATE TABLE sw_comms.message (
  message_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  parent_message_id uuid REFERENCES sw_comms.message(message_id),
  channel_ref text NOT NULL,
  sender_ref text NOT NULL,
  recipient_refs text[] NOT NULL CHECK (cardinality(recipient_refs)>0),
  body_text text NOT NULL,
  content_mode text NOT NULL DEFAULT 'text_only' CHECK (content_mode='text_only'),
  priority smallint NOT NULL CHECK (priority BETWEEN 1 AND 5),
  access_class text NOT NULL,
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  delivery_state text NOT NULL DEFAULT 'sent' CHECK (delivery_state='sent'),
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_comms.message_recipient (
  message_id uuid NOT NULL REFERENCES sw_comms.message(message_id),
  recipient_ref text NOT NULL,
  delivery_state text NOT NULL DEFAULT 'pending' CHECK (delivery_state IN ('pending','received','failed','delayed','partial')),
  acknowledgement_state text NOT NULL DEFAULT 'pending' CHECK (acknowledgement_state IN ('pending','acknowledged')),
  received_tick bigint,
  acknowledged_tick bigint,
  PRIMARY KEY(message_id,recipient_ref)
);

CREATE TABLE sw_comms.message_event (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  message_id uuid NOT NULL REFERENCES sw_comms.message(message_id),
  event_type text NOT NULL,
  recipient_ref text,
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text,
  reason text NOT NULL,
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_comms.interagency_request (
  request_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  requester_ref text NOT NULL,
  service_ref text NOT NULL,
  request_text text NOT NULL,
  location_ref text,
  priority smallint NOT NULL CHECK (priority BETWEEN 1 AND 5),
  disclosed_refs jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(disclosed_refs)='array'),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  state text NOT NULL DEFAULT 'requested' CHECK (state IN ('requested','accepted','rejected')),
  eta text,
  responsibility_transferred boolean NOT NULL DEFAULT false,
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (eta IS NULL OR length(trim(eta))>0),
  CHECK (NOT responsibility_transferred OR state='accepted')
);

CREATE TABLE sw_comms.interagency_request_event (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  request_id uuid NOT NULL REFERENCES sw_comms.interagency_request(request_id),
  event_type text NOT NULL,
  prior_state text,
  resulting_state text NOT NULL,
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  recipient_ref text,
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  response_text text,
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_comms.service_outage (
  outage_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  service_code text NOT NULL,
  affected_scope text NOT NULL,
  source_ref text NOT NULL,
  impact_text text NOT NULL,
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  state text NOT NULL DEFAULT 'open' CHECK (state IN ('open','recovered')),
  confirmation_source_ref text,
  recovered_tick bigint,
  confirmer_ref text,
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK ((state='open' AND recovered_tick IS NULL AND confirmation_source_ref IS NULL)
      OR (state='recovered' AND recovered_tick IS NOT NULL AND confirmation_source_ref IS NOT NULL))
);

CREATE TABLE sw_comms.service_outage_event (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  outage_id uuid NOT NULL REFERENCES sw_comms.service_outage(outage_id),
  event_type text NOT NULL,
  prior_state text,
  resulting_state text NOT NULL,
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text,
  reason text NOT NULL,
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_message_event_mutation()
RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN RAISE EXCEPTION 'BP11 message event history is append-only'; END
$f$;
CREATE TRIGGER message_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.message_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_message_event_mutation();

CREATE FUNCTION sw_comms.reject_interagency_event_mutation()
RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN RAISE EXCEPTION 'BP11 interagency event history is append-only'; END
$f$;
CREATE TRIGGER interagency_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.interagency_request_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_interagency_event_mutation();

CREATE FUNCTION sw_comms.reject_outage_event_mutation()
RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN RAISE EXCEPTION 'BP11 outage event history is append-only'; END
$f$;
CREATE TRIGGER outage_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.service_outage_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_outage_event_mutation();

CREATE FUNCTION sw_comms.guard_message_mutation()
RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP11 messages cannot be deleted'; END IF;
  IF current_setting('sw_comms.message_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 message changes require controlled writer';
  END IF;
  RETURN NEW;
END
$f$;
CREATE TRIGGER message_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.message
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_message_mutation();

CREATE FUNCTION sw_comms.guard_interagency_mutation()
RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP11 interagency requests cannot be deleted'; END IF;
  IF current_setting('sw_comms.interagency_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 interagency changes require controlled writer';
  END IF;
  RETURN NEW;
END
$f$;
CREATE TRIGGER interagency_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.interagency_request
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_interagency_mutation();

CREATE FUNCTION sw_comms.guard_outage_mutation()
RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP11 outages cannot be deleted'; END IF;
  IF current_setting('sw_comms.outage_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 outage changes require controlled writer';
  END IF;
  RETURN NEW;
END
$f$;
CREATE TRIGGER outage_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.service_outage
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_outage_mutation();

CREATE FUNCTION sw_comms.send_message(
  p_channel_ref text,p_sender_ref text,p_recipient_refs text[],
  p_body_text text,p_priority smallint,p_access_class text,
  p_effective_tick bigint,p_idempotency_key text,p_actor_ref text
) RETURNS TABLE(message_id uuid,delivery_state text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $f$
DECLARE v_message sw_comms.message%ROWTYPE; v_id uuid; v_recipient text;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 message send role denied'; END IF;
  IF p_channel_ref IS NULL OR length(trim(p_channel_ref))=0
    OR p_sender_ref IS NULL OR length(trim(p_sender_ref))=0
    OR p_recipient_refs IS NULL OR cardinality(p_recipient_refs)=0
    OR cardinality(p_recipient_refs)<>(SELECT count(DISTINCT x) FROM unnest(p_recipient_refs) x)
    OR EXISTS(SELECT 1 FROM unnest(p_recipient_refs) x WHERE x IS NULL OR length(trim(x))=0)
    OR p_body_text IS NULL OR length(trim(p_body_text))=0 OR length(p_body_text)>4000
    OR p_priority NOT BETWEEN 1 AND 5
    OR p_access_class IS NULL OR length(trim(p_access_class))=0
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 text message';
  END IF;
  SELECT * INTO v_message FROM sw_comms.message WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_message.channel_ref<>p_channel_ref OR v_message.sender_ref<>p_sender_ref
      OR v_message.recipient_refs<>p_recipient_refs OR v_message.body_text<>p_body_text
      OR v_message.priority<>p_priority OR v_message.access_class<>p_access_class
      OR v_message.actor_ref<>p_actor_ref THEN
      RAISE EXCEPTION 'BP11 message idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_message.message_id,'sent'::text,true; RETURN;
  END IF;
  INSERT INTO sw_comms.message(channel_ref,sender_ref,recipient_refs,body_text,
    priority,access_class,effective_tick,actor_ref,idempotency_key)
  VALUES(p_channel_ref,p_sender_ref,p_recipient_refs,p_body_text,p_priority,
    p_access_class,p_effective_tick,p_actor_ref,p_idempotency_key)
  ON CONFLICT(idempotency_key) DO NOTHING RETURNING sw_comms.message.message_id INTO v_id;
  IF v_id IS NULL THEN
    SELECT * INTO v_message FROM sw_comms.message WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_message.channel_ref<>p_channel_ref OR v_message.sender_ref<>p_sender_ref
      OR v_message.recipient_refs<>p_recipient_refs OR v_message.body_text<>p_body_text
      OR v_message.priority<>p_priority OR v_message.access_class<>p_access_class
      OR v_message.actor_ref<>p_actor_ref THEN RAISE EXCEPTION 'BP11 concurrent message idempotency conflict'; END IF;
    RETURN QUERY SELECT v_message.message_id,'sent'::text,true; RETURN;
  END IF;
  FOREACH v_recipient IN ARRAY p_recipient_refs LOOP
    INSERT INTO sw_comms.message_recipient(message_id,recipient_ref) VALUES(v_id,v_recipient);
  END LOOP;
  INSERT INTO sw_comms.message_event(message_id,event_type,actor_ref,effective_tick,
    reason,idempotency_key,payload)
  VALUES(v_id,'MessageSent',p_actor_ref,p_effective_tick,'message sent',p_idempotency_key,
    jsonb_build_object('channel_ref',p_channel_ref,'recipient_count',cardinality(p_recipient_refs),'content_mode','text_only'));
  RETURN QUERY SELECT v_id,'sent'::text,false;
END
$f$;

CREATE FUNCTION sw_comms.record_message_delivery(
  p_message_id uuid,p_recipient_ref text,p_delivery_state text,
  p_effective_tick bigint,p_source_ref text,p_idempotency_key text,p_actor_ref text
) RETURNS TABLE(message_id uuid,delivery_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $f$
DECLARE v_rec sw_comms.message_recipient%ROWTYPE; v_event sw_comms.message_event%ROWTYPE; v_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 delivery role denied'; END IF;
  IF p_message_id IS NULL OR p_recipient_ref IS NULL OR length(trim(p_recipient_ref))=0
    OR p_delivery_state NOT IN ('received','failed','delayed','partial')
    OR p_effective_tick IS NULL OR p_effective_tick<0 OR p_source_ref IS NULL
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 message delivery update';
  END IF;
  SELECT * INTO v_rec FROM sw_comms.message_recipient mr
  WHERE mr.message_id=p_message_id AND mr.recipient_ref=p_recipient_ref FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 message recipient not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.message_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.message_id<>p_message_id OR v_event.event_type<>'MessageDeliveryUpdated'
      OR v_event.recipient_ref<>p_recipient_ref OR v_event.payload->>'delivery_state'<>p_delivery_state
      OR v_event.actor_ref<>p_actor_ref THEN RAISE EXCEPTION 'BP11 delivery idempotency conflict'; END IF;
    RETURN QUERY SELECT p_message_id,p_delivery_state,v_event.event_id,true; RETURN;
  END IF;
  IF p_delivery_state='received' AND v_rec.disclosure_flagged THEN
    RAISE EXCEPTION 'BP11 misdirected recipient cannot be recorded as an authorised receipt';
  END IF;
  UPDATE sw_comms.message_recipient mr SET delivery_state=p_delivery_state,
    received_tick=CASE WHEN p_delivery_state='received' THEN p_effective_tick ELSE mr.received_tick END
  WHERE mr.message_id=p_message_id AND mr.recipient_ref=p_recipient_ref;
  INSERT INTO sw_comms.message_event(message_id,event_type,recipient_ref,actor_ref,
    effective_tick,source_ref,reason,idempotency_key,payload)
  VALUES(p_message_id,'MessageDeliveryUpdated',p_recipient_ref,p_actor_ref,
    p_effective_tick,p_source_ref,'delivery state updated',p_idempotency_key,
    jsonb_build_object('delivery_state',p_delivery_state))
  RETURNING sw_comms.message_event.event_id INTO v_id;
  RETURN QUERY SELECT p_message_id,p_delivery_state,v_id,false;
END
$f$;

CREATE FUNCTION sw_comms.acknowledge_message(
  p_message_id uuid,p_recipient_ref text,p_effective_tick bigint,
  p_acknowledgement_text text,p_idempotency_key text,p_actor_ref text
) RETURNS TABLE(message_id uuid,state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $f$
DECLARE v_rec sw_comms.message_recipient%ROWTYPE; v_event sw_comms.message_event%ROWTYPE; v_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 acknowledgement role denied'; END IF;
  SELECT * INTO v_rec FROM sw_comms.message_recipient mr
  WHERE mr.message_id=p_message_id AND mr.recipient_ref=p_recipient_ref FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP11 message recipient not found';
  END IF;
  IF v_rec.delivery_state<>'received' THEN
    RAISE EXCEPTION 'BP11 message acknowledgement requires confirmed receipt';
  END IF;
  SELECT * INTO v_event FROM sw_comms.message_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.message_id<>p_message_id OR v_event.event_type<>'MessageAcknowledged'
      OR v_event.recipient_ref<>p_recipient_ref OR v_event.actor_ref<>p_actor_ref THEN
      RAISE EXCEPTION 'BP11 acknowledgement idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_message_id,'acknowledged'::text,v_event.event_id,true; RETURN;
  END IF;
  IF v_rec.disclosure_flagged THEN
    RAISE EXCEPTION 'BP11 misdirected recipient cannot acknowledge the message';
  END IF;
  IF p_effective_tick IS NULL OR p_effective_tick<0 OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 message acknowledgement';
  END IF;
  UPDATE sw_comms.message_recipient mr SET acknowledgement_state='acknowledged',
    acknowledged_tick=p_effective_tick
  WHERE mr.message_id=p_message_id AND mr.recipient_ref=p_recipient_ref;
  INSERT INTO sw_comms.message_event(message_id,event_type,recipient_ref,actor_ref,
    effective_tick,reason,idempotency_key,payload)
  VALUES(p_message_id,'MessageAcknowledged',p_recipient_ref,p_actor_ref,
    p_effective_tick,'recipient acknowledged',p_idempotency_key,
    jsonb_build_object('acknowledgement_text',p_acknowledgement_text))
  RETURNING sw_comms.message_event.event_id INTO v_id;
  RETURN QUERY SELECT p_message_id,'acknowledged'::text,v_id,false;
END
$f$;

CREATE FUNCTION sw_comms.relay_message(
  p_parent_message_id uuid,p_relay_actor_ref text,p_channel_ref text,
  p_recipient_refs text[],p_effective_tick bigint,p_idempotency_key text,
  p_actor_ref text
) RETURNS TABLE(message_id uuid,parent_message_id uuid,delivery_state text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $f$
DECLARE v_parent sw_comms.message%ROWTYPE; v_child uuid; v_existing sw_comms.message%ROWTYPE; v_recipient text;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 relay role denied'; END IF;
  SELECT * INTO v_parent FROM sw_comms.message WHERE message.message_id=p_parent_message_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 parent message not found'; END IF;
  IF p_relay_actor_ref IS NULL OR length(trim(p_relay_actor_ref))=0
    OR p_channel_ref IS NULL OR length(trim(p_channel_ref))=0
    OR p_recipient_refs IS NULL OR cardinality(p_recipient_refs)=0
    OR cardinality(p_recipient_refs)<>(SELECT count(DISTINCT x) FROM unnest(p_recipient_refs) x)
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 relay request';
  END IF;
  SELECT * INTO v_existing FROM sw_comms.message WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.parent_message_id<>p_parent_message_id OR v_existing.channel_ref<>p_channel_ref
      OR v_existing.recipient_refs<>p_recipient_refs OR v_existing.actor_ref<>p_actor_ref THEN
      RAISE EXCEPTION 'BP11 relay idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.message_id,p_parent_message_id,'sent'::text,true; RETURN;
  END IF;
  INSERT INTO sw_comms.message(parent_message_id,channel_ref,sender_ref,recipient_refs,
    body_text,priority,access_class,effective_tick,actor_ref,idempotency_key)
  VALUES(p_parent_message_id,p_channel_ref,p_relay_actor_ref,p_recipient_refs,
    v_parent.body_text,v_parent.priority,v_parent.access_class,p_effective_tick,
    p_actor_ref,p_idempotency_key)
  RETURNING sw_comms.message.message_id INTO v_child;
  FOREACH v_recipient IN ARRAY p_recipient_refs LOOP
    INSERT INTO sw_comms.message_recipient(message_id,recipient_ref) VALUES(v_child,v_recipient);
  END LOOP;
  INSERT INTO sw_comms.message_event(message_id,event_type,actor_ref,effective_tick,
    reason,idempotency_key,payload)
  VALUES(v_child,'MessageRelayed',p_actor_ref,p_effective_tick,'message relayed',
    p_idempotency_key,jsonb_build_object('parent_message_id',p_parent_message_id,
    'relay_actor_ref',p_relay_actor_ref));
  RETURN QUERY SELECT v_child,p_parent_message_id,'sent'::text,false;
END
$f$;

CREATE FUNCTION sw_comms.create_interagency_request(
  p_requester_ref text,p_service_ref text,p_request_text text,p_location_ref text,
  p_priority smallint,p_disclosed_refs jsonb,p_effective_tick bigint,
  p_idempotency_key text,p_actor_ref text
) RETURNS TABLE(request_id uuid,state text,eta text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $f$
DECLARE v_req sw_comms.interagency_request%ROWTYPE; v_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 interagency request role denied'; END IF;
  IF p_requester_ref IS NULL OR p_service_ref IS NULL OR p_request_text IS NULL
    OR length(trim(p_request_text))=0 OR p_priority NOT BETWEEN 1 AND 5
    OR p_disclosed_refs IS NULL OR jsonb_typeof(p_disclosed_refs)<>'array'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 interagency request';
  END IF;
  SELECT * INTO v_req FROM sw_comms.interagency_request WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_req.requester_ref<>p_requester_ref OR v_req.service_ref<>p_service_ref
      OR v_req.request_text<>p_request_text OR v_req.disclosed_refs<>p_disclosed_refs
      OR v_req.actor_ref<>p_actor_ref THEN RAISE EXCEPTION 'BP11 interagency idempotency conflict'; END IF;
    RETURN QUERY SELECT v_req.request_id,v_req.state,v_req.eta,true; RETURN;
  END IF;
  INSERT INTO sw_comms.interagency_request(requester_ref,service_ref,request_text,
    location_ref,priority,disclosed_refs,effective_tick,actor_ref,idempotency_key)
  VALUES(p_requester_ref,p_service_ref,p_request_text,p_location_ref,p_priority,
    p_disclosed_refs,p_effective_tick,p_actor_ref,p_idempotency_key)
  ON CONFLICT(idempotency_key) DO NOTHING RETURNING sw_comms.interagency_request.request_id INTO v_id;
  IF v_id IS NULL THEN
    SELECT * INTO v_req FROM sw_comms.interagency_request WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_req.requester_ref<>p_requester_ref OR v_req.service_ref<>p_service_ref
      OR v_req.request_text<>p_request_text OR v_req.disclosed_refs<>p_disclosed_refs
      OR v_req.actor_ref<>p_actor_ref THEN RAISE EXCEPTION 'BP11 concurrent interagency idempotency conflict'; END IF;
    RETURN QUERY SELECT v_req.request_id,v_req.state,v_req.eta,true; RETURN;
  END IF;
  INSERT INTO sw_comms.interagency_request_event(request_id,event_type,resulting_state,
    actor_ref,effective_tick,response_text,idempotency_key)
  VALUES(v_id,'InteragencyRequestSent','requested',p_actor_ref,p_effective_tick,
    p_request_text,p_idempotency_key);
  RETURN QUERY SELECT v_id,'requested'::text,NULL::text,false;
END
$f$;

CREATE FUNCTION sw_comms.transition_interagency_request(
  p_request_id uuid,p_expected_state text,p_event_type text,p_recipient_ref text,
  p_effective_tick bigint,p_response_text text,p_idempotency_key text,p_actor_ref text
) RETURNS TABLE(request_id uuid,state text,responsibility_transfers boolean,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $f$
DECLARE v_req sw_comms.interagency_request%ROWTYPE; v_event sw_comms.interagency_request_event%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 interagency transition role denied'; END IF;
  SELECT * INTO v_req FROM sw_comms.interagency_request ir WHERE ir.request_id=p_request_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 interagency request not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.interagency_request_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.request_id<>p_request_id OR v_event.event_type<>p_event_type
      OR v_event.actor_ref<>p_actor_ref OR v_event.recipient_ref<>p_recipient_ref THEN
      RAISE EXCEPTION 'BP11 interagency transition idempotency conflict'; END IF;
    RETURN QUERY SELECT p_request_id,v_req.state,v_req.responsibility_transferred,true; RETURN;
  END IF;
  IF v_req.state<>p_expected_state OR p_expected_state<>'requested'
    OR NOT ((p_event_type='InteragencyRequestAcknowledged') OR (p_event_type='InteragencyRequestRejected'))
    OR p_recipient_ref IS NULL OR length(trim(p_recipient_ref))=0
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_response_text IS NULL OR length(trim(p_response_text))=0
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 interagency response';
  END IF;
  PERFORM set_config('sw_comms.interagency_writer','on',true);
  UPDATE sw_comms.interagency_request ir SET
    state=CASE WHEN p_event_type='InteragencyRequestAcknowledged' THEN 'accepted' ELSE 'rejected' END,
    responsibility_transferred=(p_event_type='InteragencyRequestAcknowledged')
  WHERE ir.request_id=p_request_id;
  PERFORM set_config('sw_comms.interagency_writer','off',true);
  INSERT INTO sw_comms.interagency_request_event(request_id,event_type,prior_state,
    resulting_state,actor_ref,recipient_ref,effective_tick,response_text,idempotency_key)
  VALUES(p_request_id,p_event_type,'requested',
    CASE WHEN p_event_type='InteragencyRequestAcknowledged' THEN 'accepted' ELSE 'rejected' END,
    p_actor_ref,p_recipient_ref,p_effective_tick,p_response_text,p_idempotency_key);
  RETURN QUERY SELECT p_request_id,
    CASE WHEN p_event_type='InteragencyRequestAcknowledged' THEN 'accepted'::text ELSE 'rejected'::text END,
    (p_event_type='InteragencyRequestAcknowledged'),false;
END
$f$;

CREATE FUNCTION sw_comms.record_service_outage(
  p_service_code text,p_affected_scope text,p_source_ref text,p_impact_text text,
  p_effective_tick bigint,p_idempotency_key text,p_actor_ref text
) RETURNS TABLE(outage_id uuid,state text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $f$
DECLARE v_outage sw_comms.service_outage%ROWTYPE; v_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 outage role denied'; END IF;
  IF p_service_code IS NULL OR p_affected_scope IS NULL OR p_source_ref IS NULL
    OR p_impact_text IS NULL OR length(trim(p_impact_text))=0
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 service outage';
  END IF;
  SELECT * INTO v_outage FROM sw_comms.service_outage WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_outage.service_code<>p_service_code OR v_outage.affected_scope<>p_affected_scope
      OR v_outage.source_ref<>p_source_ref OR v_outage.impact_text<>p_impact_text
      OR v_outage.actor_ref<>p_actor_ref THEN RAISE EXCEPTION 'BP11 outage idempotency conflict'; END IF;
    RETURN QUERY SELECT v_outage.outage_id,v_outage.state,true; RETURN;
  END IF;
  INSERT INTO sw_comms.service_outage(service_code,affected_scope,source_ref,impact_text,
    effective_tick,actor_ref,idempotency_key)
  VALUES(p_service_code,p_affected_scope,p_source_ref,p_impact_text,
    p_effective_tick,p_actor_ref,p_idempotency_key)
  ON CONFLICT(idempotency_key) DO NOTHING RETURNING sw_comms.service_outage.outage_id INTO v_id;
  IF v_id IS NULL THEN
    SELECT * INTO v_outage FROM sw_comms.service_outage WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_outage.service_code<>p_service_code OR v_outage.affected_scope<>p_affected_scope
      OR v_outage.source_ref<>p_source_ref OR v_outage.impact_text<>p_impact_text
      OR v_outage.actor_ref<>p_actor_ref THEN RAISE EXCEPTION 'BP11 concurrent outage idempotency conflict'; END IF;
    RETURN QUERY SELECT v_outage.outage_id,v_outage.state,true; RETURN;
  END IF;
  INSERT INTO sw_comms.service_outage_event(outage_id,event_type,resulting_state,
    actor_ref,effective_tick,source_ref,reason,idempotency_key)
  VALUES(v_id,'ServiceOutageDetected','open',p_actor_ref,p_effective_tick,
    p_source_ref,p_impact_text,p_idempotency_key);
  RETURN QUERY SELECT v_id,'open'::text,false;
END
$f$;

CREATE FUNCTION sw_comms.confirm_service_recovery(
  p_outage_id uuid,p_confirmer_ref text,p_confirmation_source_ref text,
  p_effective_tick bigint,p_idempotency_key text,p_actor_ref text
) RETURNS TABLE(outage_id uuid,state text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $f$
DECLARE v_outage sw_comms.service_outage%ROWTYPE; v_event sw_comms.service_outage_event%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 recovery role denied'; END IF;
  SELECT * INTO v_outage FROM sw_comms.service_outage so WHERE so.outage_id=p_outage_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 outage not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.service_outage_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.outage_id<>p_outage_id OR v_event.event_type<>'ServiceOutageRecovered'
      OR v_event.actor_ref<>p_actor_ref OR v_event.source_ref<>p_confirmation_source_ref THEN
      RAISE EXCEPTION 'BP11 outage recovery idempotency conflict'; END IF;
    RETURN QUERY SELECT p_outage_id,v_outage.state,true; RETURN;
  END IF;
  IF v_outage.state<>'open' OR p_confirmer_ref IS NULL OR length(trim(p_confirmer_ref))=0
    OR p_confirmation_source_ref IS NULL OR length(trim(p_confirmation_source_ref))=0
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 outage recovery confirmation';
  END IF;
  PERFORM set_config('sw_comms.outage_writer','on',true);
  UPDATE sw_comms.service_outage so SET state='recovered',
    confirmation_source_ref=p_confirmation_source_ref,
    recovered_tick=p_effective_tick,confirmer_ref=p_confirmer_ref
  WHERE so.outage_id=p_outage_id;
  PERFORM set_config('sw_comms.outage_writer','off',true);
  INSERT INTO sw_comms.service_outage_event(outage_id,event_type,prior_state,
    resulting_state,actor_ref,effective_tick,source_ref,reason,idempotency_key)
  VALUES(p_outage_id,'ServiceOutageRecovered','open','recovered',p_actor_ref,
    p_effective_tick,p_confirmation_source_ref,'recovery confirmed',p_idempotency_key);
  RETURN QUERY SELECT p_outage_id,'recovered'::text,false;
END
$f$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.send_message(text,text,text[],text,smallint,text,bigint,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.record_message_delivery(uuid,text,text,bigint,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.acknowledge_message(uuid,text,bigint,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.relay_message(uuid,text,text,text[],bigint,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_interagency_request(text,text,text,text,smallint,jsonb,bigint,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_interagency_request(uuid,text,text,text,bigint,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.record_service_outage(text,text,text,text,bigint,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.confirm_service_recovery(uuid,text,text,bigint,text,text) TO sw_game_command;

COMMENT ON TABLE sw_comms.message IS 'BP11 text-only communications message. Sent, delivery, receipt and acknowledgement are distinct.';
COMMENT ON TABLE sw_comms.interagency_request IS 'BP11 request/acceptance lifecycle; no ETA or responsibility transfer is inferred.';
COMMENT ON TABLE sw_comms.service_outage IS 'BP11 service outage and confirmed recovery chronology; recovery requires a source.';
COMMIT;
