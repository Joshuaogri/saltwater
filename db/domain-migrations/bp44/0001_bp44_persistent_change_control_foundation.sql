-- BP44-01: persistent configuration and change-control governance records.
-- BP44 owns governance metadata; domain owners retain domain records and semantics.
BEGIN;
CREATE TABLE sw_change_control.decision_record (
 decision_id text PRIMARY KEY CHECK(length(trim(decision_id)) BETWEEN 1 AND 120),
 question text NOT NULL CHECK(length(trim(question)) BETWEEN 1 AND 2000),
 outcome text NOT NULL CHECK(length(trim(outcome)) BETWEEN 1 AND 4000),
 authority_ref text NOT NULL CHECK(length(trim(authority_ref)) BETWEEN 1 AND 240),
 affected_divisions text[] NOT NULL DEFAULT '{}',
 evidence_refs text[] NOT NULL DEFAULT '{}',
 content_sha256 text NOT NULL CHECK(content_sha256 ~ '^[0-9a-f]{64}$'),
 decided_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_change_control.change_request (
 change_id text PRIMARY KEY CHECK(length(trim(change_id)) BETWEEN 1 AND 120),
 requester_ref text NOT NULL CHECK(length(trim(requester_ref)) BETWEEN 1 AND 240),
 reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 4000),
 change_class text NOT NULL CHECK(length(trim(change_class)) BETWEEN 1 AND 80),
 scope jsonb NOT NULL CHECK(jsonb_typeof(scope)='array' AND jsonb_array_length(scope)>0),
 affected_divisions text[] NOT NULL CHECK(cardinality(affected_divisions)>0),
 proposed_content_sha256 text NOT NULL CHECK(proposed_content_sha256 ~ '^[0-9a-f]{64}$'),
 source_ref text NOT NULL CHECK(length(trim(source_ref)) BETWEEN 1 AND 500),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_change_control.change_impact_assessment (
 assessment_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 change_id text NOT NULL REFERENCES sw_change_control.change_request(change_id) ON DELETE RESTRICT,
 assessor_ref text NOT NULL CHECK(length(trim(assessor_ref)) BETWEEN 1 AND 240),
 impact_summary jsonb NOT NULL CHECK(jsonb_typeof(impact_summary)='object'),
 affected_requirements text[] NOT NULL DEFAULT '{}',
 affected_divisions text[] NOT NULL DEFAULT '{}',
 evidence_refs text[] NOT NULL CHECK(cardinality(evidence_refs)>0),
 assessed_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX change_impact_assessment_change_idx ON sw_change_control.change_impact_assessment(change_id,assessment_id);
CREATE TABLE sw_change_control.change_approval (
 approval_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 change_id text NOT NULL REFERENCES sw_change_control.change_request(change_id) ON DELETE RESTRICT,
 approved_content_sha256 text NOT NULL CHECK(approved_content_sha256 ~ '^[0-9a-f]{64}$'),
 outcome text NOT NULL CHECK(outcome IN ('approved','rejected','deferred','withdrawn')),
 approver_ref text NOT NULL CHECK(length(trim(approver_ref)) BETWEEN 1 AND 240),
 authority_ref text NOT NULL CHECK(length(trim(authority_ref)) BETWEEN 1 AND 240),
 rationale text NOT NULL CHECK(length(trim(rationale)) BETWEEN 1 AND 4000),
 approval_ref text NOT NULL CHECK(length(trim(approval_ref)) BETWEEN 1 AND 500),
 decided_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX change_approval_change_idx ON sw_change_control.change_approval(change_id,approval_id);
CREATE TABLE sw_change_control.change_event (
 event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 change_id text NOT NULL REFERENCES sw_change_control.change_request(change_id) ON DELETE RESTRICT,
 status text NOT NULL CHECK(status IN ('proposed','triaged','impact_assessed','reviewed','pending_approval','approved','rejected','deferred','withdrawn','scheduled','implemented','tested','verified','released','monitored','closed','cancelled')),
 actor_ref text NOT NULL CHECK(length(trim(actor_ref)) BETWEEN 1 AND 240),
 authority_ref text NOT NULL CHECK(length(trim(authority_ref)) BETWEEN 1 AND 240),
 reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 4000),
 evidence_refs text[] NOT NULL DEFAULT '{}',
 occurred_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX change_event_history_idx ON sw_change_control.change_event(change_id,event_id);
CREATE TABLE sw_change_control.configuration_schema (
 schema_key text NOT NULL CHECK(length(trim(schema_key)) BETWEEN 1 AND 160),
 schema_version integer NOT NULL CHECK(schema_version>0),
 owner_division text NOT NULL CHECK(owner_division ~ '^BP[0-9]{2}$'),
 schema_document jsonb NOT NULL CHECK(jsonb_typeof(schema_document)='object'),
 mandatory_keys text[] NOT NULL DEFAULT '{}',
 source_ref text NOT NULL CHECK(length(trim(source_ref)) BETWEEN 1 AND 500),
 schema_sha256 text NOT NULL CHECK(schema_sha256 ~ '^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
 PRIMARY KEY(schema_key,schema_version)
);
CREATE TABLE sw_change_control.configuration_snapshot (
 snapshot_id text PRIMARY KEY CHECK(length(trim(snapshot_id)) BETWEEN 1 AND 120),
 environment text NOT NULL CHECK(environment IN ('development','test','staging','production')),
 schema_key text NOT NULL,
 schema_version integer NOT NULL,
 source_commit_sha text NOT NULL CHECK(source_commit_sha ~ '^[0-9a-f]{40}$'),
 approval_ref text NOT NULL CHECK(length(trim(approval_ref)) BETWEEN 1 AND 500),
 content_sha256 text NOT NULL CHECK(content_sha256 ~ '^[0-9a-f]{64}$'),
 created_by text NOT NULL CHECK(length(trim(created_by)) BETWEEN 1 AND 240),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
 FOREIGN KEY(schema_key,schema_version) REFERENCES sw_change_control.configuration_schema(schema_key,schema_version) ON DELETE RESTRICT
);
CREATE TABLE sw_change_control.configuration_snapshot_value (
 snapshot_id text NOT NULL REFERENCES sw_change_control.configuration_snapshot(snapshot_id) ON DELETE RESTRICT,
 config_key text NOT NULL CHECK(length(trim(config_key)) BETWEEN 1 AND 200),
 value_json jsonb NOT NULL CHECK(jsonb_typeof(value_json)<>'null'),
 classification text NOT NULL CHECK(classification IN ('public','internal','sensitive')),
 PRIMARY KEY(snapshot_id,config_key)
);
CREATE TABLE sw_change_control.artifact_registry (
 artifact_id text PRIMARY KEY CHECK(length(trim(artifact_id)) BETWEEN 1 AND 160),
 artifact_kind text NOT NULL CHECK(length(trim(artifact_kind)) BETWEEN 1 AND 80),
 owner_division text NOT NULL CHECK(owner_division ~ '^BP[0-9]{2}$'),
 canonical_ref text NOT NULL CHECK(length(trim(canonical_ref)) BETWEEN 1 AND 500),
 version_label text NOT NULL CHECK(length(trim(version_label)) BETWEEN 1 AND 120),
 content_sha256 text NOT NULL CHECK(content_sha256 ~ '^[0-9a-f]{64}$'),
 status text NOT NULL CHECK(status IN ('draft','approved','active','superseded','retired')),
 supersedes_artifact_id text REFERENCES sw_change_control.artifact_registry(artifact_id) ON DELETE RESTRICT,
 registered_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_change_control.release_record (
 release_id text PRIMARY KEY CHECK(length(trim(release_id)) BETWEEN 1 AND 120),
 environment text NOT NULL CHECK(environment IN ('development','test','staging','production')),
 snapshot_id text REFERENCES sw_change_control.configuration_snapshot(snapshot_id) ON DELETE RESTRICT,
 source_commit_sha text NOT NULL CHECK(source_commit_sha ~ '^[0-9a-f]{40}$'),
 manifest_sha256 text NOT NULL CHECK(manifest_sha256 ~ '^[0-9a-f]{64}$'),
 approval_ref text NOT NULL CHECK(length(trim(approval_ref)) BETWEEN 1 AND 500),
 released_by text NOT NULL CHECK(length(trim(released_by)) BETWEEN 1 AND 240),
 released_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE FUNCTION sw_change_control.reject_immutable_record_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,sw_change_control AS $bp44$
BEGIN
 RAISE EXCEPTION '% is append-only; record a new version or lifecycle event',TG_TABLE_NAME USING ERRCODE='55000';
END
$bp44$;
CREATE FUNCTION sw_change_control.validate_change_event()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,sw_change_control AS $bp44$
DECLARE v_previous text; v_hash text; v_allowed boolean := false;
BEGIN
 PERFORM 1 FROM sw_change_control.change_request WHERE change_id=NEW.change_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'unknown BP44 change request %',NEW.change_id; END IF;
 SELECT status INTO v_previous FROM sw_change_control.change_event WHERE change_id=NEW.change_id ORDER BY event_id DESC LIMIT 1;
 IF v_previous IS NULL THEN
  v_allowed := NEW.status='proposed';
 ELSE
  v_allowed := CASE v_previous
   WHEN 'proposed' THEN NEW.status IN ('triaged','deferred','withdrawn')
   WHEN 'triaged' THEN NEW.status IN ('impact_assessed','deferred','withdrawn')
   WHEN 'impact_assessed' THEN NEW.status IN ('reviewed','pending_approval','deferred','withdrawn')
   WHEN 'reviewed' THEN NEW.status IN ('pending_approval','deferred','withdrawn')
   WHEN 'pending_approval' THEN NEW.status IN ('approved','rejected','deferred','withdrawn')
   WHEN 'approved' THEN NEW.status IN ('scheduled','implemented','cancelled')
   WHEN 'scheduled' THEN NEW.status IN ('implemented','cancelled')
   WHEN 'implemented' THEN NEW.status='tested'
   WHEN 'tested' THEN NEW.status='verified'
   WHEN 'verified' THEN NEW.status='released'
   WHEN 'released' THEN NEW.status='monitored'
   WHEN 'monitored' THEN NEW.status='closed'
   ELSE false END;
 END IF;
 IF NOT v_allowed THEN RAISE EXCEPTION 'invalid BP44 change transition: % -> %',COALESCE(v_previous,'<none>'),NEW.status; END IF;
 IF NEW.status='impact_assessed' AND NOT EXISTS(SELECT 1 FROM sw_change_control.change_impact_assessment WHERE change_id=NEW.change_id) THEN
  RAISE EXCEPTION 'impact assessment evidence is required before impact_assessed';
 END IF;
 IF NEW.status IN ('approved','rejected','deferred','withdrawn') THEN
  SELECT proposed_content_sha256 INTO v_hash FROM sw_change_control.change_request WHERE change_id=NEW.change_id;
  IF NOT EXISTS(SELECT 1 FROM sw_change_control.change_approval WHERE change_id=NEW.change_id AND approved_content_sha256=v_hash AND outcome=NEW.status) THEN
   RAISE EXCEPTION 'matching immutable approval decision is required for status %',NEW.status;
  END IF;
 END IF;
 RETURN NEW;
END
$bp44$;
CREATE TRIGGER change_event_validate BEFORE INSERT ON sw_change_control.change_event
FOR EACH ROW EXECUTE FUNCTION sw_change_control.validate_change_event();
DO $immutable$
DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['decision_record','change_request','change_impact_assessment','change_approval','change_event','configuration_schema','configuration_snapshot','configuration_snapshot_value','artifact_registry','release_record'] LOOP
  EXECUTE format('CREATE TRIGGER %I_no_update_delete BEFORE UPDATE OR DELETE ON sw_change_control.%I FOR EACH ROW EXECUTE FUNCTION sw_change_control.reject_immutable_record_mutation()',t,t);
  EXECUTE format('CREATE TRIGGER %I_no_truncate BEFORE TRUNCATE ON sw_change_control.%I FOR EACH STATEMENT EXECUTE FUNCTION sw_change_control.reject_immutable_record_mutation()',t,t);
 END LOOP;
END
$immutable$;
REVOKE ALL ON ALL TABLES IN SCHEMA sw_change_control FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_change_control FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_change_control FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_change_control_owner IN SCHEMA sw_change_control REVOKE ALL ON TABLES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_change_control_owner IN SCHEMA sw_change_control REVOKE ALL ON SEQUENCES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_change_control_owner IN SCHEMA sw_change_control REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
COMMIT;
