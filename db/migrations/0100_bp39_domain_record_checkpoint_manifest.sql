-- BP39 durable BP38 domain-record checkpoint manifest.
-- Apply after 0008_bp39_checkpoint_recovery.sql and 0099_bp38_canonical_domain_record_store.sql.
-- Metadata only; this does not perform a backup, restore, or production data write.
BEGIN;
CREATE TABLE sw_runtime.checkpoint_domain_record_manifest (
  checkpoint_id uuid NOT NULL REFERENCES sw_runtime.checkpoint_manifest(checkpoint_id),
  owner_domain text NOT NULL CHECK(owner_domain ~ '^[a-z][a-z0-9_]{1,47}$'),
  record_type text NOT NULL CHECK(record_type ~ '^[a-z][a-z0-9_.-]{1,63}$'),
  record_count bigint NOT NULL CHECK(record_count>=0),
  content_digest text NOT NULL CHECK(content_digest ~ '^[0-9a-f]{32}$'),
  captured_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY(checkpoint_id,owner_domain,record_type)
);
CREATE FUNCTION sw_runtime.reject_checkpoint_domain_manifest_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP39 domain-record checkpoint manifests are append-only'; END
$guard$;
CREATE TRIGGER checkpoint_domain_record_manifest_immutable
BEFORE UPDATE OR DELETE ON sw_runtime.checkpoint_domain_record_manifest
FOR EACH ROW EXECUTE FUNCTION sw_runtime.reject_checkpoint_domain_manifest_mutation();

CREATE FUNCTION sw_runtime.capture_domain_record_manifest(p_checkpoint_id uuid)
RETURNS integer LANGUAGE plpgsql AS $bp39$
DECLARE inserted_count integer;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id) THEN
    RAISE EXCEPTION 'BP39 checkpoint manifest does not exist';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_runtime.checkpoint_domain_record_manifest WHERE checkpoint_id=p_checkpoint_id) THEN
    RAISE EXCEPTION 'BP39 domain-record manifest has already been captured';
  END IF;
  INSERT INTO sw_runtime.checkpoint_domain_record_manifest(
    checkpoint_id,owner_domain,record_type,record_count,content_digest
  )
  SELECT p_checkpoint_id,r.owner_domain,r.record_type,count(*)::bigint,
    md5(COALESCE(string_agg(
      r.record_id::text || ':' || r.content_digest || ':' ||
      r.version::text || ':' || r.recorded_tick::text || ':' ||
      COALESCE(r.supersedes_record_id::text,''),
      '|' ORDER BY r.record_id
    ),''))
  FROM sw_core.canonical_record r
  GROUP BY r.owner_domain,r.record_type;
  GET DIAGNOSTICS inserted_count=ROW_COUNT;
  RETURN inserted_count;
END
$bp39$;

CREATE FUNCTION sw_runtime.validate_domain_record_manifest(p_checkpoint_id uuid)
RETURNS jsonb LANGUAGE plpgsql AS $bp39$
DECLARE mismatch_count integer; checked_count integer; mismatch_rows jsonb;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id) THEN
    RAISE EXCEPTION 'BP39 checkpoint manifest does not exist';
  END IF;
  WITH captured AS (
    SELECT owner_domain,record_type,record_count,content_digest
    FROM sw_runtime.checkpoint_domain_record_manifest WHERE checkpoint_id=p_checkpoint_id
  ),
  current_records AS (
    SELECT r.owner_domain,r.record_type,count(*)::bigint AS record_count,
      md5(COALESCE(string_agg(
        r.record_id::text || ':' || r.content_digest || ':' ||
        r.version::text || ':' || r.recorded_tick::text || ':' ||
        COALESCE(r.supersedes_record_id::text,''),
        '|' ORDER BY r.record_id
      ),'')) AS content_digest
    FROM sw_core.canonical_record r GROUP BY r.owner_domain,r.record_type
  ),
  compared AS (
    SELECT COALESCE(c.owner_domain,n.owner_domain) AS owner_domain,
      COALESCE(c.record_type,n.record_type) AS record_type,
      c.record_count AS captured_count,n.record_count AS current_count,
      c.content_digest AS captured_digest,n.content_digest AS current_digest
    FROM captured c FULL OUTER JOIN current_records n
      ON n.owner_domain=c.owner_domain AND n.record_type=c.record_type
  ),
  differences AS (
    SELECT * FROM compared
    WHERE captured_count IS DISTINCT FROM current_count
       OR captured_digest IS DISTINCT FROM current_digest
  )
  SELECT (SELECT count(*)::integer FROM compared),
         (SELECT count(*)::integer FROM differences),
         COALESCE((SELECT jsonb_agg(jsonb_build_object(
           'owner_domain',owner_domain,'record_type',record_type,
           'captured_count',captured_count,'current_count',current_count,
           'captured_digest',captured_digest,'current_digest',current_digest
         )) FROM differences),'[]'::jsonb)
  INTO checked_count,mismatch_count,mismatch_rows;
  RETURN jsonb_build_object(
    'status',CASE WHEN mismatch_count=0 THEN 'pass' ELSE 'fail' END,
    'record_types_checked',checked_count,'mismatch_count',mismatch_count,
    'mismatches',mismatch_rows
  );
END
$bp39$;
REVOKE ALL ON sw_runtime.checkpoint_domain_record_manifest FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.capture_domain_record_manifest(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.validate_domain_record_manifest(uuid) FROM PUBLIC;
COMMENT ON TABLE sw_runtime.checkpoint_domain_record_manifest IS
  'BP39 append-only per-domain/type BP38 record counts and content digests captured with a checkpoint.';
COMMIT;
