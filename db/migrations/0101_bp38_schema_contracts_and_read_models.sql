-- BP38 compact schema ownership, versioned contracts, current read model and outbox view.
-- Apply after 0099. No production database is targeted by this migration file.
BEGIN;

CREATE TABLE sw_core.blueprint_owner_registry (
  blueprint_code text PRIMARY KEY CHECK(blueprint_code ~ '^BP-[0-9]{2}
  owner_domain text NOT NULL CHECK(owner_domain ~ '^[a-z][a-z0-9_]{1,47}$'),
  record_type text NOT NULL CHECK(record_type ~ '^[a-z][a-z0-9_.-]{1,63}$'),
  schema_version integer NOT NULL CHECK(schema_version>=1),
  owning_blueprint text NOT NULL CHECK(owning_blueprint ~ '^BP-[0-9]{2}$'),
  required_payload_fields jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK(jsonb_typeof(required_payload_fields)='array'),
  sensitivity text NOT NULL DEFAULT 'ordinary'
    CHECK(sensitivity IN ('ordinary','restricted','secret')),
  max_payload_bytes integer NOT NULL DEFAULT 65536
    CHECK(max_payload_bytes BETWEEN 1 AND 65536),
  source_required boolean NOT NULL DEFAULT true,
  contract_note text NOT NULL CHECK(length(btrim(contract_note)) BETWEEN 1 AND 300),
  PRIMARY KEY(owner_domain,record_type,schema_version)
);
ALTER TABLE sw_core.record_schema_contract
  ADD CONSTRAINT record_schema_contract_owner_fk
  FOREIGN KEY(owning_blueprint) REFERENCES sw_core.blueprint_owner_registry(blueprint_code);

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,sensitivity,max_payload_bytes,source_required,contract_note
) VALUES
 ('investigations','suspect.role',1,'BP-18',
  '["role","status"]'::jsonb,'restricted',65536,true,
  'BP18 suspect/offender role record; canonical person and case references remain domain-owned.'),
 ('investigations','interview.session',1,'BP-19',
  '["interview_id","case_id","participants","purpose","state","created_actor","created_tick"]'::jsonb,
  'restricted',65536,true,
  'BP19 text interview record; dialogue and history remain in the BP19 payload.');

CREATE TABLE sw_core.record_reference_namespace_contract (
  namespace text PRIMARY KEY CHECK(namespace ~ '^[a-z][a-z0-9_-]{1,31}$'),
  owning_blueprint text NOT NULL CHECK(owning_blueprint ~ '^BP-[0-9]{2}$'),
  reference_kind text NOT NULL CHECK(length(btrim(reference_kind)) BETWEEN 1 AND 100),
  unresolved_allowed boolean NOT NULL DEFAULT true
);
ALTER TABLE sw_core.record_reference_namespace_contract
  ADD CONSTRAINT record_reference_namespace_owner_fk
  FOREIGN KEY(owning_blueprint) REFERENCES sw_core.blueprint_owner_registry(blueprint_code);

INSERT INTO sw_core.record_reference_namespace_contract(
  namespace,owning_blueprint,reference_kind,unresolved_allowed
)
SELECT 'bp' || lpad(number::text,2,'0'),
       'BP-' || lpad(number::text,2,'0'),
       CASE WHEN number=19 THEN 'BP19 interview reference'
            ELSE 'Blueprint-owned typed reference namespace' END,
       number<>19
FROM generate_series(1,44) AS number;

INSERT INTO sw_core.record_reference_namespace_contract(
  namespace,owning_blueprint,reference_kind,unresolved_allowed
) VALUES ('case','BP-15','Canonical case reference',true);

CREATE FUNCTION sw_core.reject_record_schema_contract_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP38 schema contracts are versioned and append-only';
END
$guard$;

CREATE TRIGGER record_schema_contract_append_only
BEFORE UPDATE OR DELETE ON sw_core.record_schema_contract
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_record_schema_contract_mutation();

CREATE FUNCTION sw_core.reject_reference_namespace_contract_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP38 reference namespace contracts are append-only';
END
$guard$;

CREATE TRIGGER record_reference_namespace_contract_append_only
BEFORE UPDATE OR DELETE ON sw_core.record_reference_namespace_contract
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_reference_namespace_contract_mutation();

