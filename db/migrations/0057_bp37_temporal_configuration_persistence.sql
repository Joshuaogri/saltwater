-- Saltwater production migration 0057: BP37-03 temporal configuration registry and activation.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('TEMPORAL_CONFIGURATION_ACTIVATED',
        'A versioned temporal configuration was activated at the committed world tick')
ON CONFLICT (event_code) DO NOTHING;

CREATE TABLE sw_runtime.temporal_configuration (
  configuration_id text NOT NULL CHECK (configuration_id ~ '^[a-z][a-z0-9_.-]{1,79}$'),
  configuration_version integer NOT NULL CHECK (configuration_version >= 1),
  payload jsonb NOT NULL CHECK (jsonb_typeof(payload)='object'),
  canonical_payload text NOT NULL,
  content_sha256 text NOT NULL CHECK (content_sha256 ~ '^[0-9a-f]{64}$'),
  actor_ref text NOT NULL CHECK (length(actor_ref) BETWEEN 1 AND 200),
  approval_ref text NOT NULL CHECK (length(approval_ref) BETWEEN 1 AND 200),
  source_ref text NOT NULL CHECK (length(source_ref) BETWEEN 1 AND 200),
  registered_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  PRIMARY KEY(configuration_id,configuration_version),
  CHECK (canonical_payload=payload::text),
  CHECK (payload->>'format'='saltwater.temporal-configuration'),
  CHECK ((payload->>'format_version')::integer=1),
  CHECK (payload->>'configuration_id'=configuration_id),
  CHECK ((payload->>'configuration_version')::integer=configuration_version),
  CHECK (jsonb_typeof(payload->'calendar')='object'),
  CHECK (jsonb_typeof(payload->'timezone')='object')
);
CREATE INDEX temporal_configuration_registered_idx
  ON sw_runtime.temporal_configuration(registered_at DESC);

CREATE TABLE sw_runtime.active_temporal_configuration (
  singleton smallint PRIMARY KEY CHECK (singleton=1),
  configuration_id text NOT NULL,
  configuration_version integer NOT NULL,
  activated_tick bigint NOT NULL CHECK (activated_tick>=0),
  activation_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  actor_ref text NOT NULL CHECK (length(actor_ref) BETWEEN 1 AND 200),
  approval_ref text NOT NULL CHECK (length(approval_ref) BETWEEN 1 AND 200),
  FOREIGN KEY(configuration_id,configuration_version)
    REFERENCES sw_runtime.temporal_configuration(configuration_id,configuration_version)
);

