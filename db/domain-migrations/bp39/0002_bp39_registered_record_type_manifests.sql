-- BP39 manifests registered record types even when an owner currently has zero records.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;
GRANT SELECT ON TABLE sw_core.record_schema_contract TO sw_runtime_owner;
RESET ROLE;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_runtime_owner;

CREATE OR REPLACE FUNCTION sw_runtime.capture_domain_record_manifest(p_checkpoint_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime,sw_core AS $bp39$
DECLARE inserted_count integer;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id) THEN
    RAISE EXCEPTION 'checkpoint manifest does not exist';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_runtime.checkpoint_domain_record_manifest WHERE checkpoint_id=p_checkpoint_id) THEN
    RETURN jsonb_build_object('status','pass','checkpoint_id',p_checkpoint_id,
      'record_type_groups',(SELECT count(*) FROM sw_runtime.checkpoint_domain_record_manifest WHERE checkpoint_id=p_checkpoint_id),
      'already_captured',true);
  END IF;

  WITH record_types AS (
    SELECT DISTINCT owner_domain,record_type FROM sw_core.record_schema_contract
    UNION
    SELECT DISTINCT owner_domain,record_type FROM sw_core.canonical_record
  ), record_totals AS (
    SELECT r.owner_domain,r.record_type,count(*)::bigint AS record_count,
      md5(COALESCE(string_agg(
        r.record_id::text || ':' || r.content_digest || ':' || r.version::text || ':' ||
        r.recorded_tick::text || ':' || COALESCE(r.supersedes_record_id::text,''),
        '|' ORDER BY r.record_id
      ),'')) AS content_digest
    FROM sw_core.canonical_record r
    GROUP BY r.owner_domain,r.record_type
  )
  INSERT INTO sw_runtime.checkpoint_domain_record_manifest(
    checkpoint_id,owner_domain,record_type,record_count,content_digest
  )
  SELECT p_checkpoint_id,t.owner_domain,t.record_type,
         COALESCE(a.record_count,0),COALESCE(a.content_digest,md5(''))
  FROM record_types t
  LEFT JOIN record_totals a USING(owner_domain,record_type);
  GET DIAGNOSTICS inserted_count=ROW_COUNT;
  RETURN jsonb_build_object('status','pass','checkpoint_id',p_checkpoint_id,
                            'record_type_groups',inserted_count);
END
$bp39$;

CREATE OR REPLACE FUNCTION sw_runtime.validate_domain_record_manifest(p_checkpoint_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime,sw_core AS $bp39$
DECLARE differences bigint;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id) THEN
    RAISE EXCEPTION 'checkpoint manifest does not exist';
  END IF;
  WITH record_types AS (
    SELECT DISTINCT owner_domain,record_type FROM sw_core.record_schema_contract
    UNION
    SELECT DISTINCT owner_domain,record_type FROM sw_core.canonical_record
  ), record_totals AS (
    SELECT r.owner_domain,r.record_type,count(*)::bigint AS record_count,
      md5(COALESCE(string_agg(
        r.record_id::text || ':' || r.content_digest || ':' || r.version::text || ':' ||
        r.recorded_tick::text || ':' || COALESCE(r.supersedes_record_id::text,''),
        '|' ORDER BY r.record_id
      ),'')) AS content_digest
    FROM sw_core.canonical_record r
    GROUP BY r.owner_domain,r.record_type
  ), actual AS (
    SELECT t.owner_domain,t.record_type,
           COALESCE(a.record_count,0)::bigint AS record_count,
           COALESCE(a.content_digest,md5('')) AS content_digest
    FROM record_types t
    LEFT JOIN record_totals a USING(owner_domain,record_type)
  ), captured AS (
    SELECT owner_domain,record_type,record_count,content_digest
    FROM sw_runtime.checkpoint_domain_record_manifest
    WHERE checkpoint_id=p_checkpoint_id
  )
  SELECT count(*) INTO differences
  FROM actual a FULL JOIN captured c USING(owner_domain,record_type)
  WHERE a.record_count IS DISTINCT FROM c.record_count
     OR a.content_digest IS DISTINCT FROM c.content_digest;
  RETURN jsonb_build_object(
    'status',CASE WHEN differences=0 THEN 'pass' ELSE 'fail' END,
    'checkpoint_id',p_checkpoint_id,'mismatched_record_groups',differences
  );
END
$bp39$;

RESET ROLE;
COMMIT;