CREATE FUNCTION sw_core.validate_canonical_record_schema()
RETURNS trigger LANGUAGE plpgsql AS $contract$
DECLARE
  contract_row sw_core.record_schema_contract%ROWTYPE;
BEGIN
  SELECT * INTO contract_row
  FROM sw_core.record_schema_contract
  WHERE owner_domain=NEW.owner_domain
    AND record_type=NEW.record_type
    AND schema_version=NEW.schema_version;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP38 schema contract is not registered for %.% version %',
      NEW.owner_domain,NEW.record_type,NEW.schema_version;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(NEW.references_json) AS supplied(reference_value)
    LEFT JOIN sw_core.record_reference_namespace_contract namespace
      ON namespace.namespace=split_part(supplied.reference_value,':',1)
    WHERE namespace.namespace IS NULL
  ) THEN
    RAISE EXCEPTION 'BP38 reference uses an unregistered typed namespace';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(NEW.references_json) AS supplied(reference_value)
    JOIN sw_core.record_reference_namespace_contract namespace
      ON namespace.namespace=split_part(supplied.reference_value,':',1)
    WHERE NOT namespace.unresolved_allowed
      AND supplied.reference_value<>NEW.source_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_core.canonical_record target
        WHERE target.references_json ? supplied.reference_value
      )
  ) THEN
    RAISE EXCEPTION 'BP38 reference target is unresolved for a namespace requiring resolution';
  END IF;

  IF octet_length(NEW.payload_json::text)>contract_row.max_payload_bytes THEN
    RAISE EXCEPTION 'BP38 payload exceeds registered schema size limit';
  END IF;

  IF NOT (NEW.payload_json ?& ARRAY(
    SELECT jsonb_array_elements_text(contract_row.required_payload_fields)
  )) THEN
    RAISE EXCEPTION 'BP38 payload is missing one or more required schema fields';
  END IF;

  RETURN NEW;
END
$contract$;

CREATE TRIGGER canonical_record_schema_contract
BEFORE INSERT ON sw_core.canonical_record
FOR EACH ROW EXECUTE FUNCTION sw_core.validate_canonical_record_schema();

CREATE VIEW sw_core.canonical_record_current AS
SELECT r.*
FROM sw_core.canonical_record r
WHERE NOT EXISTS (
  SELECT 1 FROM sw_core.canonical_record successor
  WHERE successor.supersedes_record_id=r.record_id
);

-- Immutable events are the transactional outbox: each event commits in the
-- same adapter transaction as its source record.
CREATE VIEW sw_core.canonical_record_outbox AS
SELECT e.event_id,e.record_id,e.event_type,e.actor_ref,e.recorded_tick,
       e.reason,e.idempotency_key,e.created_at,
       r.owner_domain,r.record_type,r.schema_version,r.version,
       r.content_digest,r.supersedes_record_id
FROM sw_core.canonical_record_event e
JOIN sw_core.canonical_record r ON r.record_id=e.record_id;

CREATE VIEW sw_core.canonical_record_integrity AS
SELECT
  (SELECT count(*) FROM sw_core.canonical_record r
   LEFT JOIN sw_core.record_schema_contract c
     ON c.owner_domain=r.owner_domain AND c.record_type=r.record_type
    AND c.schema_version=r.schema_version
   WHERE c.owner_domain IS NULL) AS unregistered_schema_records,
  (SELECT count(*) FROM sw_core.canonical_record_event e
   LEFT JOIN sw_core.canonical_record r ON r.record_id=e.record_id
   WHERE r.record_id IS NULL) AS orphan_events,
  (SELECT count(*) FROM sw_core.canonical_record r
   CROSS JOIN LATERAL jsonb_array_elements_text(r.references_json) supplied(reference_value)
   LEFT JOIN sw_core.record_reference_namespace_contract n
     ON n.namespace=split_part(supplied.reference_value,':',1)
   WHERE n.namespace IS NULL) AS unregistered_reference_namespaces,
  (SELECT count(*) FROM sw_core.canonical_record r
   WHERE r.supersedes_record_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM sw_core.canonical_record parent
       WHERE parent.record_id=r.supersedes_record_id
     )) AS orphan_successors;