CREATE TABLE sw_runtime.temporal_configuration_activation (
  activation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  idempotency_key text NOT NULL UNIQUE CHECK (length(idempotency_key) BETWEEN 1 AND 128),
  configuration_id text NOT NULL,
  configuration_version integer NOT NULL,
  content_sha256 text NOT NULL CHECK (content_sha256 ~ '^[0-9a-f]{64}$'),
  activated_tick bigint NOT NULL CHECK (activated_tick>=0),
  activation_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  actor_ref text NOT NULL CHECK (length(actor_ref) BETWEEN 1 AND 200),
  approval_ref text NOT NULL CHECK (length(approval_ref) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  FOREIGN KEY(configuration_id,configuration_version)
    REFERENCES sw_runtime.temporal_configuration(configuration_id,configuration_version)
);

CREATE FUNCTION sw_runtime.reject_temporal_configuration_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp37$
BEGIN
  RAISE EXCEPTION 'temporal configuration registry and activation history are append-only';
END
$bp37$;

CREATE TRIGGER temporal_configuration_immutable
BEFORE UPDATE OR DELETE ON sw_runtime.temporal_configuration
FOR EACH ROW EXECUTE FUNCTION sw_runtime.reject_temporal_configuration_mutation();

CREATE TRIGGER temporal_configuration_activation_immutable
BEFORE UPDATE OR DELETE ON sw_runtime.temporal_configuration_activation
FOR EACH ROW EXECUTE FUNCTION sw_runtime.reject_temporal_configuration_mutation();

CREATE FUNCTION sw_runtime.guard_active_temporal_configuration()
RETURNS trigger LANGUAGE plpgsql AS $bp37$
BEGIN
  IF current_setting('sw_runtime.temporal_configuration_authorized',true) IS DISTINCT FROM 'on'
     OR current_user IS DISTINCT FROM pg_get_userbyid((
       SELECT p.proowner FROM pg_catalog.pg_proc p
       WHERE p.oid='sw_runtime.activate_temporal_configuration(text,integer,bigint,text,text,text)'::regprocedure
     )) THEN
    RAISE EXCEPTION 'active temporal configuration requires the controlled activation function';
  END IF;
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'active temporal configuration cannot be deleted';
  END IF;
  RETURN NEW;
END
$bp37$;

CREATE TRIGGER active_temporal_configuration_guard
BEFORE INSERT OR UPDATE OR DELETE ON sw_runtime.active_temporal_configuration
FOR EACH ROW EXECUTE FUNCTION sw_runtime.guard_active_temporal_configuration();

CREATE FUNCTION sw_runtime.register_temporal_configuration(
  p_configuration_id text,
  p_configuration_version integer,
  p_payload jsonb,
  p_actor_ref text,
  p_approval_ref text,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,public
AS $bp37$
DECLARE
  canonical text;
  fingerprint text;
  prior sw_runtime.temporal_configuration%ROWTYPE;
BEGIN
  IF p_configuration_id IS NULL OR p_configuration_id !~ '^[a-z][a-z0-9_.-]{1,79}$'
     OR p_configuration_version IS NULL OR p_configuration_version<1
     OR p_payload IS NULL OR jsonb_typeof(p_payload)<>'object'
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_approval_ref IS NULL OR length(p_approval_ref) NOT BETWEEN 1 AND 200
     OR p_source_ref IS NULL OR length(p_source_ref) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'invalid temporal configuration or missing registration provenance';
  END IF;
  IF p_payload->>'format' IS DISTINCT FROM 'saltwater.temporal-configuration'
     OR COALESCE((p_payload->>'format_version')::integer,0)<>1
     OR p_payload->>'configuration_id' IS DISTINCT FROM p_configuration_id
     OR COALESCE((p_payload->>'configuration_version')::integer,0)<>p_configuration_version
     OR jsonb_typeof(p_payload->'calendar') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_payload->'timezone') IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'temporal configuration payload identity or structure is invalid';
  END IF;
  canonical:=p_payload::text;
  fingerprint:=encode(public.digest(convert_to(canonical,'UTF8'),'sha256'),'hex');
  SELECT * INTO prior FROM sw_runtime.temporal_configuration
    WHERE configuration_id=p_configuration_id
      AND configuration_version=p_configuration_version;
  IF FOUND THEN
    IF prior.canonical_payload<>canonical OR prior.content_sha256<>fingerprint
       OR prior.actor_ref<>p_actor_ref OR prior.approval_ref<>p_approval_ref
       OR prior.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'configuration ID/version already exists with different content';
    END IF;
    RETURN prior.content_sha256;
  END IF;
  INSERT INTO sw_runtime.temporal_configuration(
    configuration_id,configuration_version,payload,canonical_payload,content_sha256,
    actor_ref,approval_ref,source_ref
  ) VALUES (
    p_configuration_id,p_configuration_version,p_payload,canonical,fingerprint,
    p_actor_ref,p_approval_ref,p_source_ref
  );
  RETURN fingerprint;
END
$bp37$;

CREATE FUNCTION sw_runtime.get_active_temporal_configuration()
RETURNS TABLE(
  configuration_id text,
  configuration_version integer,
  payload jsonb,
  content_sha256 text,
  activated_tick bigint,
  activation_event_id bigint
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime
AS $bp37$
  SELECT a.configuration_id,a.configuration_version,c.payload,c.content_sha256,
         a.activated_tick,a.activation_event_id
  FROM sw_runtime.active_temporal_configuration a
  JOIN sw_runtime.temporal_configuration c
    USING(configuration_id,configuration_version)
  WHERE a.singleton=1
    AND c.content_sha256=encode(public.digest(convert_to(c.canonical_payload,'UTF8'),'sha256'),'hex')
$bp37$;

CREATE FUNCTION sw_runtime.activate_temporal_configuration(
  p_configuration_id text,
  p_configuration_version integer,
  p_expected_world_tick bigint,
  p_idempotency_key text,
  p_actor_ref text,
  p_approval_ref text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_core
AS $bp37$
DECLARE
  state_row sw_runtime.state%ROWTYPE;
  config_row sw_runtime.temporal_configuration%ROWTYPE;
  prior sw_runtime.temporal_configuration_activation%ROWTYPE;
  event_type smallint;
  new_event_id bigint;
BEGIN
  SELECT * INTO state_row FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR state_row.state<>2 OR NOT state_row.player_present THEN
    RAISE EXCEPTION 'temporal configuration activation requires running player-present runtime';
  END IF;
  IF p_expected_world_tick IS NULL OR p_expected_world_tick<>state_row.world_tick THEN
    RAISE EXCEPTION 'temporal configuration activation tick is stale';
  END IF;
  IF p_idempotency_key IS NULL OR length(p_idempotency_key) NOT BETWEEN 1 AND 128
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_approval_ref IS NULL OR length(p_approval_ref) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'activation idempotency key and provenance are required';
  END IF;
  SELECT * INTO config_row FROM sw_runtime.temporal_configuration
    WHERE configuration_id=p_configuration_id
      AND configuration_version=p_configuration_version;
  IF NOT FOUND OR config_row.content_sha256<>
      encode(public.digest(convert_to(config_row.canonical_payload,'UTF8'),'sha256'),'hex') THEN
    RAISE EXCEPTION 'temporal configuration is missing or its fingerprint is invalid';
  END IF;
  SELECT * INTO prior FROM sw_runtime.temporal_configuration_activation
    WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF (prior.configuration_id,prior.configuration_version,prior.content_sha256,
        prior.activated_tick,prior.actor_ref,prior.approval_ref)
       IS DISTINCT FROM
       (p_configuration_id,p_configuration_version,config_row.content_sha256,
        state_row.world_tick,p_actor_ref,p_approval_ref) THEN
      RAISE EXCEPTION 'activation idempotency key conflicts with prior activation';
    END IF;
    RETURN prior.activation_event_id;
  END IF;
  SELECT event_type_id INTO event_type FROM sw_core.event_type
    WHERE event_code='TEMPORAL_CONFIGURATION_ACTIVATED';
  IF event_type IS NULL THEN RAISE EXCEPTION 'temporal activation event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,idempotency_key,source_ref,attributes
  ) VALUES (
    event_type,transaction_timestamp(),state_row.world_tick,
    'temporal-config:'||p_idempotency_key,'bp37.temporal-configuration',
    jsonb_build_object('configuration_id',p_configuration_id,
      'configuration_version',p_configuration_version,
      'content_sha256',config_row.content_sha256)
  ) RETURNING event_id INTO new_event_id;
  PERFORM set_config('sw_runtime.temporal_configuration_authorized','on',true);
  INSERT INTO sw_runtime.active_temporal_configuration(
    singleton,configuration_id,configuration_version,activated_tick,
    activation_event_id,actor_ref,approval_ref
  ) VALUES (1,p_configuration_id,p_configuration_version,state_row.world_tick,
    new_event_id,p_actor_ref,p_approval_ref)
  ON CONFLICT(singleton) DO UPDATE SET
    configuration_id=EXCLUDED.configuration_id,
    configuration_version=EXCLUDED.configuration_version,
    activated_tick=EXCLUDED.activated_tick,
    activation_event_id=EXCLUDED.activation_event_id,
    actor_ref=EXCLUDED.actor_ref,
    approval_ref=EXCLUDED.approval_ref;
  PERFORM set_config('sw_runtime.temporal_configuration_authorized','off',true);
  INSERT INTO sw_runtime.temporal_configuration_activation(
    idempotency_key,configuration_id,configuration_version,content_sha256,
    activated_tick,activation_event_id,actor_ref,approval_ref
  ) VALUES (
    p_idempotency_key,p_configuration_id,p_configuration_version,
    config_row.content_sha256,state_row.world_tick,new_event_id,p_actor_ref,p_approval_ref
  );
  UPDATE sw_runtime.state SET last_event_id=new_event_id WHERE singleton=1;
  RETURN new_event_id;
END
$bp37$;


-- BP37-03 / BP39-01 binding: checkpoint manifests pin the exact active calendar.
ALTER TABLE sw_runtime.checkpoint_manifest
  ADD COLUMN temporal_configuration_id text,
  ADD COLUMN temporal_configuration_version integer,
  ADD COLUMN temporal_configuration_sha256 text,
  ADD COLUMN temporal_configuration_activated_tick bigint,
  ADD COLUMN temporal_configuration_activation_event_id bigint
    REFERENCES sw_core.simulation_event(event_id),
  ADD CONSTRAINT checkpoint_temporal_configuration_pair_ck CHECK (
    (temporal_configuration_id IS NULL AND temporal_configuration_version IS NULL
      AND temporal_configuration_sha256 IS NULL
      AND temporal_configuration_activated_tick IS NULL
      AND temporal_configuration_activation_event_id IS NULL)
    OR
    (temporal_configuration_id IS NOT NULL AND temporal_configuration_version>=1
      AND temporal_configuration_sha256 ~ '^[0-9a-f]{64}
  sw_runtime.active_temporal_configuration,
  sw_runtime.temporal_configuration_activation FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.register_temporal_configuration(text,integer,jsonb,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.activate_temporal_configuration(text,integer,bigint,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.get_active_temporal_configuration() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.reject_temporal_configuration_mutation() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.guard_active_temporal_configuration() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.register_temporal_configuration(text,integer,jsonb,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_runtime.activate_temporal_configuration(text,integer,bigint,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_runtime.get_active_temporal_configuration() TO sw_game_command,sw_game_readonly;

INSERT INTO sw_ops.schema_migration(version,migration_name)
VALUES (57,'bp37_temporal_configuration_persistence')
ON CONFLICT (version) DO NOTHING;

COMMIT;

      AND temporal_configuration_activated_tick>=0
      AND temporal_configuration_activation_event_id IS NOT NULL)
  ),
  ADD CONSTRAINT checkpoint_temporal_configuration_fk
    FOREIGN KEY(temporal_configuration_id,temporal_configuration_version)
    REFERENCES sw_runtime.temporal_configuration(configuration_id,configuration_version);

CREATE OR REPLACE FUNCTION sw_runtime.capture_checkpoint_manifest(
  p_source_environment text,p_source_project text,p_source_branch text,
  p_source_database text,p_actor_ref text,p_approval_ref text
) RETURNS uuid
LANGUAGE plpgsql AS $bp39$
DECLARE
  state_row sw_runtime.state%ROWTYPE;
  temporal_config_id text;
  temporal_config_version integer;
  temporal_config_sha256 text;
  temporal_activated_tick bigint;
  temporal_activation_event_id bigint;
  temporal_fingerprint_valid boolean;
  schema_mark integer;
  event_total bigint;
  event_watermark bigint;
  work_counts jsonb;
  sched_counts jsonb;
  people_total integer;
  business_total bigint;
  digest_value text;
  new_id uuid:=gen_random_uuid();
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
  SELECT * INTO state_row FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'runtime singleton is missing'; END IF;
  SELECT a.configuration_id,a.configuration_version,c.content_sha256,
         a.activated_tick,a.activation_event_id,
         (c.content_sha256=encode(public.digest(convert_to(c.canonical_payload,'UTF8'),'sha256'),'hex'))
    INTO temporal_config_id,temporal_config_version,temporal_config_sha256,
         temporal_activated_tick,temporal_activation_event_id,temporal_fingerprint_valid
    FROM sw_runtime.active_temporal_configuration a
    JOIN sw_runtime.temporal_configuration c
      USING(configuration_id,configuration_version)
    WHERE a.singleton=1;
  IF temporal_config_id IS NULL OR NOT temporal_fingerprint_valid THEN
    RAISE EXCEPTION 'checkpoint capture requires a valid active temporal configuration';
  END IF;
  SELECT COALESCE(max(version),0) INTO schema_mark FROM sw_ops.schema_migration;
  SELECT count(*),max(event_id) INTO event_total,event_watermark FROM sw_core.simulation_event;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb) INTO work_counts
    FROM (SELECT status,count(*) n FROM sw_runtime.event_work GROUP BY status) q;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb) INTO sched_counts
    FROM (SELECT status,count(*) n FROM sw_runtime.schedule GROUP BY status) q;
  SELECT living_included INTO people_total FROM sw_people.population_counter WHERE singleton=1;
  business_total:=sw_runtime.count_canonical_businesses();
  digest_value:=md5(concat_ws('|',new_id::text,1,p_source_environment,p_source_project,
    p_source_branch,p_source_database,schema_mark,state_row.state,state_row.player_present,
    state_row.world_tick,event_watermark,event_total,
    work_counts::text,sched_counts::text,people_total,business_total,'repeatable_read',
    COALESCE(temporal_config_id,'<none>'),
    COALESCE(temporal_config_version::text,'<none>'),
    COALESCE(temporal_config_sha256,'<none>'),
    COALESCE(temporal_activated_tick::text,'<none>'),
    COALESCE(temporal_activation_event_id::text,'<none>'),
    p_actor_ref,p_approval_ref));
  INSERT INTO sw_runtime.checkpoint_manifest(
    checkpoint_id,source_environment,source_project,source_branch,source_database,
    schema_watermark,runtime_state,player_present,world_tick,last_event_id,event_count,
    event_work_counts,schedule_counts,population_count,business_count,
    temporal_configuration_id,temporal_configuration_version,temporal_configuration_sha256,
    temporal_configuration_activated_tick,temporal_configuration_activation_event_id,
    manifest_digest,actor_ref,approval_ref
  ) VALUES (
    new_id,p_source_environment,p_source_project,p_source_branch,p_source_database,
    schema_mark,state_row.state,state_row.player_present,state_row.world_tick,
    event_watermark,event_total,work_counts,sched_counts,people_total,business_total,
    temporal_config_id,temporal_config_version,temporal_config_sha256,
    temporal_activated_tick,temporal_activation_event_id,
    digest_value,p_actor_ref,p_approval_ref
  );
  RETURN new_id;
END
$bp39$;

CREATE OR REPLACE FUNCTION sw_runtime.validate_checkpoint_manifest(p_checkpoint_id uuid)
RETURNS jsonb
LANGUAGE plpgsql AS $bp39$
DECLARE m sw_runtime.checkpoint_manifest%ROWTYPE;
  s sw_runtime.state%ROWTYPE;
  temporal_config_id text;
  temporal_config_version integer;
  temporal_config_sha256 text;
  temporal_activated_tick bigint;
  temporal_activation_event_id bigint;
  temporal_fingerprint_valid boolean;
  schema_now integer;
  event_now bigint;
  event_max bigint;
  work_now jsonb;
  sched_now jsonb;
  people_now integer;
  business_total bigint;
  gates jsonb;
  ok boolean;
BEGIN
  SELECT * INTO m FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'checkpoint manifest does not exist'; END IF;
  SELECT * INTO s FROM sw_runtime.state WHERE singleton=1;
  SELECT a.configuration_id,a.configuration_version,c.content_sha256,
         a.activated_tick,a.activation_event_id,
         (c.content_sha256=encode(public.digest(convert_to(c.canonical_payload,'UTF8'),'sha256'),'hex')) AS fingerprint_valid
    INTO temporal_config_id,temporal_config_version,temporal_config_sha256,
         temporal_activated_tick,temporal_activation_event_id,temporal_fingerprint_valid
    FROM sw_runtime.active_temporal_configuration a
    JOIN sw_runtime.temporal_configuration c
      USING(configuration_id,configuration_version)
    WHERE a.singleton=1;
  SELECT COALESCE(max(version),0) INTO schema_now FROM sw_ops.schema_migration;
  SELECT count(*),max(event_id) INTO event_now,event_max FROM sw_core.simulation_event;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb) INTO work_now
    FROM (SELECT status,count(*) n FROM sw_runtime.event_work GROUP BY status) q;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb) INTO sched_now
    FROM (SELECT status,count(*) n FROM sw_runtime.schedule GROUP BY status) q;
  SELECT living_included INTO people_now FROM sw_people.population_counter WHERE singleton=1;
  business_total:=sw_runtime.count_canonical_businesses();
  gates:=jsonb_build_object(
    'schema_watermark',jsonb_build_object('status',CASE WHEN schema_now=m.schema_watermark THEN 'pass' ELSE 'fail' END),
    'runtime_and_tick',jsonb_build_object('status',CASE WHEN s.state=m.runtime_state AND s.player_present=m.player_present AND s.world_tick=m.world_tick THEN 'pass' ELSE 'fail' END),
    'event_watermark',jsonb_build_object('status',CASE WHEN event_now=m.event_count AND event_max IS NOT DISTINCT FROM m.last_event_id THEN 'pass' ELSE 'fail' END),
    'event_work',jsonb_build_object('status',CASE WHEN work_now=m.event_work_counts THEN 'pass' ELSE 'fail' END),
    'schedules',jsonb_build_object('status',CASE WHEN sched_now=m.schedule_counts THEN 'pass' ELSE 'fail' END),
    'temporal_configuration',jsonb_build_object('status',CASE
      WHEN m.temporal_configuration_id IS NOT NULL AND temporal_config_id=m.temporal_configuration_id
       AND temporal_config_version=m.temporal_configuration_version
       AND temporal_config_sha256=m.temporal_configuration_sha256
       AND temporal_activated_tick=m.temporal_configuration_activated_tick
       AND temporal_activation_event_id=m.temporal_configuration_activation_event_id
       AND temporal_fingerprint_valid
       AND EXISTS(SELECT 1 FROM sw_runtime.temporal_configuration_activation x
         WHERE x.activation_event_id=m.temporal_configuration_activation_event_id
           AND x.configuration_id=m.temporal_configuration_id
           AND x.configuration_version=m.temporal_configuration_version
           AND x.content_sha256=m.temporal_configuration_sha256
           AND x.activated_tick=m.temporal_configuration_activated_tick)
      THEN 'pass' ELSE 'fail' END),
    'population_cap',jsonb_build_object('status',CASE WHEN people_now=m.population_count AND people_now<=10000 THEN 'pass' ELSE 'fail' END),
    'business_minimum',jsonb_build_object('status',CASE WHEN business_total IS NULL THEN 'not_executed' WHEN business_total>=10000 AND business_total=m.business_count THEN 'pass' ELSE 'fail' END),
    'manifest_identity',jsonb_build_object('status',CASE WHEN m.manifest_digest=md5(concat_ws('|',m.checkpoint_id::text,m.format_version,m.source_environment,m.source_project,m.source_branch,m.source_database,m.schema_watermark,m.runtime_state,m.player_present,m.world_tick,m.last_event_id,m.event_count,m.event_work_counts::text,m.schedule_counts::text,m.population_count,m.business_count,'repeatable_read',COALESCE(m.temporal_configuration_id,'<none>'),COALESCE(m.temporal_configuration_version::text,'<none>'),COALESCE(m.temporal_configuration_sha256,'<none>'),COALESCE(m.temporal_configuration_activated_tick::text,'<none>'),COALESCE(m.temporal_configuration_activation_event_id::text,'<none>'),m.actor_ref,m.approval_ref)) THEN 'pass' ELSE 'fail' END),
    'structural_integrity',jsonb_build_object('status',CASE WHEN NOT EXISTS(SELECT 1 FROM pg_constraint WHERE contype='f' AND NOT convalidated) THEN 'pass' ELSE 'fail' END),
    'append_only_history',jsonb_build_object('status',CASE WHEN EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='event_work_attempt_immutable' AND NOT tgisinternal) AND EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='event_claim_recovery_immutable' AND NOT tgisinternal) THEN 'pass' ELSE 'fail' END),
    'permission_hidden_truth',jsonb_build_object('status','not_executed'),
    'player_absence_freeze',jsonb_build_object('status',CASE WHEN NOT s.player_present OR s.state<>2 THEN 'pass' ELSE 'not_executed' END),
    'evidence_identity',jsonb_build_object('status',CASE WHEN m.actor_ref<>'' AND m.approval_ref<>'' AND m.source_environment<>'' THEN 'pass' ELSE 'fail' END)
  );
  SELECT bool_and(value->>'status'='pass') INTO ok FROM jsonb_each(gates);
  UPDATE sw_runtime.checkpoint_manifest SET validation_state=CASE WHEN ok THEN 'validated' ELSE 'failed' END
    WHERE checkpoint_id=p_checkpoint_id;
  RETURN jsonb_build_object('checkpoint_id',p_checkpoint_id,'valid',ok,'gates',gates);
