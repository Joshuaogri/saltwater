-- BP09 digital licences, subscriptions and time-bound service entitlements.
-- Secrets and credentials are never stored in this catalogue.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 digital entitlements require the authorized resource writer foundation';
  END IF;
END
$preflight$;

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
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_police.digital_entitlement (
  entitlement_id text PRIMARY KEY,
  digital_resource_id text NOT NULL REFERENCES sw_police.digital_resource_catalog(digital_resource_id) ON DELETE RESTRICT,
  entitlement_ref text NOT NULL UNIQUE,
  subject_kind text NOT NULL CHECK(subject_kind IN ('officer','unit','device','facility','service')),
  subject_ref text NOT NULL,
  scope_ref text NOT NULL,
  entitlement_state text NOT NULL CHECK(entitlement_state IN ('active','suspended','revoked')),
  granted_tick bigint NOT NULL CHECK(granted_tick>=0),
  valid_from_tick bigint NOT NULL CHECK(valid_from_tick>=0),
  valid_until_tick bigint,
  revoked_tick bigint,
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  CHECK(valid_until_tick IS NULL OR valid_until_tick>valid_from_tick),
  CHECK(revoked_tick IS NULL OR revoked_tick>=granted_tick),
  CHECK((entitlement_state='revoked' AND revoked_tick IS NOT NULL) OR entitlement_state<>'revoked')
);
CREATE INDEX digital_entitlement_subject_idx
 ON sw_police.digital_entitlement(subject_kind,subject_ref,entitlement_state);
CREATE INDEX digital_entitlement_resource_idx
 ON sw_police.digital_entitlement(digital_resource_id,entitlement_state,valid_until_tick);