CREATE INDEX canonical_record_type_version_idx
  ON sw_core.canonical_record(owner_domain,record_type,version DESC,recorded_tick DESC);
CREATE INDEX canonical_record_event_outbox_idx
  ON sw_core.canonical_record_event(created_at,event_id);

REVOKE ALL ON sw_core.blueprint_owner_registry, sw_core.record_schema_contract,
  sw_core.record_reference_namespace_contract,
  sw_core.canonical_record_current,
  sw_core.canonical_record_outbox,
  sw_core.canonical_record_integrity FROM PUBLIC;

DO $grants$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN
    EXECUTE 'GRANT SELECT ON sw_core.blueprint_owner_registry, sw_core.record_schema_contract, sw_core.record_reference_namespace_contract, sw_core.canonical_record_current, sw_core.canonical_record_outbox, sw_core.canonical_record_integrity TO sw_game_readonly';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN
    EXECUTE 'GRANT SELECT ON sw_core.record_schema_contract, sw_core.record_reference_namespace_contract, sw_core.canonical_record_current, sw_core.canonical_record_outbox, sw_core.canonical_record_integrity TO sw_game_command';
  END IF;
END
$grants$;

COMMENT ON TABLE sw_core.blueprint_owner_registry IS
 'BP38 registry assigning exactly one canonical owner namespace to each of Saltwater''s 44 blueprints.';
COMMENT ON TABLE sw_core.record_schema_contract IS
 'BP38 append-only registry of record schema versions, owner blueprint, required fields, sensitivity and payload limits.';
COMMENT ON TABLE sw_core.record_reference_namespace_contract IS
 'BP38 append-only registry mapping typed reference namespaces to their authoritative blueprint owners.';
COMMENT ON VIEW sw_core.canonical_record_current IS
 'Rebuildable current-record read model; source rows and correction history remain append-only.';
COMMENT ON VIEW sw_core.canonical_record_outbox IS
 'Transactional outbox view over immutable canonical record events committed with their source records.';
COMMENT ON VIEW sw_core.canonical_record_integrity IS
 'Small reconciliation view for schema registration, event linkage, reference namespace and correction lineage integrity.';

COMMIT;
),
  owner_namespace text NOT NULL UNIQUE CHECK(owner_namespace ~ '^[a-z][a-z0-9_]{1,47}
  owner_domain text NOT NULL CHECK(owner_domain ~ '^[a-z][a-z0-9_]{1,47}$'),
  record_type text NOT NULL CHECK(record_type ~ '^[a-z][a-z0-9_.-]{1,63}$'),
  schema_version integer NOT NULL CHECK(schema_version>=1),
  owning_blueprint text NOT NULL CHECK(owning_blueprint ~ '^BP-[0-9]{2}$'),
  required_payload_fields jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK(jsonb_typeof(required_payload_fields)='array'),
  sensitivity text NOT NULL DEFAULT 'ordinary'
    CHECK(sensitivity IN ('ordinary','restricted','secret')),
  max_payload_bytes integer NOT NULL DEFAULT 65536
    CHECK(max_payload_bytes BETWEEN 1 AND 65536),
  source_required boolean NOT NULL DEFAULT true,
  contract_note text NOT NULL CHECK(length(btrim(contract_note)) BETWEEN 1 AND 300),
  PRIMARY KEY(owner_domain,record_type,schema_version)
);

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,sensitivity,max_payload_bytes,source_required,contract_note
) VALUES
 ('investigations','suspect.role',1,'BP-18',
  '["role","status"]'::jsonb,'restricted',65536,true,
  'BP18 suspect/offender role record; canonical person and case references remain domain-owned.'),
 ('investigations','interview.session',1,'BP-19',
  '["interview_id","case_id","participants","purpose","state","created_actor","created_tick"]'::jsonb,
  'restricted',65536,true,
  'BP19 text interview record; dialogue and history remain in the BP19 payload.');

CREATE TABLE sw_core.record_reference_namespace_contract (
  namespace text PRIMARY KEY CHECK(namespace ~ '^[a-z][a-z0-9_-]{1,31}$'),
  owning_blueprint text NOT NULL CHECK(owning_blueprint ~ '^BP-[0-9]{2}$'),
  reference_kind text NOT NULL CHECK(length(btrim(reference_kind)) BETWEEN 1 AND 100),
  unresolved_allowed boolean NOT NULL DEFAULT true
);

