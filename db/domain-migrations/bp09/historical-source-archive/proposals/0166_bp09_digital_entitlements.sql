-- BP09 digital licences, subscriptions and service entitlements.
-- Proposal only: not applied to Neon and not acceptance-tested.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('DIGITAL_ENTITLEMENT_CHANGED','Controlled police digital entitlement change recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.digital_resource_catalog (
 digital_resource_id text PRIMARY KEY,
 resource_code text NOT NULL UNIQUE,
 resource_name text NOT NULL,
 resource_kind text NOT NULL CHECK(resource_kind IN
  ('software_license','subscription','data_service','communication_channel',
   'managed_account','security_token','support_contract','other')),
 provider_ref text NOT NULL,
 entitlement_unit text NOT NULL CHECK(entitlement_unit IN
  ('seat','device','account','channel','organisation','service')),
 capacity integer NOT NULL CHECK(capacity>0),
 restricted_use boolean NOT NULL DEFAULT false,
 sensitivity_class text NOT NULL,
 renewal_policy text NOT NULL CHECK(renewal_policy IN
  ('none','manual','automatic_authorised','contractual')),
 source_ref text NOT NULL UNIQUE,
 active boolean NOT NULL DEFAULT true
);

CREATE TABLE sw_police.digital_entitlement (
 entitlement_id text PRIMARY KEY,
 digital_resource_id text NOT NULL REFERENCES sw_police.digital_resource_catalog(digital_resource_id),
 entitlement_ref text NOT NULL UNIQUE,
 subject_kind text NOT NULL CHECK(subject_kind IN ('officer','unit','device','facility','service')),
 subject_ref text NOT NULL,
 scope_ref text NOT NULL,
 entitlement_state text NOT NULL CHECK(entitlement_state IN
  ('active','suspended','expired','revoked')),
 granted_tick bigint NOT NULL CHECK(granted_tick>=0),
 valid_from_tick bigint NOT NULL CHECK(valid_from_tick>=0),
 valid_until_tick bigint,
 revoked_tick bigint,
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK(valid_until_tick IS NULL OR valid_until_tick>valid_from_tick),
 CHECK(revoked_tick IS NULL OR revoked_tick>=granted_tick),
 CHECK((entitlement_state='revoked' AND revoked_tick IS NOT NULL)
    OR entitlement_state<>'revoked')
);
CREATE INDEX digital_entitlement_subject_idx
 ON sw_police.digital_entitlement(subject_kind,subject_ref,entitlement_state);
CREATE INDEX digital_entitlement_resource_idx
 ON sw_police.digital_entitlement(digital_resource_id,entitlement_state,valid_until_tick);

