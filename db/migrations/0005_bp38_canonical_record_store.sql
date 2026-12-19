-- BP38 canonical append-only domain record storage foundation; no records are seeded.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;
CREATE TABLE sw_core.canonical_record (
  record_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_domain text NOT NULL CHECK(owner_domain ~ '^[a-z][a-z0-9_]{1,47}$'),
  record_type text NOT NULL CHECK(record_type ~ '^[a-z][a-z0-9_.-]{1,63}$'),
  schema_version integer NOT NULL CHECK(schema_version>=1),
  version integer NOT NULL CHECK(version>=1),
  payload_json jsonb NOT NULL CHECK(jsonb_typeof(payload_json)='object'),
  references_json jsonb NOT NULL DEFAULT '[]'::jsonb CHECK(jsonb_typeof(references_json)='array'),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 160),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  content_digest text NOT NULL CHECK(content_digest ~ '^[0-9a-f]{64}$'),
  supersedes_record_id uuid REFERENCES sw_core.canonical_record(record_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(supersedes_record_id),
  CHECK(supersedes_record_id IS NULL OR supersedes_record_id<>record_id)
);
CREATE INDEX canonical_record_owner_type_tick_idx ON sw_core.canonical_record(owner_domain,record_type,recorded_tick DESC,record_id);
CREATE INDEX canonical_record_references_gin_idx ON sw_core.canonical_record USING gin(references_json);
CREATE TABLE sw_core.canonical_record_event (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  record_id uuid NOT NULL REFERENCES sw_core.canonical_record(record_id) ON DELETE RESTRICT,
  event_type text NOT NULL CHECK(event_type IN ('RECORD_CREATED','RECORD_CORRECTED')),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX canonical_record_event_record_idx ON sw_core.canonical_record_event(record_id,recorded_tick,event_id);
CREATE TRIGGER canonical_record_append_only BEFORE UPDATE OR DELETE ON sw_core.canonical_record
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER canonical_record_no_truncate BEFORE TRUNCATE ON sw_core.canonical_record
FOR EACH STATEMENT EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER canonical_record_event_append_only BEFORE UPDATE OR DELETE ON sw_core.canonical_record_event
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER canonical_record_event_no_truncate BEFORE TRUNCATE ON sw_core.canonical_record_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_core.reject_append_only_mutation();
REVOKE ALL ON sw_core.canonical_record,sw_core.canonical_record_event FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_core TO sw_game_command,sw_game_readonly;
GRANT SELECT,INSERT ON sw_core.canonical_record,sw_core.canonical_record_event TO sw_game_command;
GRANT SELECT ON sw_core.canonical_record,sw_core.canonical_record_event TO sw_game_readonly,sw_schema_verifier;
COMMENT ON TABLE sw_core.canonical_record IS 'BP38 canonical append-only domain records. Corrections are new versions linked by supersedes_record_id; no automatic expiry.';
COMMENT ON TABLE sw_core.canonical_record_event IS 'BP38 append-only audit events for canonical record creation and correction.';
RESET ROLE;
COMMIT;
