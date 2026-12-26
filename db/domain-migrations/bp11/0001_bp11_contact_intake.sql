-- BP11 durable text-first public contact intake ledger.
-- Disposable PostgreSQL validation only until a separate production release approval.
BEGIN;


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
  v_conflicted_actor text;
  v_replacement_actor text;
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
    OR (p_event_type IN ('ContactTranslationRecorded','ContactSensitiveSourceMarked','OperatorConflictDeclared','OperatorRecusalAcknowledged') AND p_expected_state=p_resulting_state AND p_expected_state IN ('answered','assessed','transferred'))
  ) THEN
    RAISE EXCEPTION 'invalid BP11 contact lifecycle transition';
  END IF;

  IF p_event_type='ContactTranslationRecorded' THEN
    IF length(btrim(coalesce(p_payload->>'source_language_code',''))) NOT BETWEEN 2 AND 20
      OR length(btrim(coalesce(p_payload->>'target_language_code',''))) NOT BETWEEN 2 AND 20
      OR p_payload->>'source_language_code'=p_payload->>'target_language_code'
      OR length(btrim(coalesce(p_payload->>'translated_text',''))) NOT BETWEEN 1 AND 8000
      OR length(btrim(coalesce(p_payload->>'translator_ref',''))) NOT BETWEEN 3 AND 200
      OR coalesce(p_payload->>'translation_method','') NOT IN ('human_interpreter','approved_translation_service','machine_unverified')
      OR coalesce(p_payload->>'confidence','') NOT IN ('verified','high','medium','low','unverified')
      OR length(btrim(coalesce(p_payload->>'source_ref',''))) NOT BETWEEN 3 AND 200 THEN
      RAISE EXCEPTION 'BP11 translation record requires text, language, translator, method, confidence and source provenance';
    END IF;
  ELSIF p_event_type='ContactSensitiveSourceMarked' THEN
    IF coalesce(p_payload->>'sensitivity_code','') NOT IN ('sensitive','protected_source','restricted')
      OR length(btrim(coalesce(p_payload->>'handling_instruction',''))) NOT BETWEEN 10 AND 500
      OR length(btrim(coalesce(p_payload->>'source_ref',''))) NOT BETWEEN 3 AND 200 THEN
      RAISE EXCEPTION 'BP11 sensitive-source marking requires classification, handling instruction and source provenance';
    END IF;
  ELSIF p_event_type='OperatorConflictDeclared' THEN
    IF coalesce(p_payload->>'conflict_kind','') NOT IN ('personal_relationship','financial_interest','prior_involvement','other')
      OR length(btrim(coalesce(p_payload->>'conflict_subject_ref',''))) NOT BETWEEN 3 AND 200
      OR coalesce((p_payload->>'recusal_required')::boolean,false) IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'BP11 operator conflict requires a classified conflict and mandatory recusal';
    END IF;
  ELSIF p_event_type='OperatorRecusalAcknowledged' THEN
    IF length(btrim(coalesce(p_payload->>'recused_operator_ref',''))) NOT BETWEEN 3 AND 200
      OR p_payload->>'replacement_operator_ref' IS DISTINCT FROM p_actor_ref
      OR length(btrim(coalesce(p_payload->>'oversight_ref',''))) NOT BETWEEN 3 AND 200
      OR p_payload->>'recused_operator_ref'=p_actor_ref
      OR NOT EXISTS (
        SELECT 1 FROM sw_comms.contact_event conflict
        WHERE conflict.contact_id=p_contact_id
          AND conflict.event_type='OperatorConflictDeclared'
          AND conflict.actor_ref=p_payload->>'recused_operator_ref'
          AND NOT EXISTS (
            SELECT 1 FROM sw_comms.contact_event prior_recusal
            WHERE prior_recusal.contact_id=p_contact_id
              AND prior_recusal.event_type='OperatorRecusalAcknowledged'
              AND prior_recusal.payload->>'recused_operator_ref'=conflict.actor_ref
              AND prior_recusal.contact_event_id>conflict.contact_event_id
          )
      ) THEN
      RAISE EXCEPTION 'BP11 recusal acknowledgement requires a conflicted operator, distinct replacement and oversight reference';
    END IF;
  END IF;

  IF p_event_type NOT IN ('OperatorConflictDeclared','OperatorRecusalAcknowledged') THEN
    SELECT conflict.actor_ref,recusal.payload->>'replacement_operator_ref'
    INTO v_conflicted_actor,v_replacement_actor
    FROM sw_comms.contact_event conflict
    LEFT JOIN LATERAL (
      SELECT r.payload
      FROM sw_comms.contact_event r
      WHERE r.contact_id=p_contact_id
        AND r.event_type='OperatorRecusalAcknowledged'
        AND r.payload->>'recused_operator_ref'=conflict.actor_ref
        AND r.contact_event_id>conflict.contact_event_id
      ORDER BY r.contact_event_id DESC LIMIT 1
    ) recusal ON true
    WHERE conflict.contact_id=p_contact_id
      AND conflict.event_type='OperatorConflictDeclared'
    ORDER BY conflict.contact_event_id DESC LIMIT 1;
    IF FOUND THEN
      IF v_replacement_actor IS NULL THEN
        RAISE EXCEPTION 'BP11 operator conflict requires an acknowledged recusal before contact work continues';
      ELSIF p_actor_ref<>v_replacement_actor THEN
        RAISE EXCEPTION 'BP11 only the acknowledged replacement operator may continue this contact';
      END IF;
    END IF;
  END IF;
  IF p_event_type='ContactClosed' THEN
    IF coalesce(p_payload->>'disposition_code','') NOT IN (
      'resolved','referred','duplicate_linked','no_further_action','cancelled'
    ) THEN
      RAISE EXCEPTION 'BP11 contact closure requires a recognised disposition';
    END IF;
    IF p_payload->>'disposition_code'='referred'
       AND length(btrim(coalesce(p_payload->>'referral_owner_ref','')))=0 THEN
      RAISE EXCEPTION 'BP11 referred contact closure requires an accountable receiving owner';
    END IF;
    IF p_payload->>'disposition_code'='duplicate_linked' THEN
      IF to_regclass('sw_comms.contact_incident_link') IS NULL
         OR NOT EXISTS (
           SELECT 1 FROM pg_catalog.pg_class c
           JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
           WHERE n.nspname='sw_incident' AND c.relname='incident'
         ) THEN
        RAISE EXCEPTION 'BP12 incident owner is not installed; duplicate linkage is unavailable';
      END IF;
      IF (
         length(btrim(coalesce(p_payload->>'linked_incident_ref',''))) NOT BETWEEN 1 AND 200
         OR NOT EXISTS (
           SELECT 1
           FROM sw_comms.contact_incident_link duplicate_link
           JOIN sw_incident.incident canonical_incident
             ON canonical_incident.incident_id=duplicate_link.incident_id
           WHERE duplicate_link.contact_id=p_contact_id
             AND duplicate_link.link_type='duplicate'
             AND p_payload->>'linked_incident_ref'=
                 'SWI-'||lpad(canonical_incident.incident_id::text,7,'0')
         )
       ) THEN
      RAISE EXCEPTION 'BP11 duplicate closure requires an existing canonical BP12 duplicate link for this contact';
    END IF;
    END IF;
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
