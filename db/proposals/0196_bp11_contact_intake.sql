-- BP11 durable text-first public contact intake ledger.
-- Disposable PostgreSQL validation only until a separate production release approval.
BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_comms;

CREATE TABLE sw_comms.contact (
  contact_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  channel_code text NOT NULL CHECK (channel_code IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  )),
  source_ref text NOT NULL CHECK (length(trim(source_ref)) BETWEEN 1 AND 200),
  received_tick bigint NOT NULL CHECK (received_tick >= 0),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  caller_person_ref text,
  caller_claim text,
  anonymous boolean NOT NULL DEFAULT false,
  callback_ref text,
  raw_location text,
  location_confidence text NOT NULL CHECK (location_confidence IN (
    'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
  )),
  canonical_location_ref text,
  body_text text,
  language_code text,
  accessibility_need text,
  test_contact boolean NOT NULL DEFAULT false,
  content_mode text NOT NULL DEFAULT 'text_only' CHECK (content_mode='text_only'),
  current_state text NOT NULL DEFAULT 'received' CHECK (current_state IN (
    'received','queued','answered','assessed','transfer_pending','transferred',
    'ended','abandoned','closed'
  )),
  priority smallint CHECK (priority BETWEEN 1 AND 5),
  category_code text,
  assessment_rationale text,
  policy_version text,
  command_fingerprint text NOT NULL CHECK (command_fingerprint ~ '^[0-9a-f]{64}$'),
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (NOT anonymous OR caller_person_ref IS NULL),
  CHECK (location_confidence <> 'canonical_exact' OR canonical_location_ref IS NOT NULL)
);

CREATE TABLE sw_comms.contact_event (
  contact_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contact_id uuid NOT NULL REFERENCES sw_comms.contact(contact_id),
  event_type text NOT NULL,
  prior_state text,
  resulting_state text NOT NULL,
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  reason text NOT NULL,
  idempotency_key text NOT NULL CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(contact_id,idempotency_key)
);

CREATE TABLE sw_comms.contact_access_event (
  access_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contact_id uuid REFERENCES sw_comms.contact(contact_id),
  resource_ref text NOT NULL,
  action_code text NOT NULL CHECK (action_code IN ('read','queue_read')),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

CREATE FUNCTION sw_comms.read_contact(
  p_contact_id uuid,p_actor_ref text,p_purpose text,
  p_effective_tick bigint,p_idempotency_key text
) RETURNS SETOF sw_comms.contact
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $read$
DECLARE
  v_existing sw_comms.contact_access_event%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact read requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]* FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

GRANT EXECUTE ON FUNCTION sw_comms.read_contact(uuid,text,text,bigint,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.read_contact_queue(text,text,bigint,text,integer) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;
),
  purpose text NOT NULL CHECK (length(trim(purpose)) BETWEEN 1 AND 300),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;

  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_contact_access_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact access history is append-only';
END
$guard$;

CREATE TRIGGER contact_access_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_access_mutation();

CREATE FUNCTION sw_comms.guard_contact_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;

    OR p_purpose IS NULL OR length(trim(p_purpose)) NOT BETWEEN 1 AND 300
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127} FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;
),
  purpose text NOT NULL CHECK (length(trim(purpose)) BETWEEN 1 AND 300),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;

  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_contact_access_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact access history is append-only';
END
$guard$;

CREATE TRIGGER contact_access_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_access_mutation();

CREATE FUNCTION sw_comms.guard_contact_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;
 THEN
    RAISE EXCEPTION 'invalid BP11 contact read request';
  END IF;
  SELECT * INTO v_existing FROM sw_comms.contact_access_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.contact_id IS DISTINCT FROM p_contact_id
      OR v_existing.action_code<>'read'
      OR v_existing.actor_ref<>p_actor_ref
      OR v_existing.purpose<>p_purpose
      OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 contact read idempotency conflict';
    END IF;
  ELSE
    INSERT INTO sw_comms.contact_access_event(
      contact_id,resource_ref,action_code,actor_ref,purpose,
      effective_tick,idempotency_key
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
  RETURN QUERY SELECT * FROM sw_comms.contact c
    WHERE c.contact_id=p_contact_id;
END
$read$;

CREATE FUNCTION sw_comms.read_contact_queue(
  p_actor_ref text,p_purpose text,p_effective_tick bigint,
  p_idempotency_key text,p_limit integer
) RETURNS SETOF sw_comms.contact
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $queue$
DECLARE
  v_existing sw_comms.contact_access_event%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact queue read requires an authorised game role';
  END IF;
  IF p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]* FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;
),
  purpose text NOT NULL CHECK (length(trim(purpose)) BETWEEN 1 AND 300),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;

  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_contact_access_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact access history is append-only';
END
$guard$;

CREATE TRIGGER contact_access_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_access_mutation();

CREATE FUNCTION sw_comms.guard_contact_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;

    OR p_purpose IS NULL OR length(trim(p_purpose)) NOT BETWEEN 1 AND 300
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127} FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;
),
  purpose text NOT NULL CHECK (length(trim(purpose)) BETWEEN 1 AND 300),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;

  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_contact_access_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact access history is append-only';
