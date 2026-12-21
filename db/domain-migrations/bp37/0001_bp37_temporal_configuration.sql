-- BP37 owner-owned temporal configuration registry and authority-gated activation.
BEGIN;

RESET ROLE;
SET ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('TEMPORAL_CONFIGURATION_ACTIVATED',
        'A versioned temporal configuration was activated at the committed world tick')
ON CONFLICT (event_code) DO NOTHING;
GRANT USAGE ON SCHEMA sw_core TO sw_runtime_owner;
GRANT SELECT ON sw_core.event_type TO sw_runtime_owner;
GRANT INSERT,REFERENCES ON sw_core.simulation_event TO sw_runtime_owner;
GRANT SELECT(event_id) ON sw_core.simulation_event TO sw_runtime_owner;
DO $grant_sequence$
DECLARE seq_name text;
BEGIN
  seq_name:=pg_get_serial_sequence('sw_core.simulation_event','event_id');
  IF seq_name IS NULL THEN RAISE EXCEPTION 'simulation event identity sequence is missing'; END IF;
  EXECUTE format('GRANT USAGE,SELECT ON SEQUENCE %s TO sw_runtime_owner',seq_name);
END
$grant_sequence$;
RESET ROLE;
SET ROLE sw_runtime_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_game_command,sw_game_readonly;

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

CREATE TRIGGER temporal_configuration_no_truncate
BEFORE TRUNCATE ON sw_runtime.temporal_configuration
FOR EACH STATEMENT EXECUTE FUNCTION sw_runtime.reject_temporal_configuration_mutation();

CREATE TRIGGER temporal_configuration_activation_no_truncate
BEFORE TRUNCATE ON sw_runtime.temporal_configuration_activation
FOR EACH STATEMENT EXECUTE FUNCTION sw_runtime.reject_temporal_configuration_mutation();

CREATE TRIGGER active_temporal_configuration_no_truncate
BEFORE TRUNCATE ON sw_runtime.active_temporal_configuration
FOR EACH STATEMENT EXECUTE FUNCTION sw_runtime.reject_temporal_configuration_mutation();

CREATE FUNCTION sw_runtime.guard_active_temporal_configuration()
RETURNS trigger LANGUAGE plpgsql AS $bp37$
BEGIN
  IF current_setting('sw_runtime.temporal_configuration_authorized',true) IS DISTINCT FROM 'on'
     OR current_user IS DISTINCT FROM pg_get_userbyid((
       SELECT p.proowner FROM pg_catalog.pg_proc p
       WHERE p.oid='sw_runtime.activate_temporal_configuration(text,integer,bigint,text,text,text)'::regprocedure
     )) THEN
    RAISE EXCEPTION 'active temporal configuration requires controlled activation';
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
  state_row sw_runtime.state%ROWTYPE;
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
  SELECT * INTO STRICT state_row FROM sw_runtime.state WHERE singleton=1;
  IF NOT sw_governance.decision_authorises(
       p_approval_ref,p_actor_ref,'register_temporal_configuration',
       'temporal_configuration',p_configuration_id||':'||p_configuration_version::text,
       state_row.world_tick
     ) THEN
    RAISE EXCEPTION 'temporal configuration registration requires an approved BP30 decision';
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
  IF NOT FOUND OR state_row.state<>2 OR NOT state_row.player_present OR state_row.bootstrap_open THEN
    RAISE EXCEPTION 'temporal configuration activation requires running player-present runtime';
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
        p_expected_world_tick,p_actor_ref,p_approval_ref) THEN
      RAISE EXCEPTION 'activation idempotency key conflicts with prior activation';
    END IF;
    RETURN prior.activation_event_id;
  END IF;
  IF p_expected_world_tick IS NULL OR p_expected_world_tick<>state_row.world_tick THEN
    RAISE EXCEPTION 'temporal configuration activation tick is stale';
  END IF;
  IF NOT sw_governance.decision_authorises(
       p_approval_ref,p_actor_ref,'activate_temporal_configuration',
       'temporal_configuration',p_configuration_id||':'||p_configuration_version::text,
       state_row.world_tick
     ) THEN
    RAISE EXCEPTION 'temporal configuration activation requires an approved BP30 decision';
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

CREATE OR REPLACE FUNCTION sw_runtime.get_active_temporal_configuration()
RETURNS TABLE(
  configuration_id text,
  configuration_version integer,
  payload jsonb,
  content_sha256 text,
  activated_tick bigint,
  activation_event_id bigint,
  canonical_payload text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime
AS $bp37$
  SELECT a.configuration_id,a.configuration_version,c.payload,c.content_sha256,
         a.activated_tick,a.activation_event_id,c.canonical_payload
  FROM sw_runtime.active_temporal_configuration a
  JOIN sw_runtime.temporal_configuration c USING(configuration_id,configuration_version)
  WHERE a.singleton=1
    AND c.content_sha256=encode(public.digest(convert_to(c.canonical_payload,'UTF8'),'sha256'),'hex')
$bp37$;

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

COMMIT;
