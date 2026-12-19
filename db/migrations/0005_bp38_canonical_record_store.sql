-- BP38-owned append-only canonical record storage used by domain adapters.
-- Additive only: preserves existing BP02 and SW-UNS structures and records.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

CREATE TABLE sw_core.canonical_record (
  record_id uuid PRIMARY KEY,
  owner_domain text NOT NULL
    CHECK (owner_domain ~ '^[a-z][a-z0-9_]{1,47}$'),
  record_type text NOT NULL
    CHECK (record_type ~ '^[a-z][a-z0-9_.-]{0,63}$'),
  schema_version integer NOT NULL CHECK (schema_version > 0),
  version integer NOT NULL CHECK (version > 0),
  payload_json jsonb NOT NULL CHECK (jsonb_typeof(payload_json) = 'object'),
  references_json jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(references_json) = 'array'),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> '' AND length(source_ref) <= 160),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> '' AND length(actor_ref) <= 160),
  recorded_tick bigint NOT NULL CHECK (recorded_tick >= 0),
  idempotency_key text NOT NULL UNIQUE
    CHECK (btrim(idempotency_key) <> '' AND length(idempotency_key) <= 128),
  supersedes_record_id uuid
    REFERENCES sw_core.canonical_record(record_id) ON DELETE RESTRICT,
  content_digest text NOT NULL CHECK (content_digest ~ '^[0-9a-f]{64}$'),
  UNIQUE (record_id, idempotency_key),
  UNIQUE (supersedes_record_id),
  UNIQUE (record_id, version),
  CHECK (supersedes_record_id IS NULL OR supersedes_record_id <> record_id),
  CHECK (
    (supersedes_record_id IS NULL AND version = 1)
    OR (supersedes_record_id IS NOT NULL AND version > 1)
  )
);

CREATE TABLE sw_core.canonical_record_event (
  event_id uuid PRIMARY KEY,
  record_id uuid NOT NULL,
  event_type text NOT NULL CHECK (event_type IN ('RECORD_CREATED','RECORD_CORRECTED')),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> '' AND length(actor_ref) <= 160),
  recorded_tick bigint NOT NULL CHECK (recorded_tick >= 0),
  reason text NOT NULL CHECK (btrim(reason) <> '' AND length(reason) <= 500),
  idempotency_key text NOT NULL UNIQUE
    CHECK (btrim(idempotency_key) <> '' AND length(idempotency_key) <= 128),
  FOREIGN KEY (record_id, idempotency_key)
    REFERENCES sw_core.canonical_record(record_id, idempotency_key)
    ON DELETE RESTRICT
);

CREATE INDEX canonical_record_owner_type_tick_idx
  ON sw_core.canonical_record(owner_domain, record_type, recorded_tick, record_id);
CREATE INDEX canonical_record_references_gin_idx
  ON sw_core.canonical_record USING gin (references_json jsonb_path_ops);
CREATE INDEX canonical_record_event_record_tick_idx
  ON sw_core.canonical_record_event(record_id, recorded_tick, event_id);

CREATE TRIGGER canonical_record_no_update_delete
BEFORE UPDATE OR DELETE ON sw_core.canonical_record
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER canonical_record_no_truncate
BEFORE TRUNCATE ON sw_core.canonical_record
FOR EACH STATEMENT EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER canonical_record_event_no_update_delete
BEFORE UPDATE OR DELETE ON sw_core.canonical_record_event
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_append_only_mutation();
CREATE TRIGGER canonical_record_event_no_truncate
BEFORE TRUNCATE ON sw_core.canonical_record_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_core.reject_append_only_mutation();

REVOKE ALL ON TABLE sw_core.canonical_record, sw_core.canonical_record_event FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_core TO sw_game_command, sw_game_readonly;
GRANT SELECT, INSERT ON TABLE sw_core.canonical_record, sw_core.canonical_record_event
  TO sw_game_command;
GRANT SELECT ON TABLE sw_core.canonical_record, sw_core.canonical_record_event
  TO sw_game_readonly, sw_schema_verifier;

RESET ROLE;
COMMIT;