INSERT INTO sw_core.record_reference_namespace_contract(
  namespace,owning_blueprint,reference_kind,unresolved_allowed
) VALUES
 ('case','BP-15','Canonical case reference',true),
 ('bp19','BP-19','BP19 interview reference',false);

CREATE FUNCTION sw_core.reject_record_schema_contract_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP38 schema contracts are versioned and append-only';
END
$guard$;

CREATE TRIGGER record_schema_contract_append_only
BEFORE UPDATE OR DELETE ON sw_core.record_schema_contract
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_record_schema_contract_mutation();

CREATE FUNCTION sw_core.reject_reference_namespace_contract_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP38 reference namespace contracts are append-only';
END
$guard$;

CREATE TRIGGER record_reference_namespace_contract_append_only
BEFORE UPDATE OR DELETE ON sw_core.record_reference_namespace_contract
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_reference_namespace_contract_mutation();

CREATE FUNCTION sw_core.validate_canonical_record_schema()
RETURNS trigger LANGUAGE plpgsql AS $contract$
DECLARE
  contract_row sw_core.record_schema_contract%ROWTYPE;
BEGIN
  SELECT * INTO contract_row
  FROM sw_core.record_schema_contract
  WHERE owner_domain=NEW.owner_domain
    AND record_type=NEW.record_type
    AND schema_version=NEW.schema_version;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP38 schema contract is not registered for %.% version %',
      NEW.owner_domain,NEW.record_type,NEW.schema_version;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(NEW.references_json) AS supplied(reference_value)
    LEFT JOIN sw_core.record_reference_namespace_contract namespace
      ON namespace.namespace=split_part(supplied.reference_value,':',1)
    WHERE namespace.namespace IS NULL
  ) THEN
    RAISE EXCEPTION 'BP38 reference uses an unregistered typed namespace';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(NEW.references_json) AS supplied(reference_value)
    JOIN sw_core.record_reference_namespace_contract namespace
      ON namespace.namespace=split_part(supplied.reference_value,':',1)
    WHERE NOT namespace.unresolved_allowed
      AND supplied.reference_value<>NEW.source_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_core.canonical_record target
        WHERE target.references_json ? supplied.reference_value
      )
  ) THEN
    RAISE EXCEPTION 'BP38 reference target is unresolved for a namespace requiring resolution';
  END IF;

  IF octet_length(NEW.payload_json::text)>contract_row.max_payload_bytes THEN
    RAISE EXCEPTION 'BP38 payload exceeds registered schema size limit';
  END IF;

  IF NOT (NEW.payload_json ?& ARRAY(
    SELECT jsonb_array_elements_text(contract_row.required_payload_fields)
  )) THEN
    RAISE EXCEPTION 'BP38 payload is missing one or more required schema fields';
  END IF;

  RETURN NEW;
END
$contract$;

CREATE TRIGGER canonical_record_schema_contract
BEFORE INSERT ON sw_core.canonical_record
FOR EACH ROW EXECUTE FUNCTION sw_core.validate_canonical_record_schema();

CREATE VIEW sw_core.canonical_record_current AS
SELECT r.*
FROM sw_core.canonical_record r
WHERE NOT EXISTS (
  SELECT 1 FROM sw_core.canonical_record successor
  WHERE successor.supersedes_record_id=r.record_id
);

-- Immutable events are the transactional outbox: each event commits in the
-- same adapter transaction as its source record.
CREATE VIEW sw_core.canonical_record_outbox AS
SELECT e.event_id,e.record_id,e.event_type,e.actor_ref,e.recorded_tick,
       e.reason,e.idempotency_key,e.created_at,
       r.owner_domain,r.record_type,r.schema_version,r.version,
       r.content_digest,r.supersedes_record_id
FROM sw_core.canonical_record_event e
JOIN sw_core.canonical_record r ON r.record_id=e.record_id;

