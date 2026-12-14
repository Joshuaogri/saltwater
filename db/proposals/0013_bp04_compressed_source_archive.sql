-- BP04 compressed source archive extension.
-- Incremental extension to the canonical property stack created by proposal 0012.
-- DISPOSABLE PostgreSQL 16 validation only. Never apply to production Neon.
-- Keep the canonical property tables in 0012; this proposal adds only archive storage
-- and enforces that every imported dataset has its compressed source archived.
BEGIN;

CREATE TABLE sw_property.source_dataset_archive (
  source_sha256 char(64) PRIMARY KEY,
  dataset_id text NOT NULL,
  source_path text NOT NULL,
  compressed_bytes bigint NOT NULL CHECK (compressed_bytes >= 0),
  uncompressed_bytes bigint NOT NULL CHECK (uncompressed_bytes >= 0),
  compressed_payload bytea NOT NULL,
  archived_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (octet_length(compressed_payload)=compressed_bytes)
);

ALTER TABLE sw_property.import_dataset
  ADD CONSTRAINT import_dataset_source_archive_fk
  FOREIGN KEY(source_sha256)
  REFERENCES sw_property.source_dataset_archive(source_sha256);

COMMENT ON TABLE sw_property.source_dataset_archive IS
  'Content-addressed compressed source archive; one immutable payload per source SHA-256.';
COMMENT ON CONSTRAINT import_dataset_source_archive_fk
  ON sw_property.import_dataset IS
  'An imported dataset release must reference its archived compressed source payload.';

COMMIT;