END
$bp39$;

DROP FUNCTION sw_runtime.finish_event_claim_recovery();

CREATE FUNCTION sw_runtime.finish_event_claim_recovery(p_checkpoint_id uuid) RETURNS boolean
LANGUAGE plpgsql AS $bp37$
DECLARE
  state_row sw_runtime.state%ROWTYPE;
  manifest_row sw_runtime.checkpoint_manifest%ROWTYPE;
  validation jsonb;
BEGIN
  SELECT * INTO state_row FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR state_row.state<>4 OR state_row.player_present THEN
    RAISE EXCEPTION 'runtime is not in frozen recovery state';
  END IF;
  SELECT * INTO manifest_row FROM sw_runtime.checkpoint_manifest
    WHERE checkpoint_id=p_checkpoint_id;
  IF NOT FOUND OR manifest_row.temporal_configuration_id IS NULL THEN
    RAISE EXCEPTION 'recovery requires a checkpoint pinned to an active temporal configuration';
  END IF;
  IF state_row.world_tick<>manifest_row.world_tick THEN
    RAISE EXCEPTION 'recovery checkpoint world tick does not match current runtime';
  END IF;
  validation:=sw_runtime.validate_checkpoint_manifest(p_checkpoint_id);
  IF validation->'gates'->'temporal_configuration'->>'status'<>'pass' THEN
    RAISE EXCEPTION 'recovery checkpoint temporal configuration does not match the active configuration';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_runtime.event_work WHERE status IN ('claimed','quarantined')) THEN
    RAISE EXCEPTION 'unresolved or quarantined event claims block recovery completion';
  END IF;
  PERFORM set_config('sw_runtime.recovery_authorized','on',true);
  UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1;
  PERFORM set_config('sw_runtime.recovery_authorized','off',true);
  RETURN true;
END
$bp37$;
REVOKE ALL ON FUNCTION sw_runtime.finish_event_claim_recovery(uuid) FROM PUBLIC;

REVOKE ALL ON sw_runtime.temporal_configuration,
  sw_runtime.active_temporal_configuration,
  sw_runtime.temporal_configuration_activation FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_runtime.register_temporal_configuration(text,integer,jsonb,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.activate_temporal_configuration(text,integer,bigint,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.get_active_temporal_configuration() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.reject_temporal_configuration_mutation() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.guard_active_temporal_configuration() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.register_temporal_configuration(text,integer,jsonb,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_runtime.activate_temporal_configuration(text,integer,bigint,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_runtime.get_active_temporal_configuration() TO sw_game_command,sw_game_readonly;

INSERT INTO sw_ops.schema_migration(version,migration_name)
VALUES (57,'bp37_temporal_configuration_persistence')
ON CONFLICT (version) DO NOTHING;

COMMIT;