CREATE TABLE sw_police.digital_entitlement_event (
  entitlement_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entitlement_id text NOT NULL REFERENCES sw_police.digital_entitlement(entitlement_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('granted','suspended','reinstated','revoked')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_police.guard_digital_resource_catalog()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 digital catalogue changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 digital resource catalogue records cannot be deleted'; END IF;
  IF (OLD.digital_resource_id,OLD.resource_code,OLD.resource_name,OLD.resource_kind,OLD.provider_ref,
      OLD.entitlement_unit,OLD.capacity,OLD.restricted_use,OLD.sensitivity_class,OLD.renewal_policy,OLD.source_ref)
     IS DISTINCT FROM
     (NEW.digital_resource_id,NEW.resource_code,NEW.resource_name,NEW.resource_kind,NEW.provider_ref,
      NEW.entitlement_unit,NEW.capacity,NEW.restricted_use,NEW.sensitivity_class,NEW.renewal_policy,NEW.source_ref) THEN
    RAISE EXCEPTION 'BP09 digital resource identity and policy facts are immutable';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE FUNCTION sw_police.guard_digital_entitlement_update()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 entitlement changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 digital entitlements cannot be deleted'; END IF;
  IF (OLD.entitlement_id,OLD.digital_resource_id,OLD.entitlement_ref,OLD.subject_kind,
      OLD.subject_ref,OLD.scope_ref,OLD.granted_tick,OLD.valid_from_tick,OLD.valid_until_tick,
      OLD.actor_ref,OLD.decision_id,OLD.source_ref,OLD.source_event_id)
     IS DISTINCT FROM
     (NEW.entitlement_id,NEW.digital_resource_id,NEW.entitlement_ref,NEW.subject_kind,
      NEW.subject_ref,NEW.scope_ref,NEW.granted_tick,NEW.valid_from_tick,NEW.valid_until_tick,
      NEW.actor_ref,NEW.decision_id,NEW.source_ref,NEW.source_event_id)
     OR NOT ((OLD.entitlement_state='active' AND NEW.entitlement_state IN ('suspended','revoked'))
       OR (OLD.entitlement_state='suspended' AND NEW.entitlement_state IN ('active','revoked'))) THEN
    RAISE EXCEPTION 'BP09 entitlement grant facts are immutable and state transition is invalid';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER digital_resource_catalog_guard BEFORE UPDATE OR DELETE ON sw_police.digital_resource_catalog
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_digital_resource_catalog();
CREATE TRIGGER digital_resource_catalog_no_truncate BEFORE TRUNCATE ON sw_police.digital_resource_catalog
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER digital_entitlement_guard BEFORE UPDATE OR DELETE ON sw_police.digital_entitlement
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_digital_entitlement_update();
CREATE TRIGGER digital_entitlement_no_truncate BEFORE TRUNCATE ON sw_police.digital_entitlement
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER digital_entitlement_event_immutable BEFORE UPDATE OR DELETE ON sw_police.digital_entitlement_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER digital_entitlement_event_no_truncate BEFORE TRUNCATE ON sw_police.digital_entitlement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('DIGITAL_RESOURCE_REGISTERED','Police digital resource or licence catalogue entry registered'),
 ('DIGITAL_ENTITLEMENT_CHANGED','Controlled police digital entitlement change recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_register_digital_resource(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_digital_resource_id text,p_resource_code text,p_resource_name text,p_resource_kind text,
 p_provider_ref text,p_entitlement_unit text,p_capacity integer,p_restricted_use boolean,
 p_sensitivity_class text,p_renewal_policy text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $register_digital_resource$
DECLARE actor text; event_id bigint; prior sw_police.digital_resource_catalog%ROWTYPE; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','digital_resource',p_digital_resource_id,p_expected_tick);
 IF p_digital_resource_id IS NULL OR length(btrim(p_digital_resource_id)) NOT BETWEEN 1 AND 160
  OR p_resource_code IS NULL OR length(btrim(p_resource_code)) NOT BETWEEN 1 AND 80
  OR p_resource_name IS NULL OR length(btrim(p_resource_name)) NOT BETWEEN 1 AND 160
  OR p_resource_kind NOT IN ('software_license','subscription','data_service','communication_channel',
    'managed_account','security_token','support_contract','other')
  OR p_provider_ref IS NULL OR length(btrim(p_provider_ref)) NOT BETWEEN 1 AND 200
  OR p_entitlement_unit NOT IN ('seat','device','account','channel','organisation','service')
  OR p_capacity IS NULL OR p_capacity<=0
  OR p_sensitivity_class IS NULL OR length(btrim(p_sensitivity_class)) NOT BETWEEN 1 AND 80
  OR p_renewal_policy NOT IN ('none','manual','automatic_authorised','contractual') THEN
  RAISE EXCEPTION 'BP09 digital resource requires valid catalogue, provider, capacity and renewal policy';
 END IF;
 attrs:=jsonb_build_object('operation','digital_resource_register','digital_resource_id',p_digital_resource_id,
  'resource_code',p_resource_code,'resource_name',p_resource_name,'resource_kind',p_resource_kind,
  'provider_ref',p_provider_ref,'entitlement_unit',p_entitlement_unit,'capacity',p_capacity,
  'restricted_use',p_restricted_use,'sensitivity_class',p_sensitivity_class,
  'renewal_policy',p_renewal_policy,'decision_id',p_decision_id);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
   WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
    AND e.world_tick=p_expected_tick AND e.attributes->>'digital_resource_id'=p_digital_resource_id
    AND e.attributes->>'resource_code'=p_resource_code AND e.attributes->>'resource_name'=p_resource_name
    AND e.attributes->>'resource_kind'=p_resource_kind AND e.attributes->>'provider_ref'=p_provider_ref
    AND e.attributes->>'entitlement_unit'=p_entitlement_unit AND e.attributes->>'capacity'=p_capacity::text
    AND e.attributes->>'restricted_use'=p_restricted_use::text
    AND e.attributes->>'sensitivity_class'=p_sensitivity_class AND e.attributes->>'renewal_policy'=p_renewal_policy
    AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 digital resource idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO prior FROM sw_police.digital_resource_catalog WHERE digital_resource_id=p_digital_resource_id;
 IF FOUND THEN RAISE EXCEPTION 'BP09 digital resource ID already exists; replay original idempotency key'; END IF;
 event_id:=sw_police.bp09_emit_event('DIGITAL_RESOURCE_REGISTERED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 PERFORM set_config('sw_police.bp09_writer','on',true);
 INSERT INTO sw_police.digital_resource_catalog(
  digital_resource_id,resource_code,resource_name,resource_kind,provider_ref,
  entitlement_unit,capacity,restricted_use,sensitivity_class,renewal_policy,source_ref
 ) VALUES(p_digital_resource_id,p_resource_code,p_resource_name,p_resource_kind,p_provider_ref,
  p_entitlement_unit,p_capacity,p_restricted_use,p_sensitivity_class,p_renewal_policy,p_source_ref);
 RETURN event_id;
END
$register_digital_resource$;

CREATE FUNCTION sw_police.bp09_change_digital_entitlement(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_entitlement_id text,p_digital_resource_id text,p_entitlement_ref text,
 p_subject_kind text,p_subject_ref text,p_scope_ref text,p_action text,
 p_valid_from_tick bigint,p_valid_until_tick bigint,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $change_digital_entitlement$
DECLARE actor text; catalog sw_police.digital_resource_catalog%ROWTYPE;
 ent sw_police.digital_entitlement%ROWTYPE; event_id bigint; attrs jsonb; event_kind text;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','digital_entitlement',p_entitlement_id,p_expected_tick);
 IF p_action IS NULL OR p_action NOT IN ('grant','suspend','reinstate','revoke')
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000
  OR p_source_ref IS NULL OR p_idempotency_key IS NULL THEN
  RAISE EXCEPTION 'BP09 digital entitlement change requires action, reason and provenance';
 END IF;
 SELECT * INTO STRICT catalog FROM sw_police.digital_resource_catalog
  WHERE digital_resource_id=p_digital_resource_id AND active=true FOR UPDATE;
 attrs:=jsonb_build_object('operation','digital_entitlement','entitlement_id',p_entitlement_id,
  'digital_resource_id',p_digital_resource_id,'entitlement_ref',p_entitlement_ref,
  'subject_kind',p_subject_kind,'subject_ref',p_subject_ref,'scope_ref',p_scope_ref,
  'action',p_action,'valid_from_tick',p_valid_from_tick,'valid_until_tick',p_valid_until_tick,
  'decision_id',p_decision_id,'reason',p_reason);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
   WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
    AND e.world_tick=p_expected_tick AND e.attributes->>'entitlement_id'=p_entitlement_id
    AND e.attributes->>'digital_resource_id'=p_digital_resource_id
    AND e.attributes->>'action'=p_action AND e.attributes->>'entitlement_ref' IS NOT DISTINCT FROM p_entitlement_ref
    AND e.attributes->>'subject_kind' IS NOT DISTINCT FROM p_subject_kind
    AND e.attributes->>'subject_ref' IS NOT DISTINCT FROM p_subject_ref
    AND e.attributes->>'scope_ref' IS NOT DISTINCT FROM p_scope_ref
    AND e.attributes->>'valid_from_tick' IS NOT DISTINCT FROM p_valid_from_tick::text
    AND e.attributes->>'valid_until_tick' IS NOT DISTINCT FROM p_valid_until_tick::text
    AND e.attributes->>'actor_ref'=actor
    AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 digital entitlement idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 IF p_action='grant' THEN
  IF p_entitlement_ref IS NULL OR p_subject_kind NOT IN ('officer','unit','device','facility','service')
   OR p_subject_ref IS NULL OR p_scope_ref IS NULL OR p_valid_from_tick IS NULL
   OR p_valid_from_tick<p_expected_tick OR (p_valid_until_tick IS NOT NULL AND p_valid_until_tick<=p_valid_from_tick) THEN
   RAISE EXCEPTION 'BP09 entitlement grant requires a future/current validity period and exact subject/scope';
  END IF;
  IF (p_subject_kind='officer' AND (
       p_subject_ref !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
  IF (SELECT count(*) FROM sw_police.digital_entitlement e
    WHERE e.digital_resource_id=p_digital_resource_id AND e.entitlement_state IN ('active','suspended')
      AND (e.valid_until_tick IS NULL OR e.valid_until_tick>p_expected_tick))>=catalog.capacity THEN
   RAISE EXCEPTION 'BP09 digital resource capacity exhausted';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.digital_entitlement WHERE entitlement_id=p_entitlement_id OR entitlement_ref=p_entitlement_ref) THEN
   RAISE EXCEPTION 'BP09 entitlement identity already exists';
  END IF;
  event_kind:='granted';
 ELSE
  SELECT * INTO STRICT ent FROM sw_police.digital_entitlement
   WHERE entitlement_id=p_entitlement_id AND digital_resource_id=p_digital_resource_id FOR UPDATE;
  IF (p_action='suspend' AND ent.entitlement_state<>'active')
   OR (p_action='reinstate' AND ent.entitlement_state<>'suspended')
   OR (p_action='revoke' AND ent.entitlement_state NOT IN ('active','suspended')) THEN
   RAISE EXCEPTION 'BP09 invalid digital entitlement state transition';
  END IF;
  event_kind:=CASE p_action WHEN 'suspend' THEN 'suspended' WHEN 'reinstate' THEN 'reinstated' ELSE 'revoked' END;
 END IF;
 event_id:=sw_police.bp09_emit_event('DIGITAL_ENTITLEMENT_CHANGED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 PERFORM set_config('sw_police.bp09_writer','on',true);
 IF p_action='grant' THEN
  INSERT INTO sw_police.digital_entitlement(
   entitlement_id,digital_resource_id,entitlement_ref,subject_kind,subject_ref,scope_ref,
   entitlement_state,granted_tick,valid_from_tick,valid_until_tick,actor_ref,decision_id,source_ref,source_event_id
  ) VALUES(p_entitlement_id,p_digital_resource_id,p_entitlement_ref,p_subject_kind,p_subject_ref,p_scope_ref,
   'active',p_expected_tick,p_valid_from_tick,p_valid_until_tick,actor,p_decision_id,p_source_ref,event_id);
 ELSE
  UPDATE sw_police.digital_entitlement SET
   entitlement_state=CASE p_action WHEN 'suspend' THEN 'suspended' WHEN 'reinstate' THEN 'active' ELSE 'revoked' END,
   revoked_tick=CASE WHEN p_action='revoke' THEN p_expected_tick ELSE revoked_tick END
   WHERE entitlement_id=p_entitlement_id;
 END IF;
 INSERT INTO sw_police.digital_entitlement_event(
  entitlement_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_entitlement_id,event_kind,p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$change_digital_entitlement$;

CREATE VIEW sw_police.digital_entitlement_status AS
SELECT e.entitlement_id,e.digital_resource_id,e.subject_kind,e.subject_ref,e.scope_ref,
 e.entitlement_state,e.valid_from_tick,e.valid_until_tick,
 CASE WHEN e.entitlement_state='revoked' THEN 'revoked'
  WHEN e.entitlement_state='suspended' THEN 'suspended'
  WHEN e.valid_until_tick IS NOT NULL AND e.valid_until_tick<=s.world_tick THEN 'expired'
  WHEN e.valid_from_tick>s.world_tick THEN 'scheduled' ELSE 'active' END AS effective_status,
 c.restricted_use,c.sensitivity_class
FROM sw_police.digital_entitlement e
JOIN sw_police.digital_resource_catalog c USING(digital_resource_id)
CROSS JOIN sw_runtime.state s WHERE s.singleton=1;

CREATE VIEW sw_police.digital_resource_capacity_status AS
SELECT c.digital_resource_id,c.resource_code,c.resource_name,c.capacity,c.active,s.world_tick,
 count(e.entitlement_id) FILTER(WHERE e.entitlement_state IN ('active','suspended')
   AND (e.valid_until_tick IS NULL OR e.valid_until_tick>s.world_tick))::integer AS committed_entitlements,
 greatest(c.capacity-count(e.entitlement_id) FILTER(WHERE e.entitlement_state IN ('active','suspended')
   AND (e.valid_until_tick IS NULL OR e.valid_until_tick>s.world_tick)),0)::integer AS remaining_capacity
FROM sw_police.digital_resource_catalog c CROSS JOIN sw_runtime.state s
LEFT JOIN sw_police.digital_entitlement e ON e.digital_resource_id=c.digital_resource_id
WHERE s.singleton=1 GROUP BY c.digital_resource_id,c.resource_code,c.resource_name,c.capacity,c.active,s.world_tick;

CREATE FUNCTION sw_police.digital_entitlement_allows(
 p_resource_code text,p_subject_kind text,p_subject_ref text,p_scope_ref text,p_at_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $digital_entitlement_allows$
 SELECT CASE WHEN p_resource_code IS NULL OR p_subject_kind IS NULL OR p_subject_ref IS NULL
  OR p_scope_ref IS NULL OR p_at_tick IS NULL OR p_at_tick<0 THEN false
 ELSE EXISTS(
  SELECT 1 FROM sw_police.digital_entitlement_status e
  JOIN sw_police.digital_resource_catalog c ON c.digital_resource_id=e.digital_resource_id
  WHERE c.resource_code=p_resource_code AND c.active=true
   AND e.subject_kind=p_subject_kind AND e.subject_ref=p_subject_ref AND e.scope_ref=p_scope_ref
   AND e.effective_status='active' AND e.valid_from_tick<=p_at_tick
   AND (e.valid_until_tick IS NULL OR e.valid_until_tick>p_at_tick)
   AND p_at_tick=(SELECT s.world_tick FROM sw_runtime.state s WHERE s.singleton=1 AND s.state=2 AND s.player_present)
 ) END
$digital_entitlement_allows$;

ALTER TABLE sw_police.digital_resource_catalog OWNER TO sw_police_owner;
ALTER TABLE sw_police.digital_entitlement OWNER TO sw_police_owner;
ALTER TABLE sw_police.digital_entitlement_event OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_digital_resource_catalog() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_digital_entitlement_update() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.digital_resource_catalog,sw_police.digital_entitlement,
 sw_police.digital_entitlement_event,sw_police.digital_entitlement_status,
 sw_police.digital_resource_capacity_status FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.digital_resource_catalog,sw_police.digital_entitlement,
 sw_police.digital_entitlement_event,sw_police.digital_entitlement_status,
 sw_police.digital_resource_capacity_status TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_digital_resource_catalog(),
 sw_police.guard_digital_entitlement_update(),
 sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text),
 sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text),
 sw_police.digital_entitlement_allows(text,text,text,text,bigint)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text),
 sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint)
 TO sw_game_command,sw_game_readonly;

       OR NOT EXISTS(SELECT 1 FROM sw_police.personnel_service_current
         WHERE personnel_id=p_subject_ref::uuid AND service_state IN ('active','probationary'))
     ))
     OR (p_subject_kind='unit' AND NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_subject_ref))
     OR (p_subject_kind='facility' AND NOT EXISTS(SELECT 1 FROM sw_police.resource_facility_profile WHERE facility_id=p_subject_ref))
     OR (p_subject_kind='device' AND NOT EXISTS(SELECT 1 FROM sw_police.resource_asset WHERE asset_id=p_subject_ref)) THEN
   RAISE EXCEPTION 'BP09 digital entitlement subject must resolve to a current officer, unit, device or facility';
  END IF;
  IF (SELECT count(*) FROM sw_police.digital_entitlement e
    WHERE e.digital_resource_id=p_digital_resource_id AND e.entitlement_state IN ('active','suspended')
      AND (e.valid_until_tick IS NULL OR e.valid_until_tick>p_expected_tick))>=catalog.capacity THEN
   RAISE EXCEPTION 'BP09 digital resource capacity exhausted';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.digital_entitlement WHERE entitlement_id=p_entitlement_id OR entitlement_ref=p_entitlement_ref) THEN
   RAISE EXCEPTION 'BP09 entitlement identity already exists';
  END IF;
  event_kind:='granted';
 ELSE
  SELECT * INTO STRICT ent FROM sw_police.digital_entitlement
   WHERE entitlement_id=p_entitlement_id AND digital_resource_id=p_digital_resource_id FOR UPDATE;
  IF (p_action='suspend' AND ent.entitlement_state<>'active')
   OR (p_action='reinstate' AND ent.entitlement_state<>'suspended')
   OR (p_action='revoke' AND ent.entitlement_state NOT IN ('active','suspended')) THEN
   RAISE EXCEPTION 'BP09 invalid digital entitlement state transition';
  END IF;
  event_kind:=CASE p_action WHEN 'suspend' THEN 'suspended' WHEN 'reinstate' THEN 'reinstated' ELSE 'revoked' END;
 END IF;
 event_id:=sw_police.bp09_emit_event('DIGITAL_ENTITLEMENT_CHANGED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 PERFORM set_config('sw_police.bp09_writer','on',true);
 IF p_action='grant' THEN
  INSERT INTO sw_police.digital_entitlement(
   entitlement_id,digital_resource_id,entitlement_ref,subject_kind,subject_ref,scope_ref,
   entitlement_state,granted_tick,valid_from_tick,valid_until_tick,actor_ref,decision_id,source_ref,source_event_id
  ) VALUES(p_entitlement_id,p_digital_resource_id,p_entitlement_ref,p_subject_kind,p_subject_ref,p_scope_ref,
   'active',p_expected_tick,p_valid_from_tick,p_valid_until_tick,actor,p_decision_id,p_source_ref,event_id);
 ELSE
  UPDATE sw_police.digital_entitlement SET
   entitlement_state=CASE p_action WHEN 'suspend' THEN 'suspended' WHEN 'reinstate' THEN 'active' ELSE 'revoked' END,
   revoked_tick=CASE WHEN p_action='revoke' THEN p_expected_tick ELSE revoked_tick END
   WHERE entitlement_id=p_entitlement_id;
 END IF;
 INSERT INTO sw_police.digital_entitlement_event(
  entitlement_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_entitlement_id,event_kind,p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 RETURN event_id;
END
$change_digital_entitlement$;

CREATE VIEW sw_police.digital_entitlement_status AS
SELECT e.entitlement_id,e.digital_resource_id,e.subject_kind,e.subject_ref,e.scope_ref,
 e.entitlement_state,e.valid_from_tick,e.valid_until_tick,
 CASE WHEN e.entitlement_state='revoked' THEN 'revoked'
  WHEN e.entitlement_state='suspended' THEN 'suspended'
  WHEN e.valid_until_tick IS NOT NULL AND e.valid_until_tick<=s.world_tick THEN 'expired'
  WHEN e.valid_from_tick>s.world_tick THEN 'scheduled' ELSE 'active' END AS effective_status,
 c.restricted_use,c.sensitivity_class
FROM sw_police.digital_entitlement e
JOIN sw_police.digital_resource_catalog c USING(digital_resource_id)
CROSS JOIN sw_runtime.state s WHERE s.singleton=1;

CREATE VIEW sw_police.digital_resource_capacity_status AS
SELECT c.digital_resource_id,c.resource_code,c.resource_name,c.capacity,c.active,s.world_tick,
 count(e.entitlement_id) FILTER(WHERE e.entitlement_state IN ('active','suspended')
   AND (e.valid_until_tick IS NULL OR e.valid_until_tick>s.world_tick))::integer AS committed_entitlements,
 greatest(c.capacity-count(e.entitlement_id) FILTER(WHERE e.entitlement_state IN ('active','suspended')
   AND (e.valid_until_tick IS NULL OR e.valid_until_tick>s.world_tick)),0)::integer AS remaining_capacity
FROM sw_police.digital_resource_catalog c CROSS JOIN sw_runtime.state s
LEFT JOIN sw_police.digital_entitlement e ON e.digital_resource_id=c.digital_resource_id
WHERE s.singleton=1 GROUP BY c.digital_resource_id,c.resource_code,c.resource_name,c.capacity,c.active,s.world_tick;

CREATE FUNCTION sw_police.digital_entitlement_allows(
 p_resource_code text,p_subject_kind text,p_subject_ref text,p_scope_ref text,p_at_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $digital_entitlement_allows$
 SELECT CASE WHEN p_resource_code IS NULL OR p_subject_kind IS NULL OR p_subject_ref IS NULL
  OR p_scope_ref IS NULL OR p_at_tick IS NULL OR p_at_tick<0 THEN false
 ELSE EXISTS(
  SELECT 1 FROM sw_police.digital_entitlement_status e
  JOIN sw_police.digital_resource_catalog c ON c.digital_resource_id=e.digital_resource_id
  WHERE c.resource_code=p_resource_code AND c.active=true
   AND e.subject_kind=p_subject_kind AND e.subject_ref=p_subject_ref AND e.scope_ref=p_scope_ref
   AND e.effective_status='active' AND e.valid_from_tick<=p_at_tick
   AND (e.valid_until_tick IS NULL OR e.valid_until_tick>p_at_tick)
   AND p_at_tick=(SELECT s.world_tick FROM sw_runtime.state s WHERE s.singleton=1 AND s.state=2 AND s.player_present)
 ) END
$digital_entitlement_allows$;

ALTER TABLE sw_police.digital_resource_catalog OWNER TO sw_police_owner;
ALTER TABLE sw_police.digital_entitlement OWNER TO sw_police_owner;
ALTER TABLE sw_police.digital_entitlement_event OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_digital_resource_catalog() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_digital_entitlement_update() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.digital_resource_catalog,sw_police.digital_entitlement,
 sw_police.digital_entitlement_event,sw_police.digital_entitlement_status,
 sw_police.digital_resource_capacity_status FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.digital_resource_catalog,sw_police.digital_entitlement,
 sw_police.digital_entitlement_event,sw_police.digital_entitlement_status,
 sw_police.digital_resource_capacity_status TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_digital_resource_catalog(),
 sw_police.guard_digital_entitlement_update(),
 sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text),
 sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text),
 sw_police.digital_entitlement_allows(text,text,text,text,bigint)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text),
 sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint)
 TO sw_game_command,sw_game_readonly;
