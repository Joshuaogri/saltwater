-- BP11 text-only record/version/access/export ledger.
-- BP11 text-record lifecycle remains text-only; BP38/BP39 own retention and recovery policy.
-- BP38/BP39 remain authoritative for retention and recovery policy; this
-- proposal never invents an expiry period and never deletes text records.
BEGIN;

CREATE TABLE sw_comms.text_record (
  text_record_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_ref text NOT NULL,
  source_type text NOT NULL,
  text_kind text NOT NULL CHECK (text_kind IN (
    'caller_supplied_text','exact_quote','operator_summary',
    'radio_message','machine_transcript','external_transcript'
  )),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  speaker_ref text,
  speaker_claim text,
  speaker_confidence text NOT NULL CHECK (speaker_confidence IN ('identified','claimed','uncertain','unknown')),
  language_code text,
  access_class text NOT NULL,
  created_tick bigint NOT NULL CHECK (created_tick>=0),
  current_version integer NOT NULL DEFAULT 1 CHECK (current_version>=1),
  content_mode text NOT NULL DEFAULT 'text_only' CHECK (content_mode='text_only'),
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_comms.text_record_version (
  version_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  text_record_id uuid NOT NULL REFERENCES sw_comms.text_record(text_record_id),
  version_number integer NOT NULL CHECK (version_number>=1),
  content_text text NOT NULL CHECK (length(trim(content_text)) BETWEEN 1 AND 8000),
  editor_ref text NOT NULL CHECK (editor_ref ~ '^officer-person:[1-9][0-9]*$'),
  reason text NOT NULL,
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(text_record_id,version_number)
);

CREATE TABLE sw_comms.text_record_access_event (
  access_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  text_record_id uuid NOT NULL REFERENCES sw_comms.text_record(text_record_id),
  action_code text NOT NULL CHECK (action_code IN ('read','retention_read')),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  purpose text NOT NULL,
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_comms.text_record_export_event (
  export_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  text_record_id uuid NOT NULL REFERENCES sw_comms.text_record(text_record_id),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  purpose text NOT NULL,
  recipient_ref text NOT NULL,
  export_format text NOT NULL CHECK (export_format IN ('plain_text','json')),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  idempotency_key text NOT NULL UNIQUE CHECK (idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.guard_text_record_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP11 text records cannot be deleted by this interface'; END IF;
  IF current_setting('sw_comms.text_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP11 text record changes require controlled writer';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER text_record_controlled_update
BEFORE UPDATE OR DELETE ON sw_comms.text_record
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_text_record_mutation();

CREATE FUNCTION sw_comms.reject_text_record_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP11 text record history is append-only'; END
$guard$;
CREATE TRIGGER text_record_version_append_only
BEFORE UPDATE OR DELETE ON sw_comms.text_record_version
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_text_record_history_mutation();
CREATE TRIGGER text_record_access_append_only
BEFORE UPDATE OR DELETE ON sw_comms.text_record_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_text_record_history_mutation();
CREATE TRIGGER text_record_export_append_only
BEFORE UPDATE OR DELETE ON sw_comms.text_record_export_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_text_record_history_mutation();

CREATE FUNCTION sw_comms.create_text_record(
  p_source_ref text,p_source_type text,p_text_kind text,p_content_text text,
  p_actor_ref text,p_effective_tick bigint,p_idempotency_key text,
  p_speaker_ref text,p_speaker_claim text,p_speaker_confidence text,
  p_language_code text,p_access_class text
) RETURNS TABLE(text_record_id uuid,version integer,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $create$
DECLARE v_record sw_comms.text_record%ROWTYPE; v_initial sw_comms.text_record_version%ROWTYPE; v_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 text record creation role denied';
  END IF;
  IF p_source_ref IS NULL OR length(trim(p_source_ref))=0
    OR p_source_type IS NULL OR length(trim(p_source_type))=0
    OR p_text_kind NOT IN ('caller_supplied_text','exact_quote','operator_summary','radio_message','machine_transcript','external_transcript')
    OR p_content_text IS NULL OR length(trim(p_content_text)) NOT BETWEEN 1 AND 8000
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_speaker_confidence NOT IN ('identified','claimed','uncertain','unknown')
    OR p_access_class IS NULL OR length(trim(p_access_class))=0 THEN
    RAISE EXCEPTION 'invalid BP11 text record';
  END IF;
  SELECT * INTO v_record FROM sw_comms.text_record tr WHERE tr.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    SELECT * INTO v_initial FROM sw_comms.text_record_version tv
    WHERE tv.text_record_id=v_record.text_record_id AND tv.version_number=1;
    IF v_record.source_ref<>p_source_ref OR v_record.source_type<>p_source_type
      OR v_record.text_kind<>p_text_kind OR v_record.actor_ref<>p_actor_ref
      OR v_record.speaker_ref IS DISTINCT FROM p_speaker_ref
      OR v_record.speaker_claim IS DISTINCT FROM p_speaker_claim
      OR v_record.speaker_confidence<>p_speaker_confidence
      OR v_record.language_code IS DISTINCT FROM p_language_code
      OR v_record.access_class<>p_access_class
      OR v_record.created_tick<>p_effective_tick
      OR v_initial.content_text<>p_content_text THEN
      RAISE EXCEPTION 'BP11 text record idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_record.text_record_id,v_record.current_version,true; RETURN;
  END IF;
  INSERT INTO sw_comms.text_record(
    source_ref,source_type,text_kind,actor_ref,speaker_ref,speaker_claim,
    speaker_confidence,language_code,access_class,created_tick,idempotency_key
  ) VALUES (
    p_source_ref,p_source_type,p_text_kind,p_actor_ref,p_speaker_ref,p_speaker_claim,
    p_speaker_confidence,p_language_code,p_access_class,p_effective_tick,p_idempotency_key
  ) ON CONFLICT(idempotency_key) DO NOTHING
  RETURNING sw_comms.text_record.text_record_id INTO v_id;
  IF v_id IS NULL THEN
    SELECT * INTO v_record FROM sw_comms.text_record tr WHERE tr.idempotency_key=p_idempotency_key;
    IF NOT FOUND THEN RAISE EXCEPTION 'BP11 concurrent text record idempotency conflict'; END IF;
    SELECT * INTO v_initial FROM sw_comms.text_record_version tv
    WHERE tv.text_record_id=v_record.text_record_id AND tv.version_number=1;
    IF v_record.source_ref<>p_source_ref OR v_record.source_type<>p_source_type
      OR v_record.text_kind<>p_text_kind OR v_record.actor_ref<>p_actor_ref
      OR v_record.speaker_ref IS DISTINCT FROM p_speaker_ref
      OR v_record.speaker_claim IS DISTINCT FROM p_speaker_claim
      OR v_record.speaker_confidence<>p_speaker_confidence
      OR v_record.language_code IS DISTINCT FROM p_language_code
      OR v_record.access_class<>p_access_class
      OR v_record.created_tick<>p_effective_tick
      OR v_initial.content_text<>p_content_text THEN
      RAISE EXCEPTION 'BP11 concurrent text record idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_record.text_record_id,v_record.current_version,true; RETURN;
  END IF;
  INSERT INTO sw_comms.text_record_version(
    text_record_id,version_number,content_text,editor_ref,reason,effective_tick,idempotency_key
  ) VALUES(v_id,1,p_content_text,p_actor_ref,'initial_capture',p_effective_tick,p_idempotency_key);
  RETURN QUERY SELECT v_id,1,false;
END
$create$;

CREATE FUNCTION sw_comms.correct_text_record(
  p_text_record_id uuid,p_corrected_text text,p_editor_ref text,
  p_reason text,p_effective_tick bigint,p_idempotency_key text
) RETURNS TABLE(text_record_id uuid,version integer,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $correct$
DECLARE v_record sw_comms.text_record%ROWTYPE; v_version sw_comms.text_record_version%ROWTYPE;
  v_next integer;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 text correction role denied';
  END IF;
  SELECT * INTO v_record FROM sw_comms.text_record tr
  WHERE tr.text_record_id=p_text_record_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 text record not found'; END IF;
  SELECT * INTO v_version FROM sw_comms.text_record_version tv
  WHERE tv.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_version.text_record_id<>p_text_record_id OR v_version.content_text<>p_corrected_text
      OR v_version.editor_ref<>p_editor_ref OR v_version.reason<>p_reason
      OR v_version.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 text correction idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_text_record_id,v_version.version_number,true; RETURN;
  END IF;
  IF p_corrected_text IS NULL OR length(trim(p_corrected_text)) NOT BETWEEN 1 AND 8000
    OR p_editor_ref IS NULL OR p_editor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_reason IS NULL OR length(trim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 text correction';
  END IF;
  v_next:=v_record.current_version+1;
  INSERT INTO sw_comms.text_record_version(
    text_record_id,version_number,content_text,editor_ref,reason,effective_tick,idempotency_key
  ) VALUES(p_text_record_id,v_next,p_corrected_text,p_editor_ref,p_reason,p_effective_tick,p_idempotency_key);
  PERFORM set_config('sw_comms.text_writer','on',true);
  UPDATE sw_comms.text_record tr SET current_version=v_next
  WHERE tr.text_record_id=p_text_record_id;
  PERFORM set_config('sw_comms.text_writer','off',true);
  RETURN QUERY SELECT p_text_record_id,v_next,false;
END
$correct$;

CREATE FUNCTION sw_comms.read_text_record(
  p_text_record_id uuid,p_actor_ref text,p_purpose text,
  p_effective_tick bigint,p_idempotency_key text
) RETURNS TABLE(
  text_record_id uuid,source_ref text,source_type text,text_kind text,
  content_text text,current_version integer,speaker_ref text,speaker_claim text,
  speaker_confidence text,language_code text,access_class text,created_tick bigint,
  content_mode text
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $read$
DECLARE v_existing sw_comms.text_record_access_event%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 text read role denied'; END IF;
  IF p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_purpose IS NULL OR length(trim(p_purpose))=0
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 text read';
  END IF;
  SELECT * INTO v_existing FROM sw_comms.text_record_access_event ae
  WHERE ae.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.text_record_id<>p_text_record_id OR v_existing.action_code<>'read'
      OR v_existing.actor_ref<>p_actor_ref OR v_existing.purpose<>p_purpose
      OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 text read idempotency conflict';
    END IF;
  ELSE
    INSERT INTO sw_comms.text_record_access_event(
      text_record_id,action_code,actor_ref,purpose,effective_tick,idempotency_key
    ) VALUES(p_text_record_id,'read',p_actor_ref,p_purpose,p_effective_tick,p_idempotency_key)
    ON CONFLICT(idempotency_key) DO NOTHING;
  END IF;
  RETURN QUERY
  SELECT tr.text_record_id,tr.source_ref,tr.source_type,tr.text_kind,
    tv.content_text,tr.current_version,tr.speaker_ref,tr.speaker_claim,
    tr.speaker_confidence,tr.language_code,tr.access_class,tr.created_tick,tr.content_mode
  FROM sw_comms.text_record tr
  JOIN sw_comms.text_record_version tv
    ON tv.text_record_id=tr.text_record_id AND tv.version_number=tr.current_version
  WHERE tr.text_record_id=p_text_record_id;
END
$read$;

CREATE FUNCTION sw_comms.export_text_record(
  p_text_record_id uuid,p_purpose text,p_recipient_ref text,p_export_format text,
  p_effective_tick bigint,p_idempotency_key text,p_actor_ref text
) RETURNS TABLE(text_record_id uuid,exported boolean,export_event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $export$
DECLARE v_event sw_comms.text_record_export_event%ROWTYPE; v_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN RAISE EXCEPTION 'BP11 text export role denied'; END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_comms.text_record tr WHERE tr.text_record_id=p_text_record_id)
    OR p_purpose IS NULL OR length(trim(p_purpose))=0
    OR p_recipient_ref IS NULL OR length(trim(p_recipient_ref))=0
    OR p_export_format NOT IN ('plain_text','json')
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$' THEN
    RAISE EXCEPTION 'invalid BP11 text export request';
  END IF;
  SELECT * INTO v_event FROM sw_comms.text_record_export_event ee
  WHERE ee.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.text_record_id<>p_text_record_id OR v_event.actor_ref<>p_actor_ref
      OR v_event.recipient_ref<>p_recipient_ref OR v_event.export_format<>p_export_format
      OR v_event.purpose<>p_purpose OR v_event.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 text export idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_text_record_id,true,v_event.export_event_id; RETURN;
  END IF;
  INSERT INTO sw_comms.text_record_export_event(
    text_record_id,actor_ref,purpose,recipient_ref,export_format,effective_tick,idempotency_key
  ) VALUES(p_text_record_id,p_actor_ref,p_purpose,p_recipient_ref,p_export_format,
    p_effective_tick,p_idempotency_key)
  RETURNING sw_comms.text_record_export_event.export_event_id INTO v_id;
  RETURN QUERY SELECT p_text_record_id,true,v_id;
END
$export$;

CREATE FUNCTION sw_comms.get_text_retention_status(
  p_text_record_id uuid,p_actor_ref text,p_purpose text,
  p_effective_tick bigint,p_idempotency_key text
) RETURNS TABLE(text_record_id uuid,policy_owner text,automatic_expiry boolean,status text)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $retention$
DECLARE
  v_existing sw_comms.text_record_access_event%ROWTYPE;
  v_retention_mode text;
  v_automatic_expiry boolean;
  v_hold_active boolean:=false;
  v_status text;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 retention read role denied';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_comms.text_record tr WHERE tr.text_record_id=p_text_record_id)
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_purpose IS NULL OR length(trim(p_purpose))=0
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 text retention read';
  END IF;
  SELECT * INTO v_existing FROM sw_comms.text_record_access_event ae
  WHERE ae.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.text_record_id<>p_text_record_id OR v_existing.action_code<>'retention_read'
      OR v_existing.actor_ref<>p_actor_ref OR v_existing.purpose<>p_purpose
      OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 retention read idempotency conflict';
    END IF;
  ELSE
    INSERT INTO sw_comms.text_record_access_event(
      text_record_id,action_code,actor_ref,purpose,effective_tick,idempotency_key
    ) VALUES(p_text_record_id,'retention_read',p_actor_ref,p_purpose,p_effective_tick,p_idempotency_key)
    ON CONFLICT(idempotency_key) DO NOTHING;
  END IF;

  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
       WHERE n.nspname='sw_core' AND c.relname='current_record_retention_policy'
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
       WHERE n.nspname='sw_core' AND c.relname='current_record_legal_hold'
     ) THEN
    RETURN QUERY SELECT p_text_record_id,'BP38'::text,false,'policy_unavailable'::text;
    RETURN;
  END IF;

  SELECT policy.retention_mode,policy.automatic_expiry
  INTO v_retention_mode,v_automatic_expiry
  FROM sw_core.current_record_retention_policy AS policy
  WHERE policy.policy_code='BP11_TEXT_RECORD';
  IF NOT FOUND THEN
    RETURN QUERY SELECT p_text_record_id,'BP38'::text,false,'policy_unavailable'::text;
    RETURN;
  END IF;

  SELECT coalesce((
    SELECT h.legal_hold_active
    FROM sw_core.current_record_legal_hold h
    WHERE h.record_type='bp11_text_record'
      AND h.record_ref=p_text_record_id::text
  ),false) INTO v_hold_active;

  v_status:=CASE WHEN v_hold_active
    THEN 'preserve_indefinitely_legal_hold'
    ELSE v_retention_mode
  END;
  RETURN QUERY SELECT p_text_record_id,'BP38'::text,
    v_automatic_expiry,v_status;
END
$retention$;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_comms FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.create_text_record(text,text,text,text,text,bigint,text,text,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.correct_text_record(uuid,text,text,text,bigint,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.read_text_record(uuid,text,text,bigint,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.export_text_record(uuid,text,text,text,bigint,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.get_text_retention_status(uuid,text,text,bigint,text) TO sw_game_command;

COMMENT ON TABLE sw_comms.text_record IS 'BP11 canonical text record metadata; content is versioned in the append-only version table.';
COMMENT ON TABLE sw_comms.text_record_version IS 'Append-only BP11 text content versions; corrections never overwrite prior text.';
COMMENT ON TABLE sw_comms.text_record_access_event IS 'Append-only access audit for BP11 text record and retention reads.';
COMMENT ON TABLE sw_comms.text_record_export_event IS 'Append-only audit of authorised text-only exports.';

COMMIT;
