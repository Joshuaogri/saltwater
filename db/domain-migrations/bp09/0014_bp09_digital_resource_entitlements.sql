-- BP09 digital resource entitlements with finite-use, expiry and revocation controls.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 digital entitlements require the authorized resource writer foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_digital_entitlement (
  entitlement_id text PRIMARY KEY,
  entitlement_kind text NOT NULL,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id) ON DELETE RESTRICT,
  granted_tick bigint NOT NULL CHECK(granted_tick>=0),
  expires_tick bigint NOT NULL CHECK(expires_tick>granted_tick),
  uses_limit integer NOT NULL CHECK(uses_limit>0),
  uses_remaining integer NOT NULL CHECK(uses_remaining BETWEEN 0 AND uses_limit),
  entitlement_state text NOT NULL CHECK(entitlement_state IN ('active','exhausted','revoked')),
  granted_by_ref text NOT NULL,
  grant_decision_id text NOT NULL,
  grant_reason text NOT NULL,
  grant_source_ref text NOT NULL UNIQUE,
  grant_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  revoked_tick bigint,
  revoked_by_ref text,
  revoke_decision_id text,
  revoke_reason text,
  revoke_source_ref text,
  revoke_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  CHECK(
    (entitlement_state IN ('active','exhausted') AND revoked_tick IS NULL
      AND revoked_by_ref IS NULL AND revoke_decision_id IS NULL
      AND revoke_reason IS NULL AND revoke_source_ref IS NULL AND revoke_event_id IS NULL)
    OR
    (entitlement_state='revoked' AND revoked_tick IS NOT NULL
      AND revoked_by_ref IS NOT NULL AND revoke_decision_id IS NOT NULL
      AND revoke_reason IS NOT NULL AND revoke_source_ref IS NOT NULL
      AND revoke_event_id IS NOT NULL AND revoked_tick>=granted_tick)
  ),
  CHECK((entitlement_state='exhausted' AND uses_remaining=0)
     OR (entitlement_state<>'exhausted'))
);
CREATE INDEX resource_digital_entitlement_person_idx
  ON sw_police.resource_digital_entitlement(personnel_id,entitlement_state,expires_tick);