CREATE TABLE sw_police.digital_entitlement_event (
 entitlement_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 entitlement_id text NOT NULL REFERENCES sw_police.digital_entitlement(entitlement_id),
 event_kind text NOT NULL CHECK(event_kind IN ('granted','suspended','reinstated','revoked')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE FUNCTION sw_police.reject_digital_entitlement_history()
RETURNS trigger LANGUAGE plpgsql AS $digital$
BEGIN
 RAISE EXCEPTION 'digital entitlement event history is append-only';
END
$digital$;
CREATE TRIGGER digital_entitlement_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.digital_entitlement_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_digital_entitlement_history();

CREATE FUNCTION sw_police.guard_digital_entitlement_update()
RETURNS trigger LANGUAGE plpgsql AS $digital$
BEGIN
 IF OLD.entitlement_id<>NEW.entitlement_id
 OR OLD.digital_resource_id<>NEW.digital_resource_id
 OR OLD.entitlement_ref<>NEW.entitlement_ref
 OR OLD.subject_kind<>NEW.subject_kind OR OLD.subject_ref<>NEW.subject_ref
 OR OLD.scope_ref<>NEW.scope_ref OR OLD.granted_tick<>NEW.granted_tick
 OR OLD.valid_from_tick<>NEW.valid_from_tick
 OR OLD.valid_until_tick IS DISTINCT FROM NEW.valid_until_tick
 OR OLD.actor_ref<>NEW.actor_ref OR OLD.decision_id<>NEW.decision_id
 OR OLD.source_ref<>NEW.source_ref OR OLD.source_event_id<>NEW.source_event_id THEN
  RAISE EXCEPTION 'digital entitlement grant facts are immutable';
 END IF;
 IF NOT ((OLD.entitlement_state='active' AND NEW.entitlement_state IN ('suspended','revoked','expired'))
      OR (OLD.entitlement_state='suspended' AND NEW.entitlement_state IN ('active','revoked','expired'))) THEN
  RAISE EXCEPTION 'invalid digital entitlement state transition';
 END IF;
 RETURN NEW;
END
$digital$;
CREATE TRIGGER digital_entitlement_update_guard
BEFORE UPDATE OR DELETE ON sw_police.digital_entitlement
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_digital_entitlement_update();

CREATE FUNCTION sw_police.change_digital_entitlement(
 p_entitlement_id text,p_digital_resource_id text,p_entitlement_ref text,
 p_subject_kind text,p_subject_ref text,p_scope_ref text,p_action text,
 p_valid_from_tick bigint,p_valid_until_tick bigint,p_actor_ref text,
 p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $digital_change$
DECLARE
 v_tick bigint; v_catalog sw_police.digital_resource_catalog%ROWTYPE;
 v_ent sw_police.digital_entitlement%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb; v_authority text; v_event_kind text;
BEGIN
 IF length(btrim(coalesce(p_entitlement_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_digital_resource_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_entitlement_ref,''))) NOT BETWEEN 1 AND 200
 OR p_subject_kind NOT IN ('officer','unit','device','facility','service')
 OR length(btrim(coalesce(p_subject_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_scope_ref,''))) NOT BETWEEN 1 AND 200
 OR p_action NOT IN ('grant','suspend','reinstate','revoke')
 OR p_valid_from_tick IS NULL OR p_valid_from_tick<0
 OR (p_valid_until_tick IS NOT NULL AND p_valid_until_tick<=p_valid_from_tick)
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'digital entitlement change requires valid target, period, action, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:DIGITAL:'||p_idempotency_key,9012));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 IF p_valid_from_tick<v_tick THEN
  RAISE EXCEPTION 'new entitlement cannot begin in the past';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_digital_entitlement',
  'entitlement_id',p_entitlement_id,'digital_resource_id',p_digital_resource_id,
  'entitlement_ref',p_entitlement_ref,'subject_kind',p_subject_kind,
  'subject_ref',p_subject_ref,'scope_ref',p_scope_ref,'action',p_action,
  'valid_from_tick',p_valid_from_tick,'valid_until_tick',p_valid_until_tick,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:DIGITAL:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'digital entitlement idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 v_authority:=CASE p_action WHEN 'grant' THEN 'resource.digital.grant'
  WHEN 'suspend' THEN 'resource.digital.suspend'
  WHEN 'reinstate' THEN 'resource.digital.reinstate'
  ELSE 'resource.digital.revoke' END;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  v_authority,'digital_entitlement',p_entitlement_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit digital entitlement change';
 END IF;
 SELECT * INTO STRICT v_catalog FROM sw_police.digital_resource_catalog
 WHERE digital_resource_id=p_digital_resource_id AND active=true FOR UPDATE;
 IF p_action='grant' THEN
  IF EXISTS(SELECT 1 FROM sw_police.digital_entitlement
   WHERE entitlement_id=p_entitlement_id OR entitlement_ref=p_entitlement_ref) THEN
   RAISE EXCEPTION 'digital entitlement identity already exists';
  END IF;
  IF (SELECT count(*) FROM sw_police.digital_entitlement
   WHERE digital_resource_id=p_digital_resource_id
    AND entitlement_state IN ('active','suspended')
    AND (valid_until_tick IS NULL OR valid_until_tick>v_tick))>=v_catalog.capacity THEN
   RAISE EXCEPTION 'digital resource capacity exhausted';
  END IF;
  v_event_kind:='granted';
 ELSE
  SELECT * INTO STRICT v_ent FROM sw_police.digital_entitlement
   WHERE entitlement_id=p_entitlement_id AND digital_resource_id=p_digital_resource_id FOR UPDATE;
  IF (p_action='suspend' AND v_ent.entitlement_state<>'active')
   OR (p_action='reinstate' AND v_ent.entitlement_state<>'suspended')
   OR (p_action='revoke' AND v_ent.entitlement_state NOT IN ('active','suspended')) THEN
   RAISE EXCEPTION 'invalid entitlement transition for current state';
  END IF;
  IF p_action='suspend' THEN v_event_kind:='suspended';
  ELSIF p_action='reinstate' THEN v_event_kind:='reinstated';
  ELSE v_event_kind:='revoked'; END IF;
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='DIGITAL_ENTITLEMENT_CHANGED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'digital_entitlement',
  NULL,p_entitlement_id,p_source_ref,v_attrs,'BP09:DIGITAL:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 IF p_action='grant' THEN
  INSERT INTO sw_police.digital_entitlement(
   entitlement_id,digital_resource_id,entitlement_ref,subject_kind,subject_ref,
   scope_ref,entitlement_state,granted_tick,valid_from_tick,valid_until_tick,
   actor_ref,decision_id,source_ref,source_event_id
  ) VALUES(p_entitlement_id,p_digital_resource_id,p_entitlement_ref,p_subject_kind,
   p_subject_ref,p_scope_ref,'active',v_tick,p_valid_from_tick,p_valid_until_tick,
   p_actor_ref,p_decision_id,p_source_ref,v_event_id);
 ELSE
  UPDATE sw_police.digital_entitlement SET
   entitlement_state=CASE p_action WHEN 'suspend' THEN 'suspended'
    WHEN 'reinstate' THEN 'active' ELSE 'revoked' END,
   revoked_tick=CASE WHEN p_action='revoke' THEN v_tick ELSE revoked_tick END
  WHERE entitlement_id=p_entitlement_id;
 END IF;
 INSERT INTO sw_police.digital_entitlement_event(
  entitlement_id,event_kind,effective_tick,actor_ref,decision_id,reason,
  source_ref,source_event_id
 ) VALUES(p_entitlement_id,v_event_kind,v_tick,p_actor_ref,p_decision_id,
  p_reason,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$digital_change$;

CREATE VIEW sw_police.digital_entitlement_status AS
SELECT e.entitlement_id,e.digital_resource_id,e.subject_kind,e.subject_ref,
 e.scope_ref,e.entitlement_state,e.valid_from_tick,e.valid_until_tick,
 CASE WHEN e.entitlement_state='revoked' THEN 'revoked'
  WHEN e.entitlement_state='suspended' THEN 'suspended'
  WHEN e.valid_until_tick IS NOT NULL AND e.valid_until_tick<=s.world_tick THEN 'expired'
  WHEN e.valid_from_tick>s.world_tick THEN 'scheduled'
  ELSE 'active' END AS effective_status,
 c.restricted_use,c.sensitivity_class
FROM sw_police.digital_entitlement e
JOIN sw_police.digital_resource_catalog c USING(digital_resource_id)
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1;

REVOKE ALL ON sw_police.digital_resource_catalog,sw_police.digital_entitlement,
 sw_police.digital_entitlement_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.digital_resource_catalog,sw_police.digital_entitlement,
 sw_police.digital_entitlement_event,sw_police.digital_entitlement_status
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.change_digital_entitlement(
 text,text,text,text,text,text,text,bigint,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.change_digital_entitlement(
 text,text,text,text,text,text,text,bigint,bigint,text,text,text,text,text
) TO sw_game_command;
COMMENT ON FUNCTION sw_police.change_digital_entitlement(
 text,text,text,text,text,text,text,bigint,bigint,text,text,text,text,text
) IS 'BP30-authorised, BP37-timed grant/suspend/reinstate/revoke of digital police entitlements. Credentials and secrets are never stored; capacity is enforced and all changes are evented.';
COMMIT;
