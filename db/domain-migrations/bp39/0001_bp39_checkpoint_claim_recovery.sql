-- BP39-01: consistent gameplay checkpoint and controlled BP35 claim recovery.
-- BP39 owns recovery operations; BP35 owns event execution; BP37 owns canonical time;
-- BP38 owns canonical record storage and record semantics.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;
GRANT SELECT ON sw_core.schema_migration,sw_core.simulation_event,
  sw_core.canonical_record,sw_core.canonical_record_event TO sw_runtime_owner;
RESET ROLE;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_people_owner;
GRANT USAGE ON SCHEMA sw_people TO sw_runtime_owner;
GRANT SELECT ON sw_people.population_counter TO sw_runtime_owner;
RESET ROLE;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_property_owner;
GRANT USAGE ON SCHEMA sw_property TO sw_runtime_owner;
DO $grant_business$
BEGIN
  IF to_regclass('sw_property.business') IS NOT NULL THEN
    EXECUTE 'GRANT SELECT ON TABLE sw_property.business TO sw_runtime_owner';
  END IF;
END
$grant_business$;
RESET ROLE;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_runtime_owner;

CREATE TABLE sw_runtime.checkpoint_manifest (
  checkpoint_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  format_version smallint NOT NULL DEFAULT 2 CHECK(format_version=2),
  source_environment text NOT NULL CHECK(length(source_environment) BETWEEN 1 AND 80),
  source_project text NOT NULL CHECK(length(source_project) BETWEEN 1 AND 120),
  source_branch text NOT NULL CHECK(length(source_branch) BETWEEN 1 AND 120),
  source_database text NOT NULL CHECK(length(source_database) BETWEEN 1 AND 120),
  schema_watermark integer NOT NULL CHECK(schema_watermark>=0),
  runtime_state smallint NOT NULL CHECK(runtime_state BETWEEN 0 AND 5),
  player_present boolean NOT NULL,
  world_tick bigint NOT NULL CHECK(world_tick>=0),
  last_event_id bigint,
  event_count bigint NOT NULL CHECK(event_count>=0),
  event_work_counts jsonb NOT NULL,
  active_configuration_id text,
  active_configuration_version integer,
  active_configuration_sha256 text,
  population_count integer,
  business_count bigint,
  consistency_boundary text NOT NULL DEFAULT 'repeatable_read'
    CHECK(consistency_boundary='repeatable_read'),
  manifest_digest text NOT NULL CHECK(manifest_digest ~ '^[0-9a-f]{32}$'),
  validation_state text NOT NULL DEFAULT 'captured'
    CHECK(validation_state IN ('captured','validated','failed')),
  actor_ref text NOT NULL CHECK(length(actor_ref) BETWEEN 1 AND 200),
  approval_ref text NOT NULL CHECK(length(approval_ref) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK((active_configuration_id IS NULL AND active_configuration_version IS NULL
         AND active_configuration_sha256 IS NULL)
     OR (active_configuration_id IS NOT NULL AND active_configuration_version>0
         AND active_configuration_sha256 ~ '^[0-9a-f]{64}$'))
);
CREATE INDEX checkpoint_manifest_created_idx
  ON sw_runtime.checkpoint_manifest(created_at DESC,checkpoint_id);

CREATE TABLE sw_runtime.checkpoint_domain_record_manifest (
  checkpoint_id uuid NOT NULL REFERENCES sw_runtime.checkpoint_manifest(checkpoint_id) ON DELETE RESTRICT,
  owner_domain text NOT NULL,
  record_type text NOT NULL,
  record_count bigint NOT NULL CHECK(record_count>=0),
  content_digest text NOT NULL CHECK(content_digest ~ '^[0-9a-f]{32}$'),
  PRIMARY KEY(checkpoint_id,owner_domain,record_type)
);

CREATE TABLE sw_runtime.event_claim_recovery (
  recovery_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  recovery_key text NOT NULL UNIQUE CHECK(length(recovery_key) BETWEEN 1 AND 128),
  event_id bigint NOT NULL REFERENCES sw_runtime.event_work(event_id),
  prior_claim_token uuid NOT NULL,
  decision text NOT NULL CHECK(decision IN ('effect_committed','effect_absent','indeterminate')),
  owner_domain text NOT NULL CHECK(owner_domain ~ '^[a-z][a-z0-9_]{1,47}$'),
  owner_response_ref text NOT NULL CHECK(length(owner_response_ref) BETWEEN 1 AND 200),
  outcome_ref text CHECK(outcome_ref IS NULL OR length(outcome_ref) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK(length(actor_ref) BETWEEN 1 AND 200),
  approval_ref text NOT NULL CHECK(length(approval_ref) BETWEEN 1 AND 200),
  reason_code text NOT NULL CHECK(reason_code ~ '^[a-z][a-z0-9_]{0,63}$'),
  checkpoint_id uuid REFERENCES sw_runtime.checkpoint_manifest(checkpoint_id),
  world_tick bigint NOT NULL CHECK(world_tick>=0),
  resulting_status text NOT NULL CHECK(resulting_status IN ('completed','failed','quarantined')),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX event_claim_recovery_event_idx
  ON sw_runtime.event_claim_recovery(event_id,recovery_id);

CREATE FUNCTION sw_runtime.reject_bp39_audit_mutation() RETURNS trigger
LANGUAGE plpgsql AS $bp39$
BEGIN RAISE EXCEPTION 'BP39 recovery history and captured manifests are immutable'; END
$bp39$;

CREATE FUNCTION sw_runtime.guard_checkpoint_manifest_update() RETURNS trigger
LANGUAGE plpgsql AS $bp39$
BEGIN
  IF ROW(NEW.checkpoint_id,NEW.format_version,NEW.source_environment,NEW.source_project,
         NEW.source_branch,NEW.source_database,NEW.schema_watermark,NEW.runtime_state,
         NEW.player_present,NEW.world_tick,NEW.last_event_id,NEW.event_count,
         NEW.event_work_counts,NEW.active_configuration_id,NEW.active_configuration_version,
         NEW.active_configuration_sha256,NEW.population_count,NEW.business_count,
         NEW.consistency_boundary,NEW.manifest_digest,NEW.actor_ref,NEW.approval_ref,NEW.created_at)
     IS DISTINCT FROM
     ROW(OLD.checkpoint_id,OLD.format_version,OLD.source_environment,OLD.source_project,
         OLD.source_branch,OLD.source_database,OLD.schema_watermark,OLD.runtime_state,
         OLD.player_present,OLD.world_tick,OLD.last_event_id,OLD.event_count,
         OLD.event_work_counts,OLD.active_configuration_id,OLD.active_configuration_version,
         OLD.active_configuration_sha256,OLD.population_count,OLD.business_count,
         OLD.consistency_boundary,OLD.manifest_digest,OLD.actor_ref,OLD.approval_ref,OLD.created_at)
     OR OLD.validation_state<>'captured'
     OR NEW.validation_state NOT IN ('validated','failed') THEN
    RAISE EXCEPTION 'checkpoint manifest identity is immutable; only first validation outcome may be recorded';
  END IF;
  RETURN NEW;
END
$bp39$;
CREATE TRIGGER checkpoint_manifest_validation_guard
BEFORE UPDATE ON sw_runtime.checkpoint_manifest
FOR EACH ROW EXECUTE FUNCTION sw_runtime.guard_checkpoint_manifest_update();
CREATE TRIGGER checkpoint_manifest_no_delete
BEFORE DELETE OR TRUNCATE ON sw_runtime.checkpoint_manifest
FOR EACH STATEMENT EXECUTE FUNCTION sw_runtime.reject_bp39_audit_mutation();
CREATE TRIGGER checkpoint_domain_manifest_immutable
BEFORE UPDATE OR DELETE ON sw_runtime.checkpoint_domain_record_manifest
FOR EACH ROW EXECUTE FUNCTION sw_runtime.reject_bp39_audit_mutation();
CREATE TRIGGER checkpoint_domain_manifest_no_truncate
BEFORE TRUNCATE ON sw_runtime.checkpoint_domain_record_manifest
FOR EACH STATEMENT EXECUTE FUNCTION sw_runtime.reject_bp39_audit_mutation();
CREATE TRIGGER event_claim_recovery_immutable
BEFORE UPDATE OR DELETE ON sw_runtime.event_claim_recovery
FOR EACH ROW EXECUTE FUNCTION sw_runtime.reject_bp39_audit_mutation();
CREATE TRIGGER event_claim_recovery_no_truncate
BEFORE TRUNCATE ON sw_runtime.event_claim_recovery
FOR EACH STATEMENT EXECUTE FUNCTION sw_runtime.reject_bp39_audit_mutation();

CREATE FUNCTION sw_runtime.capture_domain_record_manifest(p_checkpoint_id uuid)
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
  INSERT INTO sw_runtime.checkpoint_domain_record_manifest(
    checkpoint_id,owner_domain,record_type,record_count,content_digest
  )
  SELECT p_checkpoint_id,r.owner_domain,r.record_type,count(*)::bigint,
    md5(COALESCE(string_agg(
      r.record_id::text || ':' || r.content_digest || ':' || r.version::text || ':' ||
      r.recorded_tick::text || ':' || COALESCE(r.supersedes_record_id::text,''),
      '|' ORDER BY r.record_id
    ),''))
  FROM sw_core.canonical_record r
  GROUP BY r.owner_domain,r.record_type;
  GET DIAGNOSTICS inserted_count=ROW_COUNT;
  RETURN jsonb_build_object('status','pass','checkpoint_id',p_checkpoint_id,
                            'record_type_groups',inserted_count);
END
$bp39$;

CREATE FUNCTION sw_runtime.validate_domain_record_manifest(p_checkpoint_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime,sw_core AS $bp39$
DECLARE differences bigint;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id) THEN
    RAISE EXCEPTION 'checkpoint manifest does not exist';
  END IF;
  WITH actual AS (
    SELECT r.owner_domain,r.record_type,count(*)::bigint record_count,
      md5(COALESCE(string_agg(
        r.record_id::text || ':' || r.content_digest || ':' || r.version::text || ':' ||
        r.recorded_tick::text || ':' || COALESCE(r.supersedes_record_id::text,''),
        '|' ORDER BY r.record_id
      ),'')) content_digest
    FROM sw_core.canonical_record r GROUP BY r.owner_domain,r.record_type
  ), captured AS (
    SELECT owner_domain,record_type,record_count,content_digest
    FROM sw_runtime.checkpoint_domain_record_manifest WHERE checkpoint_id=p_checkpoint_id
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

CREATE FUNCTION sw_runtime.begin_event_claim_recovery(p_actor_ref text,p_approval_ref text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime AS $bp39$
DECLARE state_row sw_runtime.state%ROWTYPE;
BEGIN
  IF p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_approval_ref IS NULL OR length(p_approval_ref) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'recovery actor and approval references are required';
  END IF;
  LOCK TABLE sw_runtime.state IN ACCESS EXCLUSIVE MODE;
  LOCK TABLE sw_runtime.event_work IN ACCESS EXCLUSIVE MODE;
  SELECT * INTO state_row FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR state_row.state NOT IN (2,3) THEN
    RAISE EXCEPTION 'recovery requires running or paused runtime';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.event_work WHERE status='claimed') THEN
    RAISE EXCEPTION 'no abandoned event claims require recovery';
  END IF;
  PERFORM set_config('sw_runtime.recovery_authorized','on',true);
  ALTER TABLE sw_runtime.state DISABLE TRIGGER event_work_pause_guard;
  UPDATE sw_runtime.state SET state=4,player_present=false WHERE singleton=1;
  ALTER TABLE sw_runtime.state ENABLE TRIGGER event_work_pause_guard;
  RETURN state_row.world_tick;
END
$bp39$;

CREATE FUNCTION sw_runtime.reconcile_event_claim(
  p_event_id bigint,p_claim_token uuid,p_decision text,p_owner_domain text,
  p_owner_response_ref text,p_outcome_ref text,p_actor_ref text,p_approval_ref text,
  p_reason_code text,p_recovery_key text,p_checkpoint_id uuid DEFAULT NULL
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime AS $bp39$
DECLARE state_row sw_runtime.state%ROWTYPE; work_row sw_runtime.event_work%ROWTYPE;
  prior sw_runtime.event_claim_recovery%ROWTYPE; final_status text;
BEGIN
  SELECT * INTO state_row FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR state_row.state<>4 OR state_row.player_present THEN
    RAISE EXCEPTION 'claim reconciliation requires frozen recovering runtime';
  END IF;
  IF p_recovery_key IS NULL OR length(p_recovery_key) NOT BETWEEN 1 AND 128
     OR p_decision NOT IN ('effect_committed','effect_absent','indeterminate')
     OR p_owner_domain IS NULL OR p_owner_domain !~ '^[a-z][a-z0-9_]{1,47}$'
     OR p_owner_response_ref IS NULL OR length(p_owner_response_ref) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_approval_ref IS NULL OR length(p_approval_ref) NOT BETWEEN 1 AND 200
     OR p_reason_code IS NULL OR p_reason_code !~ '^[a-z][a-z0-9_]{0,63}$' THEN
    RAISE EXCEPTION 'invalid recovery decision or missing provenance';
  END IF;
  SELECT * INTO prior FROM sw_runtime.event_claim_recovery WHERE recovery_key=p_recovery_key;
  IF FOUND THEN
    IF (prior.event_id,prior.prior_claim_token,prior.decision,prior.owner_domain,
        prior.owner_response_ref,prior.outcome_ref,prior.actor_ref,prior.approval_ref,
        prior.reason_code,prior.checkpoint_id)
       IS DISTINCT FROM
       (p_event_id,p_claim_token,p_decision,p_owner_domain,p_owner_response_ref,
        p_outcome_ref,p_actor_ref,p_approval_ref,p_reason_code,p_checkpoint_id) THEN
      RAISE EXCEPTION 'recovery key conflicts with prior decision';
    END IF;
    RETURN prior.resulting_status;
  END IF;
  LOCK TABLE sw_runtime.event_work IN ACCESS EXCLUSIVE MODE;
  SELECT * INTO work_row FROM sw_runtime.event_work WHERE event_id=p_event_id FOR UPDATE;
  IF NOT FOUND OR work_row.status<>'claimed' OR work_row.claim_token IS DISTINCT FROM p_claim_token THEN
    RAISE EXCEPTION 'claimed event or claim token is stale';
  END IF;
  IF work_row.owner_domain<>p_owner_domain THEN RAISE EXCEPTION 'reconciliation owner does not match event owner domain'; END IF;
  IF p_decision='effect_committed' THEN
    IF p_outcome_ref IS NULL OR length(p_outcome_ref) NOT BETWEEN 1 AND 200 THEN
      RAISE EXCEPTION 'committed effect requires durable owner outcome reference';
    END IF;
    final_status:='completed';
  ELSIF p_decision='effect_absent' THEN
    IF p_outcome_ref IS NOT NULL THEN RAISE EXCEPTION 'absent effect cannot carry an outcome reference'; END IF;
    final_status:='failed';
  ELSE
    IF p_outcome_ref IS NOT NULL THEN RAISE EXCEPTION 'indeterminate effect cannot carry an outcome reference'; END IF;
    final_status:='quarantined';
  END IF;
  PERFORM set_config('sw_runtime.recovery_authorized','on',true);
  ALTER TABLE sw_runtime.event_work DISABLE TRIGGER event_work_write_guard;
  UPDATE sw_runtime.event_work SET status=final_status,claim_token=NULL,outcome_ref=p_outcome_ref,
    last_error_code=CASE WHEN final_status='failed' THEN 'recovery_effect_absent'
                         WHEN final_status='quarantined' THEN 'recovery_indeterminate' ELSE NULL END,
    retry_after_tick=CASE WHEN final_status='failed' THEN state_row.world_tick ELSE retry_after_tick END
    WHERE event_id=p_event_id;
  ALTER TABLE sw_runtime.event_work ENABLE TRIGGER event_work_write_guard;
  INSERT INTO sw_runtime.event_work_attempt(event_id,attempt_no,attempt_status,world_tick,error_code,outcome_ref)
  VALUES(p_event_id,work_row.attempt_count,final_status,state_row.world_tick,
    CASE WHEN final_status='failed' THEN 'recovery_effect_absent'
         WHEN final_status='quarantined' THEN 'recovery_indeterminate' ELSE NULL END,p_outcome_ref);
  INSERT INTO sw_runtime.event_claim_recovery(
    recovery_key,event_id,prior_claim_token,decision,owner_domain,owner_response_ref,
    outcome_ref,actor_ref,approval_ref,reason_code,checkpoint_id,world_tick,resulting_status
  ) VALUES(p_recovery_key,p_event_id,p_claim_token,p_decision,p_owner_domain,p_owner_response_ref,
    p_outcome_ref,p_actor_ref,p_approval_ref,p_reason_code,p_checkpoint_id,state_row.world_tick,final_status);
  RETURN final_status;
END
$bp39$;

CREATE FUNCTION sw_runtime.resolve_quarantined_event_claim(
  p_event_id bigint,p_original_claim_token uuid,p_decision text,p_owner_domain text,
  p_owner_response_ref text,p_outcome_ref text,p_actor_ref text,p_approval_ref text,
  p_reason_code text,p_recovery_key text,p_checkpoint_id uuid DEFAULT NULL
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime AS $bp39$
DECLARE state_row sw_runtime.state%ROWTYPE; work_row sw_runtime.event_work%ROWTYPE;
  prior sw_runtime.event_claim_recovery%ROWTYPE; existing sw_runtime.event_claim_recovery%ROWTYPE;
  final_status text;
BEGIN
  SELECT * INTO state_row FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR state_row.state<>4 OR state_row.player_present THEN
    RAISE EXCEPTION 'quarantine resolution requires frozen recovering runtime';
  END IF;
  IF p_decision NOT IN ('effect_committed','effect_absent')
     OR p_owner_domain IS NULL OR p_owner_domain !~ '^[a-z][a-z0-9_]{1,47}$'
     OR p_owner_response_ref IS NULL OR length(p_owner_response_ref) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_approval_ref IS NULL OR length(p_approval_ref) NOT BETWEEN 1 AND 200
     OR p_reason_code IS NULL OR p_reason_code !~ '^[a-z][a-z0-9_]{0,63}$'
     OR p_recovery_key IS NULL OR length(p_recovery_key) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'invalid quarantine resolution or missing provenance';
  END IF;
  SELECT * INTO existing FROM sw_runtime.event_claim_recovery WHERE recovery_key=p_recovery_key;
  IF FOUND THEN
    IF (existing.event_id,existing.prior_claim_token,existing.decision,existing.owner_domain,
        existing.owner_response_ref,existing.outcome_ref,existing.actor_ref,existing.approval_ref,
        existing.reason_code,existing.checkpoint_id)
       IS DISTINCT FROM
       (p_event_id,p_original_claim_token,p_decision,p_owner_domain,p_owner_response_ref,
        p_outcome_ref,p_actor_ref,p_approval_ref,p_reason_code,p_checkpoint_id) THEN
      RAISE EXCEPTION 'quarantine resolution key conflicts with prior decision';
    END IF;
    RETURN existing.resulting_status;
  END IF;
  SELECT * INTO prior FROM sw_runtime.event_claim_recovery
    WHERE event_id=p_event_id AND prior_claim_token=p_original_claim_token AND decision='indeterminate'
    ORDER BY recovery_id DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'no matching indeterminate recovery record exists'; END IF;
  LOCK TABLE sw_runtime.event_work IN ACCESS EXCLUSIVE MODE;
  SELECT * INTO work_row FROM sw_runtime.event_work WHERE event_id=p_event_id FOR UPDATE;
  IF NOT FOUND OR work_row.status<>'quarantined' OR work_row.owner_domain<>p_owner_domain THEN
    RAISE EXCEPTION 'quarantined work or owner does not match resolution';
  END IF;
  IF p_decision='effect_committed' THEN
    IF p_outcome_ref IS NULL OR length(p_outcome_ref) NOT BETWEEN 1 AND 200 THEN
      RAISE EXCEPTION 'committed effect requires durable owner outcome reference';
    END IF;
    final_status:='completed';
  ELSE
    IF p_outcome_ref IS NOT NULL THEN RAISE EXCEPTION 'absent effect cannot carry an outcome reference'; END IF;
    final_status:='failed';
  END IF;
  PERFORM set_config('sw_runtime.recovery_authorized','on',true);
  ALTER TABLE sw_runtime.event_work DISABLE TRIGGER event_work_write_guard;
  UPDATE sw_runtime.event_work SET status=final_status,claim_token=NULL,outcome_ref=p_outcome_ref,
    last_error_code=CASE WHEN final_status='failed' THEN 'recovery_effect_absent' ELSE NULL END,
    retry_after_tick=CASE WHEN final_status='failed' THEN state_row.world_tick ELSE retry_after_tick END
    WHERE event_id=p_event_id;
  ALTER TABLE sw_runtime.event_work ENABLE TRIGGER event_work_write_guard;
  INSERT INTO sw_runtime.event_work_attempt(event_id,attempt_no,attempt_status,world_tick,error_code,outcome_ref)
  VALUES(p_event_id,work_row.attempt_count,final_status,state_row.world_tick,
    CASE WHEN final_status='failed' THEN 'recovery_effect_absent' ELSE NULL END,p_outcome_ref);
  INSERT INTO sw_runtime.event_claim_recovery(
    recovery_key,event_id,prior_claim_token,decision,owner_domain,owner_response_ref,
    outcome_ref,actor_ref,approval_ref,reason_code,checkpoint_id,world_tick,resulting_status
  ) VALUES(p_recovery_key,p_event_id,p_original_claim_token,p_decision,p_owner_domain,p_owner_response_ref,
    p_outcome_ref,p_actor_ref,p_approval_ref,p_reason_code,p_checkpoint_id,state_row.world_tick,final_status);
  RETURN final_status;
END
$bp39$;

CREATE FUNCTION sw_runtime.capture_checkpoint_manifest(
  p_source_environment text,p_source_project text,p_source_branch text,
  p_source_database text,p_actor_ref text,p_approval_ref text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime,sw_core,sw_people,sw_property AS $bp39$
DECLARE
  s sw_runtime.state%ROWTYPE; cfg sw_runtime.active_temporal_configuration%ROWTYPE;
  cfg_hash text; schema_mark integer; event_total bigint; event_watermark bigint;
  work_counts jsonb; people_total integer; business_total bigint;
  digest_value text; new_id uuid:=gen_random_uuid();
BEGIN
  IF current_setting('transaction_isolation') NOT IN ('repeatable read','serializable') THEN
    RAISE EXCEPTION 'checkpoint capture requires repeatable read or serializable transaction';
  END IF;
  IF p_source_environment IS NULL OR length(p_source_environment) NOT BETWEEN 1 AND 80
     OR p_source_project IS NULL OR length(p_source_project) NOT BETWEEN 1 AND 120
     OR p_source_branch IS NULL OR length(p_source_branch) NOT BETWEEN 1 AND 120
     OR p_source_database IS NULL OR length(p_source_database) NOT BETWEEN 1 AND 120
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_approval_ref IS NULL OR length(p_approval_ref) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'checkpoint source identity, actor and approval are required';
  END IF;
  SELECT * INTO s FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'runtime singleton is missing'; END IF;
  SELECT COALESCE(max(version),0) INTO schema_mark FROM sw_core.schema_migration;
  SELECT count(*),max(event_id) INTO event_total,event_watermark FROM sw_core.simulation_event;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb)
    INTO work_counts FROM (SELECT status,count(*) n FROM sw_runtime.event_work GROUP BY status) q;
  SELECT * INTO cfg FROM sw_runtime.active_temporal_configuration WHERE singleton=1;
  IF FOUND THEN
    SELECT content_sha256 INTO cfg_hash FROM sw_runtime.temporal_configuration
    WHERE configuration_id=cfg.configuration_id AND configuration_version=cfg.configuration_version;
  ELSE
    cfg_hash:=NULL;
  END IF;
  SELECT living_included INTO people_total FROM sw_people.population_counter WHERE singleton=1;
  IF to_regclass('sw_property.business') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_property.business' INTO business_total;
  ELSE
    business_total:=NULL;
  END IF;
  digest_value:=md5(concat_ws('|',new_id::text,2,p_source_environment,p_source_project,
    p_source_branch,p_source_database,schema_mark,s.state,s.player_present,s.world_tick,
    event_watermark,event_total,work_counts::text,
    cfg.configuration_id,cfg.configuration_version,cfg_hash,people_total,business_total,
    'repeatable_read',p_actor_ref,p_approval_ref));
  INSERT INTO sw_runtime.checkpoint_manifest(
    checkpoint_id,source_environment,source_project,source_branch,source_database,
    schema_watermark,runtime_state,player_present,world_tick,last_event_id,event_count,
    event_work_counts,active_configuration_id,active_configuration_version,
    active_configuration_sha256,population_count,business_count,manifest_digest,actor_ref,approval_ref
  ) VALUES (
    new_id,p_source_environment,p_source_project,p_source_branch,p_source_database,
    schema_mark,s.state,s.player_present,s.world_tick,event_watermark,event_total,work_counts,
    cfg.configuration_id,cfg.configuration_version,cfg_hash,people_total,business_total,
    digest_value,p_actor_ref,p_approval_ref
  );
  PERFORM sw_runtime.capture_domain_record_manifest(new_id);
  RETURN new_id;
END
$bp39$;

CREATE FUNCTION sw_runtime.validate_checkpoint_manifest(p_checkpoint_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime,sw_core,sw_people,sw_property AS $bp39$
DECLARE m sw_runtime.checkpoint_manifest%ROWTYPE; s sw_runtime.state%ROWTYPE;
  cfg sw_runtime.active_temporal_configuration%ROWTYPE; cfg_hash text;
  schema_now integer; event_now bigint; event_max bigint; work_now jsonb;
  people_now integer; business_now bigint; gates jsonb; ok boolean;
BEGIN
  SELECT * INTO m FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'checkpoint manifest does not exist'; END IF;
  SELECT * INTO s FROM sw_runtime.state WHERE singleton=1;
  SELECT COALESCE(max(version),0) INTO schema_now FROM sw_core.schema_migration;
  SELECT count(*),max(event_id) INTO event_now,event_max FROM sw_core.simulation_event;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb)
    INTO work_now FROM (SELECT status,count(*) n FROM sw_runtime.event_work GROUP BY status) q;
  SELECT * INTO cfg FROM sw_runtime.active_temporal_configuration WHERE singleton=1;
  IF FOUND THEN
    SELECT content_sha256 INTO cfg_hash FROM sw_runtime.temporal_configuration
    WHERE configuration_id=cfg.configuration_id AND configuration_version=cfg.configuration_version;
  ELSE
    cfg_hash:=NULL;
  END IF;
  SELECT living_included INTO people_now FROM sw_people.population_counter WHERE singleton=1;
  IF to_regclass('sw_property.business') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_property.business' INTO business_now;
  ELSE
    business_now:=NULL;
  END IF;
  gates:=jsonb_build_object(
    'schema_watermark',jsonb_build_object('status',CASE WHEN schema_now=m.schema_watermark THEN 'pass' ELSE 'fail' END),
    'runtime_and_tick',jsonb_build_object('status',CASE WHEN s.state=m.runtime_state AND s.player_present=m.player_present AND s.world_tick=m.world_tick THEN 'pass' ELSE 'fail' END),
    'event_watermark',jsonb_build_object('status',CASE WHEN event_now=m.event_count AND event_max IS NOT DISTINCT FROM m.last_event_id THEN 'pass' ELSE 'fail' END),
    'event_work',jsonb_build_object('status',CASE WHEN work_now=m.event_work_counts THEN 'pass' ELSE 'fail' END),
    'temporal_configuration',jsonb_build_object('status',CASE WHEN cfg.configuration_id IS NOT DISTINCT FROM m.active_configuration_id AND cfg.configuration_version IS NOT DISTINCT FROM m.active_configuration_version AND cfg_hash IS NOT DISTINCT FROM m.active_configuration_sha256 THEN 'pass' ELSE 'fail' END),
    'population_cap',jsonb_build_object('status',CASE WHEN people_now=m.population_count AND people_now<=10000 THEN 'pass' ELSE 'fail' END),
    'business_minimum',jsonb_build_object('status',CASE WHEN business_now IS NULL OR m.business_count IS NULL THEN 'not_executed' WHEN business_now=m.business_count AND business_now>=10000 THEN 'pass' ELSE 'fail' END),
    'manifest_identity',jsonb_build_object('status',CASE WHEN m.manifest_digest=md5(concat_ws('|',m.checkpoint_id::text,m.format_version,m.source_environment,m.source_project,m.source_branch,m.source_database,m.schema_watermark,m.runtime_state,m.player_present,m.world_tick,m.last_event_id,m.event_count,m.event_work_counts::text,m.active_configuration_id,m.active_configuration_version,m.active_configuration_sha256,m.population_count,m.business_count,'repeatable_read',m.actor_ref,m.approval_ref)) THEN 'pass' ELSE 'fail' END),
    'structural_integrity',jsonb_build_object('status',CASE WHEN NOT EXISTS(SELECT 1 FROM pg_constraint WHERE contype='f' AND NOT convalidated) THEN 'pass' ELSE 'fail' END),
    'append_only_history',jsonb_build_object('status',CASE WHEN EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='event_work_attempt_immutable' AND NOT tgisinternal) AND EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='event_claim_recovery_immutable' AND NOT tgisinternal) THEN 'pass' ELSE 'fail' END),
    'permission_hidden_truth',jsonb_build_object('status',CASE WHEN
      NOT has_table_privilege('sw_game_command','sw_runtime.checkpoint_manifest','SELECT')
      AND NOT has_table_privilege('sw_game_readonly','sw_runtime.checkpoint_manifest','SELECT')
      AND NOT has_table_privilege('sw_game_command','sw_runtime.event_claim_recovery','SELECT')
      AND NOT has_table_privilege('sw_game_readonly','sw_runtime.event_claim_recovery','SELECT')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.validate_checkpoint_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.validate_checkpoint_manifest(uuid)','EXECUTE')
      AND NOT has_table_privilege('sw_game_command','sw_runtime.checkpoint_domain_record_manifest','SELECT')
      AND NOT has_table_privilege('sw_game_readonly','sw_runtime.checkpoint_domain_record_manifest','SELECT')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.capture_domain_record_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.capture_domain_record_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.validate_domain_record_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.validate_domain_record_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.reconcile_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.reconcile_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.resolve_quarantined_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.resolve_quarantined_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.finish_event_claim_recovery(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.finish_event_claim_recovery(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.begin_event_claim_recovery(text,text)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.begin_event_claim_recovery(text,text)','EXECUTE')
      THEN 'pass' ELSE 'fail' END),
    'domain_record_manifest',sw_runtime.validate_domain_record_manifest(p_checkpoint_id),
    'player_absence_freeze',jsonb_build_object('status',CASE WHEN NOT s.player_present OR s.state<>2 THEN 'pass' ELSE 'not_executed' END),
    'evidence_identity',jsonb_build_object('status',CASE WHEN m.actor_ref<>'' AND m.approval_ref<>'' AND m.source_environment<>'' THEN 'pass' ELSE 'fail' END)
  );
  SELECT bool_and(value->>'status'='pass') INTO ok FROM jsonb_each(gates);
  UPDATE sw_runtime.checkpoint_manifest SET validation_state=CASE WHEN ok THEN 'validated' ELSE 'failed' END
    WHERE checkpoint_id=p_checkpoint_id AND validation_state='captured';
  RETURN jsonb_build_object('checkpoint_id',p_checkpoint_id,'valid',COALESCE(ok,false),'gates',gates);
END
$bp39$;

CREATE FUNCTION sw_runtime.finish_event_claim_recovery(p_checkpoint_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_runtime AS $bp39$
DECLARE s sw_runtime.state%ROWTYPE; m sw_runtime.checkpoint_manifest%ROWTYPE;
  cfg sw_runtime.active_temporal_configuration%ROWTYPE; cfg_hash text;
  validation_report jsonb;
BEGIN
  SELECT * INTO s FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR s.state<>4 OR s.player_present THEN RAISE EXCEPTION 'runtime is not in frozen recovery state'; END IF;
  SELECT * INTO m FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'recovery checkpoint does not exist'; END IF;
  SELECT * INTO cfg FROM sw_runtime.active_temporal_configuration WHERE singleton=1;
  IF FOUND THEN
    SELECT content_sha256 INTO cfg_hash FROM sw_runtime.temporal_configuration
      WHERE configuration_id=cfg.configuration_id AND configuration_version=cfg.configuration_version;
  ELSE cfg_hash:=NULL; END IF;
  IF cfg.configuration_id IS DISTINCT FROM m.active_configuration_id
     OR cfg.configuration_version IS DISTINCT FROM m.active_configuration_version
     OR cfg_hash IS DISTINCT FROM m.active_configuration_sha256 THEN
    RAISE EXCEPTION 'recovery checkpoint temporal configuration does not match the active configuration';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_runtime.event_work WHERE status IN ('claimed','quarantined')) THEN
    RAISE EXCEPTION 'unresolved or quarantined event claims block recovery completion';
  END IF;
  validation_report:=sw_runtime.validate_checkpoint_manifest(p_checkpoint_id);
  IF validation_report->'gates'->'schema_watermark'->>'status'<>'pass'
     OR validation_report->'gates'->'runtime_and_tick'->>'status'<>'pass'
     OR validation_report->'gates'->'event_watermark'->>'status'<>'pass'
     OR validation_report->'gates'->'event_work'->>'status'<>'pass'
     OR validation_report->'gates'->'temporal_configuration'->>'status'<>'pass'
     OR validation_report->'gates'->'population_cap'->>'status'<>'pass'
     OR validation_report->'gates'->'manifest_identity'->>'status'<>'pass'
     OR validation_report->'gates'->'structural_integrity'->>'status'<>'pass'
     OR validation_report->'gates'->'append_only_history'->>'status'<>'pass'
     OR validation_report->'gates'->'permission_hidden_truth'->>'status'<>'pass'
     OR validation_report->'gates'->'domain_record_manifest'->>'status'<>'pass'
     OR validation_report->'gates'->'player_absence_freeze'->>'status'<>'pass'
     OR validation_report->'gates'->'evidence_identity'->>'status'<>'pass'
     OR (m.business_count IS NOT NULL AND m.business_count>=10000
         AND validation_report->'gates'->'business_minimum'->>'status'<>'pass') THEN
    RAISE EXCEPTION 'recovery checkpoint failed required integrity gates: %',validation_report;
  END IF;
  PERFORM set_config('sw_runtime.recovery_authorized','on',true);
  UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1;
  PERFORM set_config('sw_runtime.recovery_authorized','off',true);
  RETURN true;
END
$bp39$;

REVOKE ALL ON sw_runtime.checkpoint_manifest,sw_runtime.checkpoint_domain_record_manifest,
  sw_runtime.event_claim_recovery FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.reject_bp39_audit_mutation() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.guard_checkpoint_manifest_update() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.capture_domain_record_manifest(uuid) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.validate_checkpoint_manifest(uuid) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.validate_domain_record_manifest(uuid) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.begin_event_claim_recovery(text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.reconcile_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.resolve_quarantined_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.finish_event_claim_recovery(uuid) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text),
  sw_runtime.capture_domain_record_manifest(uuid),sw_runtime.validate_checkpoint_manifest(uuid),
  sw_runtime.validate_domain_record_manifest(uuid),sw_runtime.begin_event_claim_recovery(text,text),
  sw_runtime.reconcile_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid),
  sw_runtime.resolve_quarantined_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid),
  sw_runtime.finish_event_claim_recovery(uuid) TO sw_migration_executor;

RESET ROLE;
COMMIT;