CREATE TABLE sw_police.resource_digital_entitlement_event (
  entitlement_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entitlement_id text NOT NULL REFERENCES sw_police.resource_digital_entitlement(entitlement_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('granted','consumed','revoked')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  uses_remaining_after integer NOT NULL CHECK(uses_remaining_after>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_digital_entitlement_event_history_idx
  ON sw_police.resource_digital_entitlement_event(entitlement_id,entitlement_event_id);

CREATE FUNCTION sw_police.guard_resource_digital_entitlement_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 entitlement changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 entitlements cannot be deleted'; END IF;
  IF (OLD.entitlement_id,OLD.entitlement_kind,OLD.personnel_id,OLD.granted_tick,
      OLD.expires_tick,OLD.uses_limit,OLD.granted_by_ref,OLD.grant_decision_id,
      OLD.grant_reason,OLD.grant_source_ref,OLD.grant_event_id)
     IS DISTINCT FROM
     (NEW.entitlement_id,NEW.entitlement_kind,NEW.personnel_id,NEW.granted_tick,
      NEW.expires_tick,NEW.uses_limit,NEW.granted_by_ref,NEW.grant_decision_id,
      NEW.grant_reason,NEW.grant_source_ref,NEW.grant_event_id) THEN
    RAISE EXCEPTION 'BP09 entitlement grant facts are immutable';
  END IF;
  IF OLD.entitlement_state='active' AND NEW.entitlement_state='active'
     AND NEW.uses_remaining=OLD.uses_remaining-1 THEN
    RETURN NEW;
  END IF;
  IF OLD.entitlement_state='active' AND NEW.entitlement_state='exhausted'
     AND OLD.uses_remaining=1 AND NEW.uses_remaining=0 THEN
    RETURN NEW;
  END IF;
  IF OLD.entitlement_state='active' AND NEW.entitlement_state='revoked'
     AND NEW.uses_remaining=OLD.uses_remaining THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'invalid BP09 entitlement state or use-count transition';
END
$guard$;
CREATE TRIGGER resource_digital_entitlement_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_digital_entitlement
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_digital_entitlement_change();
CREATE TRIGGER resource_digital_entitlement_no_truncate
BEFORE TRUNCATE ON sw_police.resource_digital_entitlement
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_digital_entitlement_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_digital_entitlement_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_digital_entitlement_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_digital_entitlement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_DIGITAL_ENTITLEMENT_GRANTED','Digital police resource entitlement granted'),
 ('RESOURCE_DIGITAL_ENTITLEMENT_CONSUMED','Digital police resource entitlement use consumed'),
 ('RESOURCE_DIGITAL_ENTITLEMENT_REVOKED','Digital police resource entitlement revoked')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_grant_digital_entitlement(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_entitlement_id text,p_entitlement_kind text,p_personnel_id uuid,
  p_expires_tick bigint,p_uses_limit integer,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_entitlement_grant$
DECLARE actor text; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_digital_entitlement',p_entitlement_id,p_expected_tick);
  IF p_entitlement_id IS NULL OR length(btrim(p_entitlement_id)) NOT BETWEEN 1 AND 160
     OR p_entitlement_kind IS NULL OR length(btrim(p_entitlement_kind)) NOT BETWEEN 1 AND 120
     OR p_personnel_id IS NULL OR p_expires_tick IS NULL OR p_expires_tick<=p_expected_tick
     OR p_uses_limit IS NULL OR p_uses_limit<=0
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 digital entitlement requires personnel, expiry, finite use limit and reason';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=p_personnel_id AND service_state IN ('active','probationary')) THEN
    RAISE EXCEPTION 'digital entitlement can only be granted to currently serving personnel';
  END IF;
  attrs:=jsonb_build_object('operation','digital_entitlement_grant','entitlement_id',p_entitlement_id,
    'entitlement_kind',p_entitlement_kind,'personnel_id',p_personnel_id,
    'expires_tick',p_expires_tick,'uses_limit',p_uses_limit,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'entitlement_id'=p_entitlement_id
        AND e.attributes->>'personnel_id'=p_personnel_id::text
        AND e.attributes->>'entitlement_kind'=p_entitlement_kind
        AND e.attributes->>'uses_limit'=p_uses_limit::text
        AND e.attributes->>'expires_tick'=p_expires_tick::text
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 entitlement grant idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_DIGITAL_ENTITLEMENT_GRANTED',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_digital_entitlement(
    entitlement_id,entitlement_kind,personnel_id,granted_tick,expires_tick,uses_limit,
    uses_remaining,entitlement_state,granted_by_ref,grant_decision_id,grant_reason,
    grant_source_ref,grant_event_id
  ) VALUES(p_entitlement_id,p_entitlement_kind,p_personnel_id,p_expected_tick,p_expires_tick,
    p_uses_limit,p_uses_limit,'active',actor,p_decision_id,p_reason,p_source_ref,event_id);
  INSERT INTO sw_police.resource_digital_entitlement_event(
    entitlement_id,event_kind,effective_tick,uses_remaining_after,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_entitlement_id,'granted',p_expected_tick,p_uses_limit,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_entitlement_grant$;

CREATE FUNCTION sw_police.bp09_consume_digital_entitlement(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_entitlement_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_entitlement_consume$
DECLARE actor text; entitlement sw_police.resource_digital_entitlement%ROWTYPE;
  event_id bigint; next_remaining integer; next_state text; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_digital_entitlement',p_entitlement_id,p_expected_tick);
  SELECT * INTO STRICT entitlement FROM sw_police.resource_digital_entitlement
    WHERE entitlement_id=p_entitlement_id FOR UPDATE;
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current p
    WHERE p.personnel_id=entitlement.personnel_id
      AND p.service_state='active'
      AND p.service_number IS NOT NULL
      AND actor='officer:'||p.person_id::text
  ) THEN
    RAISE EXCEPTION 'digital entitlement may only be consumed by its assigned active officer';
  END IF;
  IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 entitlement consumption requires a reason';
  END IF;
  attrs:=jsonb_build_object('operation','digital_entitlement_consume','entitlement_id',p_entitlement_id,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'entitlement_id'=p_entitlement_id
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 entitlement consumption idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF entitlement.entitlement_state<>'active' OR entitlement.expires_tick<=p_expected_tick
     OR entitlement.uses_remaining<=0 THEN
    RAISE EXCEPTION 'digital entitlement is expired, revoked or exhausted';
  END IF;
  next_remaining:=entitlement.uses_remaining-1;
  next_state:=CASE WHEN next_remaining=0 THEN 'exhausted' ELSE 'active' END;
  event_id:=sw_police.bp09_emit_event('RESOURCE_DIGITAL_ENTITLEMENT_CONSUMED',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs||jsonb_build_object('uses_remaining_after',next_remaining));
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_digital_entitlement SET uses_remaining=next_remaining,
    entitlement_state=next_state WHERE entitlement_id=p_entitlement_id;
  INSERT INTO sw_police.resource_digital_entitlement_event(
    entitlement_id,event_kind,effective_tick,uses_remaining_after,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_entitlement_id,'consumed',p_expected_tick,next_remaining,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_entitlement_consume$;

CREATE FUNCTION sw_police.bp09_revoke_digital_entitlement(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_entitlement_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_entitlement_revoke$
DECLARE actor text; entitlement sw_police.resource_digital_entitlement%ROWTYPE;
  event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_digital_entitlement',p_entitlement_id,p_expected_tick);
  SELECT * INTO STRICT entitlement FROM sw_police.resource_digital_entitlement
    WHERE entitlement_id=p_entitlement_id FOR UPDATE;
  IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 entitlement revocation requires a reason';
  END IF;
  attrs:=jsonb_build_object('operation','digital_entitlement_revoke','entitlement_id',p_entitlement_id,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'entitlement_id'=p_entitlement_id
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 entitlement revocation idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF entitlement.entitlement_state<>'active' THEN RAISE EXCEPTION 'only active digital entitlements can be revoked'; END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_DIGITAL_ENTITLEMENT_REVOKED',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_digital_entitlement SET entitlement_state='revoked',
    revoked_tick=p_expected_tick,revoked_by_ref=actor,revoke_decision_id=p_decision_id,
    revoke_reason=p_reason,revoke_source_ref=p_source_ref,revoke_event_id=event_id
    WHERE entitlement_id=p_entitlement_id;
  INSERT INTO sw_police.resource_digital_entitlement_event(
    entitlement_id,event_kind,effective_tick,uses_remaining_after,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_entitlement_id,'revoked',p_expected_tick,entitlement.uses_remaining,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_entitlement_revoke$;

CREATE VIEW sw_police.resource_digital_entitlement_status AS
SELECT e.entitlement_id,e.entitlement_kind,e.personnel_id,e.granted_tick,e.expires_tick,
  e.uses_limit,e.uses_remaining,e.entitlement_state,
  (e.entitlement_state='active' AND e.expires_tick>s.world_tick AND e.uses_remaining>0) AS entitlement_usable
FROM sw_police.resource_digital_entitlement e
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1;

REVOKE ALL ON sw_police.resource_digital_entitlement,sw_police.resource_digital_entitlement_event,
  sw_police.resource_digital_entitlement_status FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_digital_entitlement,sw_police.resource_digital_entitlement_event,
  sw_police.resource_digital_entitlement_status TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_digital_entitlement_change() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_grant_digital_entitlement(uuid,uuid,text,bigint,text,text,uuid,bigint,integer,text,text,text),
  sw_police.bp09_consume_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_revoke_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_grant_digital_entitlement(uuid,uuid,text,bigint,text,text,uuid,bigint,integer,text,text,text),
  sw_police.bp09_consume_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_revoke_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text)
  TO sw_game_command;