CREATE VIEW sw_core.canonical_record_integrity AS
SELECT
  (SELECT count(*) FROM sw_core.canonical_record r
   LEFT JOIN sw_core.record_schema_contract c
     ON c.owner_domain=r.owner_domain AND c.record_type=r.record_type
    AND c.schema_version=r.schema_version
   WHERE c.owner_domain IS NULL) AS unregistered_schema_records,
  (SELECT count(*) FROM sw_core.canonical_record_event e
   LEFT JOIN sw_core.canonical_record r ON r.record_id=e.record_id
   WHERE r.record_id IS NULL) AS orphan_events,
  (SELECT count(*) FROM sw_core.canonical_record r
   CROSS JOIN LATERAL jsonb_array_elements_text(r.references_json) supplied(reference_value)
   LEFT JOIN sw_core.record_reference_namespace_contract n
     ON n.namespace=split_part(supplied.reference_value,':',1)
   WHERE n.namespace IS NULL) AS unregistered_reference_namespaces,
  (SELECT count(*) FROM sw_core.canonical_record r
   WHERE r.supersedes_record_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM sw_core.canonical_record parent
       WHERE parent.record_id=r.supersedes_record_id
     )) AS orphan_successors;

CREATE INDEX canonical_record_type_version_idx
  ON sw_core.canonical_record(owner_domain,record_type,version DESC,recorded_tick DESC);
CREATE INDEX canonical_record_event_outbox_idx
  ON sw_core.canonical_record_event(created_at,event_id);

REVOKE ALL ON sw_core.record_schema_contract,
  sw_core.record_reference_namespace_contract,
  sw_core.canonical_record_current,
  sw_core.canonical_record_outbox,
  sw_core.canonical_record_integrity FROM PUBLIC;

DO $grants$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN
    EXECUTE 'GRANT SELECT ON sw_core.record_schema_contract, sw_core.record_reference_namespace_contract, sw_core.canonical_record_current, sw_core.canonical_record_outbox, sw_core.canonical_record_integrity TO sw_game_readonly';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN
    EXECUTE 'GRANT SELECT ON sw_core.record_schema_contract, sw_core.record_reference_namespace_contract, sw_core.canonical_record_current, sw_core.canonical_record_outbox, sw_core.canonical_record_integrity TO sw_game_command';
  END IF;
END
$grants$;

COMMENT ON TABLE sw_core.record_schema_contract IS
 'BP38 append-only registry of record schema versions, owner blueprint, required fields, sensitivity and payload limits.';
COMMENT ON TABLE sw_core.record_reference_namespace_contract IS
 'BP38 append-only registry mapping typed reference namespaces to their authoritative blueprint owners.';
COMMENT ON VIEW sw_core.canonical_record_current IS
 'Rebuildable current-record read model; source rows and correction history remain append-only.';
COMMENT ON VIEW sw_core.canonical_record_outbox IS
 'Transactional outbox view over immutable canonical record events committed with their source records.';
COMMENT ON VIEW sw_core.canonical_record_integrity IS
 'Small reconciliation view for schema registration, event linkage, reference namespace and correction lineage integrity.';

COMMIT;
),
  owner_note text NOT NULL CHECK(length(btrim(owner_note)) BETWEEN 1 AND 160)
);
INSERT INTO sw_core.blueprint_owner_registry(blueprint_code,owner_namespace,owner_note)
SELECT 'BP-' || lpad(number::text,2,'0'),
       'bp' || lpad(number::text,2,'0'),
       'Canonical owner namespace for Saltwater blueprint ' || lpad(number::text,2,'0')
FROM generate_series(1,44) AS number;