END
$guard$;

CREATE TRIGGER contact_access_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_access_mutation();

CREATE FUNCTION sw_comms.guard_contact_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;

    OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'invalid BP11 contact queue read request';
  END IF;
  SELECT * INTO v_existing FROM sw_comms.contact_access_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.contact_id IS NOT NULL
      OR v_existing.resource_ref<>'contact-queue'
      OR v_existing.action_code<>'queue_read'
      OR v_existing.actor_ref<>p_actor_ref
      OR v_existing.purpose<>p_purpose
      OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 contact queue read idempotency conflict';
    END IF;
  ELSE
    INSERT INTO sw_comms.contact_access_event(
      contact_id,resource_ref,action_code,actor_ref,purpose,
      effective_tick,idempotency_key
    ) VALUES (
      NULL,'contact-queue','queue_read',p_actor_ref,
      p_purpose,p_effective_tick,p_idempotency_key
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

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;
),
  purpose text NOT NULL CHECK (length(trim(purpose)) BETWEEN 1 AND 300),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;

  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_contact_access_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact access history is append-only';
END
$guard$;

CREATE TRIGGER contact_access_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_access_mutation();

CREATE FUNCTION sw_comms.guard_contact_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'BP11 contact records cannot be deleted';
  END IF;
  IF current_setting('sw_comms.writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 contact changes require the controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER contact_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.contact
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_contact_mutation();

CREATE FUNCTION sw_comms.reject_contact_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 contact event history is append-only';
END
$guard$;

CREATE TRIGGER contact_event_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_event_mutation();

CREATE FUNCTION sw_comms.create_contact(
  p_channel_code text,
  p_source_ref text,
  p_received_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_caller_person_ref text,
  p_caller_claim text,
  p_anonymous boolean,
  p_callback_ref text,
  p_raw_location text,
  p_location_confidence text,
  p_canonical_location_ref text,
  p_body_text text,
  p_language_code text,
  p_accessibility_need text,
  p_test_contact boolean,
  p_command_fingerprint text
) RETURNS TABLE(contact_id uuid,current_state text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE
  v_existing sw_comms.contact%ROWTYPE;
  v_contact_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact creation requires an authorised game role';
  END IF;
  IF p_channel_code NOT IN (
    'emergency_telephone','non_emergency_telephone','front_desk',
    'police_radio','registered_alarm','approved_digital_text',
    'interagency','officer_request','supervisor_instruction','system_alert'
  ) OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_received_tick IS NULL OR p_received_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_anonymous IS NULL OR p_test_contact IS NULL
    OR p_location_confidence NOT IN (
      'canonical_exact','supported_candidate','approximate','unresolved','conflicting'
    )
    OR (p_anonymous AND p_caller_person_ref IS NOT NULL)
    OR (p_location_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_command_fingerprint IS NULL OR p_command_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact definition';
  END IF;

  SELECT * INTO v_existing FROM sw_comms.contact
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact(
    channel_code,source_ref,received_tick,actor_ref,caller_person_ref,
    caller_claim,anonymous,callback_ref,raw_location,location_confidence,
    canonical_location_ref,body_text,language_code,accessibility_need,
    test_contact,command_fingerprint,idempotency_key
  ) VALUES (
    p_channel_code,p_source_ref,p_received_tick,p_actor_ref,p_caller_person_ref,
    p_caller_claim,p_anonymous,p_callback_ref,p_raw_location,p_location_confidence,
    p_canonical_location_ref,p_body_text,p_language_code,p_accessibility_need,
    p_test_contact,p_command_fingerprint,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.contact.contact_id INTO v_contact_id;

  IF v_contact_id IS NULL THEN
    SELECT * INTO v_existing FROM sw_comms.contact
    WHERE idempotency_key=p_idempotency_key;
    IF NOT FOUND OR v_existing.command_fingerprint<>p_command_fingerprint THEN
      RAISE EXCEPTION 'BP11 contact idempotency key conflicts with concurrent definition';
    END IF;
    RETURN QUERY SELECT v_existing.contact_id,v_existing.current_state,true;
    RETURN;
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    v_contact_id,'ContactReceived',NULL,'received',p_actor_ref,
    p_received_tick,'contact_received',p_idempotency_key,
    jsonb_build_object('channel_code',p_channel_code,'source_ref',p_source_ref,
                       'content_mode','text_only')
  );
  RETURN QUERY SELECT v_contact_id,'received'::text,false;
END
$create$;

CREATE FUNCTION sw_comms.transition_contact(
  p_contact_id uuid,
  p_expected_state text,
  p_event_type text,
  p_resulting_state text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(contact_id uuid,current_state text,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $transition$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact transition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_expected_state IS NULL OR p_event_type IS NULL
    OR p_resulting_state IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_payload IS NULL THEN
    RAISE EXCEPTION 'invalid BP11 contact transition';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>p_event_type OR v_event.resulting_state<>p_resulting_state
      OR v_event.actor_ref<>p_actor_ref OR v_event.reason<>p_reason
      OR v_event.payload<>p_payload THEN
      RAISE EXCEPTION 'BP11 contact transition idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_contact.current_state,v_event.contact_event_id,true;
    RETURN;
  END IF;

  IF v_contact.current_state<>p_expected_state THEN
    RAISE EXCEPTION 'BP11 contact state conflict: expected %, found %',
      p_expected_state,v_contact.current_state;
  END IF;

  IF NOT (
    (p_event_type='ContactQueued' AND p_expected_state='received' AND p_resulting_state='queued')
    OR (p_event_type='ContactAnswered' AND p_expected_state='queued' AND p_resulting_state='answered')
    OR (p_event_type='CallAssessed' AND p_expected_state='answered' AND p_resulting_state='assessed')
    OR (p_event_type='ContactTransferRequested' AND p_expected_state IN ('answered','assessed') AND p_resulting_state='transfer_pending')
    OR (p_event_type='ContactTransferAcknowledged' AND p_expected_state='transfer_pending' AND p_resulting_state='transferred')
    OR (p_event_type='ContactEnded' AND p_expected_state IN ('answered','assessed','transferred') AND p_resulting_state='ended')
    OR (p_event_type='ContactAbandoned' AND p_expected_state IN ('received','queued') AND p_resulting_state='abandoned')
    OR (p_event_type='ContactClosed' AND p_expected_state IN ('answered','assessed','transferred','ended') AND p_resulting_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='CallAssessed' THEN
    IF NOT (p_payload ? 'priority' AND (p_payload->>'priority')::integer BETWEEN 1 AND 5)
      OR NOT (p_payload ? 'category_code' AND length(trim(p_payload->>'category_code'))>0)
      OR NOT (p_payload ? 'policy_version' AND length(trim(p_payload->>'policy_version'))>0) THEN
      RAISE EXCEPTION 'BP11 assessment requires priority, category and policy version';
    END IF;
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET priority=(p_payload->>'priority')::smallint,
      category_code=p_payload->>'category_code',
      assessment_rationale=p_reason,
      policy_version=p_payload->>'policy_version',
      current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  ELSE
    PERFORM set_config('sw_comms.writer','on',true);
    UPDATE sw_comms.contact SET current_state=p_resulting_state
    WHERE contact.contact_id=p_contact_id;
    PERFORM set_config('sw_comms.writer','off',true);
  END IF;

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,p_event_type,p_expected_state,p_resulting_state,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key,p_payload
  ) RETURNING contact_event.contact_event_id INTO v_event_id;

  RETURN QUERY SELECT p_contact_id,p_resulting_state,v_event_id,false;
END
$transition$;

CREATE FUNCTION sw_comms.correct_contact_location(
  p_contact_id uuid,p_actor_ref text,p_raw_location text,p_confidence text,
  p_canonical_location_ref text,p_reason text,p_effective_tick bigint,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,versioned boolean,event_id bigint,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $location$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 location correction requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_raw_location IS NULL OR length(trim(p_raw_location))=0
    OR p_confidence NOT IN ('canonical_exact','supported_candidate','approximate','unresolved','conflicting')
    OR (p_confidence='canonical_exact' AND p_canonical_location_ref IS NULL)
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact location correction';
  END IF;
  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'LocationCorrected' OR v_event.actor_ref<>p_actor_ref
      OR v_event.reason<>p_reason
      OR v_event.payload<>jsonb_build_object(
        'raw_location',p_raw_location,'confidence',p_confidence,
        'canonical_location_ref',p_canonical_location_ref
      ) THEN
      RAISE EXCEPTION 'BP11 location correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,true,v_event.contact_event_id,true;
    RETURN;
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact SET raw_location=p_raw_location,
    location_confidence=p_confidence,
    canonical_location_ref=p_canonical_location_ref
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'LocationCorrected',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'raw_location',p_raw_location,'confidence',p_confidence,
      'canonical_location_ref',p_canonical_location_ref
    )
  ) RETURNING contact_event.contact_event_id INTO v_event_id;
  RETURN QUERY SELECT p_contact_id,true,v_event_id,false;
END
$location$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_comms TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.create_contact(text,text,bigint,text,text,text,text,boolean,text,text,text,text,text,text,text,boolean,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.transition_contact(uuid,text,text,text,text,bigint,text,text,jsonb) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_contact_location(uuid,text,text,text,text,text,bigint,text) TO sw_game_command;

COMMENT ON SCHEMA sw_comms IS 'BP11 emergency communications records. Text-only; no audio/bodycam payloads. BP11 command functions own contact chronology; BP38/BP39 own retention and recovery.';
COMMENT ON TABLE sw_comms.contact IS 'Canonical BP11 public contact record. Updates are restricted to controlled functions; no person identity is created by this table.';
COMMENT ON TABLE sw_comms.contact_event IS 'Append-only BP11 contact chronology. Original source, correction, state and actor history is retained.';

-- BP11 contact intake is text-only; audio/bodycam objects and player-created identities are excluded.
COMMIT;
