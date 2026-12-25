-- BP09 model data-bearing policy and verified sanitisation gate before disposal.
-- Models without an explicit data policy are not silently assumed to be data-bearing.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
     OR to_regclass('sw_police.resource_disposition') IS NULL THEN
    RAISE EXCEPTION 'BP09 data sanitisation requires the resource disposition foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_model_data_policy (
  resource_model_id text PRIMARY KEY REFERENCES sw_police.resource_model(resource_model_id) ON DELETE RESTRICT,
  data_bearing boolean NOT NULL,
  sanitization_required boolean NOT NULL,
  sanitization_standard_ref text,
  retention_ticks bigint NOT NULL DEFAULT 0 CHECK(retention_ticks>=0),
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(NOT sanitization_required OR (data_bearing AND sanitization_standard_ref IS NOT NULL)),
  CHECK(data_bearing OR (NOT sanitization_required AND sanitization_standard_ref IS NULL))
);
CREATE TABLE sw_police.resource_asset_data_sanitization (
  sanitization_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  sanitization_standard_ref text NOT NULL,
  method_ref text NOT NULL,
  outcome text NOT NULL CHECK(outcome IN ('passed','failed')),
  sanitized_tick bigint NOT NULL CHECK(sanitized_tick>=0),
  evidence_ref text NOT NULL,
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_sanitization_latest_idx
  ON sw_police.resource_asset_data_sanitization(asset_id,sanitized_tick DESC,sanitization_id);

CREATE TRIGGER resource_model_data_policy_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_model_data_policy
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_model_data_policy_no_truncate
BEFORE TRUNCATE ON sw_police.resource_model_data_policy
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_data_sanitization_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_data_sanitization
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_data_sanitization_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_data_sanitization
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_MODEL_DATA_POLICY_SET','Data-bearing and sanitisation policy registered for a resource model'),
 ('RESOURCE_ASSET_DATA_SANITISED','Asset data sanitisation result recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_set_model_data_policy(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_resource_model_id text,p_data_bearing boolean,p_sanitization_required boolean,
  p_sanitization_standard_ref text,p_retention_ticks bigint,
  p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_data_policy$
DECLARE actor text; event_id bigint; attrs jsonb; prior sw_police.resource_model_data_policy%ROWTYPE;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_model_data_policy',p_resource_model_id,p_expected_tick);
  IF p_data_bearing IS NULL OR p_sanitization_required IS NULL OR p_retention_ticks IS NULL
     OR p_retention_ticks<0
     OR (p_sanitization_required AND (NOT p_data_bearing OR p_sanitization_standard_ref IS NULL
       OR length(btrim(p_sanitization_standard_ref)) NOT BETWEEN 1 AND 200))
     OR (NOT p_data_bearing AND (p_sanitization_required OR p_sanitization_standard_ref IS NOT NULL)) THEN
    RAISE EXCEPTION 'BP09 model data policy has inconsistent data-bearing and sanitisation controls';
  END IF;
  attrs:=jsonb_build_object('operation','model_data_policy','resource_model_id',p_resource_model_id,
    'data_bearing',p_data_bearing,'sanitization_required',p_sanitization_required,
    'sanitization_standard_ref',p_sanitization_standard_ref,
    'retention_ticks',p_retention_ticks,'decision_id',p_decision_id);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'resource_model_id'=p_resource_model_id
        AND e.attributes->>'data_bearing'=p_data_bearing::text
        AND e.attributes->>'sanitization_required'=p_sanitization_required::text
        AND e.attributes->>'sanitization_standard_ref' IS NOT DISTINCT FROM p_sanitization_standard_ref
        AND e.attributes->>'retention_ticks'=p_retention_ticks::text
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 model data policy idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO prior FROM sw_police.resource_model_data_policy WHERE resource_model_id=p_resource_model_id;
  IF FOUND THEN
    IF (prior.data_bearing,prior.sanitization_required,prior.sanitization_standard_ref,prior.retention_ticks)
       IS DISTINCT FROM (p_data_bearing,p_sanitization_required,p_sanitization_standard_ref,p_retention_ticks) THEN
      RAISE EXCEPTION 'BP09 model data policy is immutable; a new model version requires a separate policy';
    END IF;
    RAISE EXCEPTION 'BP09 model data policy already exists; replay the original idempotency key';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_MODEL_DATA_POLICY_SET',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_model_data_policy(
    resource_model_id,data_bearing,sanitization_required,sanitization_standard_ref,retention_ticks,source_ref
  ) VALUES(p_resource_model_id,p_data_bearing,p_sanitization_required,
    p_sanitization_standard_ref,p_retention_ticks,p_source_ref);
  RETURN event_id;
END
$bp09_data_policy$;

CREATE FUNCTION sw_police.bp09_record_data_sanitization(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_sanitization_id text,p_asset_id text,p_standard_ref text,p_method_ref text,
  p_outcome text,p_evidence_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_sanitization$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE;
  policy sw_police.resource_model_data_policy%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  IF p_sanitization_id IS NULL OR length(btrim(p_sanitization_id)) NOT BETWEEN 1 AND 160
     OR p_standard_ref IS NULL OR p_method_ref IS NULL OR p_evidence_ref IS NULL
     OR p_outcome IS NULL OR p_outcome NOT IN ('passed','failed')
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 sanitisation requires standard, method, outcome, evidence and reason';
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id;
  SELECT * INTO STRICT policy FROM sw_police.resource_model_data_policy
    WHERE resource_model_id=asset.resource_model_id;
  IF NOT policy.data_bearing OR NOT policy.sanitization_required
     OR policy.sanitization_standard_ref<>p_standard_ref THEN
    RAISE EXCEPTION 'asset model does not require the supplied sanitisation standard';
  END IF;
  attrs:=jsonb_build_object('operation','asset_data_sanitization','sanitization_id',p_sanitization_id,
    'asset_id',p_asset_id,'standard_ref',p_standard_ref,'method_ref',p_method_ref,
    'outcome',p_outcome,'evidence_ref',p_evidence_ref,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'sanitization_id'=p_sanitization_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'standard_ref'=p_standard_ref
        AND e.attributes->>'method_ref'=p_method_ref AND e.attributes->>'outcome'=p_outcome
        AND e.attributes->>'evidence_ref'=p_evidence_ref
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 sanitisation idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_DATA_SANITISED',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_asset_data_sanitization(
    sanitization_id,asset_id,sanitization_standard_ref,method_ref,outcome,sanitized_tick,
    evidence_ref,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_sanitization_id,p_asset_id,p_standard_ref,p_method_ref,p_outcome,p_expected_tick,
    p_evidence_ref,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_sanitization$;

CREATE FUNCTION sw_police.enforce_data_sanitization_before_disposal()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
DECLARE model_id text; policy sw_police.resource_model_data_policy%ROWTYPE; writeoff_tick bigint;
BEGIN
  IF NEW.disposition_kind='disposal' THEN
    SELECT resource_model_id INTO STRICT model_id FROM sw_police.resource_asset WHERE asset_id=NEW.asset_id;
    SELECT * INTO policy FROM sw_police.resource_model_data_policy WHERE resource_model_id=model_id;
    IF FOUND AND policy.data_bearing AND policy.sanitization_required THEN
      SELECT max(disposition_tick) INTO writeoff_tick FROM sw_police.resource_disposition
        WHERE asset_id=NEW.asset_id AND disposition_kind='write_off';
      IF writeoff_tick IS NULL OR NOT EXISTS(
        SELECT 1 FROM sw_police.resource_asset_data_sanitization s
        WHERE s.asset_id=NEW.asset_id AND s.outcome='passed'
          AND s.sanitization_standard_ref=policy.sanitization_standard_ref
          AND s.sanitized_tick>=writeoff_tick
      ) THEN
        RAISE EXCEPTION 'BP09 disposal blocked: data-bearing asset requires passed sanitisation after write-off';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_disposition_data_sanitization_gate
BEFORE INSERT ON sw_police.resource_disposition
FOR EACH ROW EXECUTE FUNCTION sw_police.enforce_data_sanitization_before_disposal();

CREATE VIEW sw_police.resource_asset_data_sanitization_status AS
SELECT a.asset_id,a.resource_model_id,p.data_bearing,p.sanitization_required,
  p.sanitization_standard_ref,s.sanitization_id,s.outcome,s.sanitized_tick,
  COALESCE(s.outcome='passed' AND s.sanitization_standard_ref=p.sanitization_standard_ref,false) AS sanitization_passed
FROM sw_police.resource_asset a
LEFT JOIN sw_police.resource_model_data_policy p ON p.resource_model_id=a.resource_model_id
LEFT JOIN LATERAL (
  SELECT s0.* FROM sw_police.resource_asset_data_sanitization s0
  WHERE s0.asset_id=a.asset_id ORDER BY s0.sanitized_tick DESC,s0.sanitization_id DESC LIMIT 1
) s ON true;

REVOKE ALL ON sw_police.resource_model_data_policy,sw_police.resource_asset_data_sanitization,
  sw_police.resource_asset_data_sanitization_status FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_model_data_policy,sw_police.resource_asset_data_sanitization,
  sw_police.resource_asset_data_sanitization_status TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_set_model_data_policy(uuid,uuid,text,bigint,text,boolean,boolean,text,bigint,text,text),
  sw_police.bp09_record_data_sanitization(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text),
  sw_police.enforce_data_sanitization_before_disposal()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_set_model_data_policy(uuid,uuid,text,bigint,text,boolean,boolean,text,bigint,text,text),
  sw_police.bp09_record_data_sanitization(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text)
  TO sw_game_command;