CREATE TABLE sw_core.record_schema_contract (
  owner_domain text NOT NULL CHECK(owner_domain ~ '^[a-z][a-z0-9_]{1,47}$'),
  record_type text NOT NULL CHECK(record_type ~ '^[a-z][a-z0-9_.-]{1,63}$'),
  schema_version integer NOT NULL CHECK(schema_version>=1),
  owning_blueprint text NOT NULL CHECK(owning_blueprint ~ '^BP-[0-9]{2}$'),
  required_payload_fields jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK(jsonb_typeof(required_payload_fields)='array'),
  sensitivity text NOT NULL DEFAULT 'ordinary'
    CHECK(sensitivity IN ('ordinary','restricted','secret')),
  max_payload_bytes integer NOT NULL DEFAULT 65536
    CHECK(max_payload_bytes BETWEEN 1 AND 65536),
  source_required boolean NOT NULL DEFAULT true,
  contract_note text NOT NULL CHECK(length(btrim(contract_note)) BETWEEN 1 AND 300),
  PRIMARY KEY(owner_domain,record_type,schema_version)
);

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,sensitivity,max_payload_bytes,source_required,contract_note
) VALUES
 ('investigations','suspect.role',1,'BP-18',
  '["role","status"]'::jsonb,'restricted',65536,true,
  'BP18 suspect/offender role record; canonical person and case references remain domain-owned.'),
 ('investigations','interview.session',1,'BP-19',
  '["interview_id","case_id","participants","purpose","state","created_actor","created_tick"]'::jsonb,
  'restricted',65536,true,
  'BP19 text interview record; dialogue and history remain in the BP19 payload.');

CREATE TABLE sw_core.record_reference_namespace_contract (
  namespace text PRIMARY KEY CHECK(namespace ~ '^[a-z][a-z0-9_-]{1,31}$'),
  owning_blueprint text NOT NULL CHECK(owning_blueprint ~ '^BP-[0-9]{2}$'),
  reference_kind text NOT NULL CHECK(length(btrim(reference_kind)) BETWEEN 1 AND 100),
  unresolved_allowed boolean NOT NULL DEFAULT true
);

INSERT INTO sw_core.record_reference_namespace_contract(
  namespace,owning_blueprint,reference_kind,unresolved_allowed
) VALUES
 ('case','BP-15','Canonical case reference',true),
 ('bp19','BP-19','BP19 interview reference',false);

CREATE FUNCTION sw_core.reject_record_schema_contract_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP38 schema contracts are versioned and append-only';
END
$guard$;

CREATE TRIGGER record_schema_contract_append_only
BEFORE UPDATE OR DELETE ON sw_core.record_schema_contract
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_record_schema_contract_mutation();

CREATE FUNCTION sw_core.reject_reference_namespace_contract_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP38 reference namespace contracts are append-only';
END
$guard$;

CREATE TRIGGER record_reference_namespace_contract_append_only
BEFORE UPDATE OR DELETE ON sw_core.record_reference_namespace_contract
FOR EACH ROW EXECUTE FUNCTION sw_core.reject_reference_namespace_contract_mutation();

CREATE FUNCTION sw_core.validate_canonical_record_schema()
RETURNS trigger LANGUAGE plpgsql AS $contract$
DECLARE
  contract_row sw_core.record_schema_contract%ROWTYPE;
BEGIN
  SELECT * INTO contract_row
  FROM sw_core.record_schema_contract
  WHERE owner_domain=NEW.owner_domain
    AND record_type=NEW.record_type
    AND schema_version=NEW.schema_version;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP38 schema contract is not registered for %.% version %',
      NEW.owner_domain,NEW.record_type,NEW.schema_version;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(NEW.references_json) AS supplied(reference_value)
    LEFT JOIN sw_core.record_reference_namespace_contract namespace
      ON namespace.namespace=split_part(supplied.reference_value,':',1)
    WHERE namespace.namespace IS NULL
  ) THEN
    RAISE EXCEPTION 'BP38 reference uses an unregistered typed namespace';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(NEW.references_json) AS supplied(reference_value)
    JOIN sw_core.record_reference_namespace_contract namespace
      ON namespace.namespace=split_part(supplied.reference_value,':',1)
    WHERE NOT namespace.unresolved_allowed
      AND supplied.reference_value<>NEW.source_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_core.canonical_record target
        WHERE target.references_json ? supplied.reference_value
      )
  ) THEN
    RAISE EXCEPTION 'BP38 reference target is unresolved for a namespace requiring resolution';
  END IF;

  IF octet_length(NEW.payload_json::text)>contract_row.max_payload_bytes THEN
    RAISE EXCEPTION 'BP38 payload exceeds registered schema size limit';
  END IF;

  IF NOT (NEW.payload_json ?& ARRAY(
    SELECT jsonb_array_elements_text(contract_row.required_payload_fields)
  )) THEN
    RAISE EXCEPTION 'BP38 payload is missing one or more required schema fields';
  END IF;

  RETURN NEW;
