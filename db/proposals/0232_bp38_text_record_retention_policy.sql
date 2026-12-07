-- BP38-owned retention policy and legal-hold event contract for BP11 text records.
-- Default is indefinite preservation: no invented expiry interval and no automatic deletion.
-- A legal hold is additive; release of a hold never removes the base retention obligation.
BEGIN;

CREATE TABLE sw_core.record_retention_policy (
  policy_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  policy_code text NOT NULL,
  record_type text NOT NULL,
  retention_mode text NOT NULL CHECK(retention_mode='preserve_indefinitely'),
  automatic_expiry boolean NOT NULL DEFAULT false CHECK(automatic_expiry=false),
  legal_hold_effect text NOT NULL CHECK(legal_hold_effect='additive_only'),
  policy_version integer NOT NULL CHECK(policy_version>=1),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(policy_code,policy_version)
);

CREATE TABLE sw_core.record_legal_hold_event (
  hold_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  record_type text NOT NULL CHECK(length(btrim(record_type)) BETWEEN 1 AND 80),
  record_ref text NOT NULL CHECK(length(btrim(record_ref)) BETWEEN 1 AND 200),
  event_kind text NOT NULL CHECK(event_kind IN ('placed','released')),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_core.reject_record_retention_policy_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP38 retention policy versions are append-only';
END
$guard$;
CREATE TRIGGER record_retention_policy_append_only
BEFORE UPDATE OR DELETE ON sw_core.record_retention_policy
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_record_retention_policy_mutation();

CREATE FUNCTION sw_core.reject_record_legal_hold_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP38 legal-hold history is append-only';
END
$guard$;
CREATE TRIGGER record_legal_hold_event_append_only
BEFORE UPDATE OR DELETE ON sw_core.record_legal_hold_event
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_record_legal_hold_mutation();

INSERT INTO sw_core.record_retention_policy(
  policy_code,record_type,retention_mode,automatic_expiry,
  legal_hold_effect,policy_version,effective_from_tick,source_ref
) VALUES
  ('BP11_TEXT_RECORD','bp11_text_record','preserve_indefinitely',false,
   'additive_only',1,0,'BP38:BP11-TEXT-RETENTION:V1'),
  ('BP11_TEXT_CAPTURE_GAP','bp11_text_capture_gap','preserve_indefinitely',false,
   'additive_only',1,0,'BP38:BP11-TEXT-GAP-RETENTION:V1');

CREATE VIEW sw_core.current_record_retention_policy AS
SELECT DISTINCT ON (policy_code)
  policy_code,record_type,retention_mode,automatic_expiry,
  legal_hold_effect,policy_version,effective_from_tick,source_ref
FROM sw_core.record_retention_policy
ORDER BY policy_code,policy_version DESC,effective_from_tick DESC,policy_id DESC;

CREATE VIEW sw_core.current_record_legal_hold AS
SELECT DISTINCT ON (record_type,record_ref)
  record_type,record_ref,
  (event_kind='placed') AS legal_hold_active,
  event_kind,authority_ref,reason,actor_ref,effective_tick,source_ref
FROM sw_core.record_legal_hold_event
ORDER BY record_type,record_ref,effective_tick DESC,recorded_at DESC,hold_event_id DESC;

REVOKE ALL ON sw_core.record_retention_policy,sw_core.record_legal_hold_event
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_core.record_retention_policy,sw_core.current_record_retention_policy,
  sw_core.record_legal_hold_event,sw_core.current_record_legal_hold
  TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_core.record_retention_policy IS
 'BP38-owned versioned retention policy. BP11 text records and capture gaps are preserved indefinitely; automatic expiry is disabled; legal holds add protection and never shorten base retention.';
COMMENT ON TABLE sw_core.record_legal_hold_event IS
 'BP38-owned append-only legal-hold history. BP23/BP42 authorised owner writers may append placed/released events; BP11 may only read the current state.';
COMMENT ON VIEW sw_core.current_record_legal_hold IS
 'Current legal-hold state derived from append-only BP38 events. No event means no active hold; base retention policy still applies.';

COMMIT;