END
$contract$;

CREATE TRIGGER canonical_record_schema_contract
BEFORE INSERT ON sw_core.canonical_record
FOR EACH ROW EXECUTE FUNCTION sw_core.validate_canonical_record_schema();

CREATE VIEW sw_core.canonical_record_current AS
SELECT r.*
FROM sw_core.canonical_record r
WHERE NOT EXISTS (
  SELECT 1 FROM sw_core.canonical_record successor
  WHERE successor.supersedes_record_id=r.record_id
);

-- Immutable events are the transactional outbox: each event commits in the
-- same adapter transaction as its source record.
CREATE VIEW sw_core.canonical_record_outbox AS
SELECT e.event_id,e.record_id,e.event_type,e.actor_ref,e.recorded_tick,
       e.reason,e.idempotency_key,e.created_at,
       r.owner_domain,r.record_type,r.schema_version,r.version,
       r.content_digest,r.supersedes_record_id
FROM sw_core.canonical_record_event e
JOIN sw_core.canonical_record r ON r.record_id=e.record_id;

CREATE VIEW sw_core.canonical_record_integrity AS
SELECT
  (SELECT count(*) FROM sw_core.canonical_record r
   LEFT JOIN sw_core.record_schema_contract c
     ON c.owner_domain=r.owner_domain AND c.record_type=r.record_type
    AND c.schema_version=r.schema_version
   WHERE c.owner_domain IS NULL) AS unregistered_schema_records,
  (SELECT count(*) FROM sw_core.canonical_record_event e
   LEFT JOIN sw_core.canonical_record r ON r.record_id=e.record_id
   WHERE r.record_id IS NULL) AS orphan_events,
  (SELECT count(*) FROM sw_core.canonical_record r
   CROSS JOIN LATERAL jsonb_array_elements_text(r.references_json) supplied(reference_value)
   LEFT JOIN sw_core.record_reference_namespace_contract n
     ON n.namespace=split_part(supplied.reference_value,':',1)
   WHERE n.namespace IS NULL) AS unregistered_reference_namespaces,
  (SELECT count(*) FROM sw_core.canonical_record r
   WHERE r.supersedes_record_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM sw_core.canonical_record parent
       WHERE parent.record_id=r.supersedes_record_id
     )) AS orphan_successors;

CREATE INDEX canonical_record_type_version_idx
  ON sw_core.canonical_record(owner_domain,record_type,version DESC,recorded_tick DESC);
CREATE INDEX canonical_record_event_outbox_idx
  ON sw_core.canonical_record_event(created_at,event_id);

REVOKE ALL ON sw_core.record_schema_contract,
  sw_core.record_reference_namespace_contract,
  sw_core.canonical_record_current,
  sw_core.canonical_record_outbox,
  sw_core.canonical_record_integrity FROM PUBLIC;

DO $grants$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN
    EXECUTE 'GRANT SELECT ON sw_core.record_schema_contract, sw_core.record_reference_namespace_contract, sw_core.canonical_record_current, sw_core.canonical_record_outbox, sw_core.canonical_record_integrity TO sw_game_readonly';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN
    EXECUTE 'GRANT SELECT ON sw_core.record_schema_contract, sw_core.record_reference_namespace_contract, sw_core.canonical_record_current, sw_core.canonical_record_outbox, sw_core.canonical_record_integrity TO sw_game_command';
  END IF;
END
$grants$;

COMMENT ON TABLE sw_core.record_schema_contract IS
 'BP38 append-only registry of record schema versions, owner blueprint, required fields, sensitivity and payload limits.';
COMMENT ON TABLE sw_core.record_reference_namespace_contract IS
 'BP38 append-only registry mapping typed reference namespaces to their authoritative blueprint owners.';
COMMENT ON VIEW sw_core.canonical_record_current IS
 'Rebuildable current-record read model; source rows and correction history remain append-only.';
COMMENT ON VIEW sw_core.canonical_record_outbox IS
 'Transactional outbox view over immutable canonical record events committed with their source records.';
COMMENT ON VIEW sw_core.canonical_record_integrity IS
 'Small reconciliation view for schema registration, event linkage, reference namespace and correction lineage integrity.';

COMMIT;
