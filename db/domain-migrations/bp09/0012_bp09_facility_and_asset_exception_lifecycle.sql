-- BP09 police facility-use and controlled asset exception lifecycle.
-- BP02/BP04 remain authoritative for property/building/space identity.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 facility and exception controls require the authorized writer foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.facility_use (
  facility_use_id text PRIMARY KEY,
  property_ref text NOT NULL,
  building_ref text NOT NULL,
  space_ref text NOT NULL,
  facility_function text NOT NULL CHECK(facility_function IN
    ('headquarters','station','substation','garage','secure_store','interview_room',
     'custody_space','training_room','laboratory','administrative','temporary_site','other')),
  occupying_component_ref text NOT NULL,
  agreement_ref text NOT NULL,
  occupancy_state text NOT NULL CHECK(occupancy_state IN ('occupied','shared','vacant','suspended','closed')),
  approved_capacity integer NOT NULL CHECK(approved_capacity>=0),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick)
);
CREATE INDEX facility_use_space_idx ON sw_police.facility_use(property_ref,building_ref,space_ref);
CREATE TABLE sw_police.facility_use_event (
  facility_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  facility_use_id text NOT NULL REFERENCES sw_police.facility_use(facility_use_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('registered','occupancy_changed','closed')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  prior_state text,
  resulting_state text NOT NULL,
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX facility_use_event_history_idx ON sw_police.facility_use_event(facility_use_id,facility_event_id);

CREATE FUNCTION sw_police.guard_facility_use_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 facility-use changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 facility-use records cannot be deleted'; END IF;
  IF (OLD.facility_use_id,OLD.property_ref,OLD.building_ref,OLD.space_ref,OLD.facility_function,
      OLD.occupying_component_ref,OLD.agreement_ref,OLD.approved_capacity,OLD.effective_from_tick,OLD.source_ref)
     IS DISTINCT FROM
     (NEW.facility_use_id,NEW.property_ref,NEW.building_ref,NEW.space_ref,NEW.facility_function,
      NEW.occupying_component_ref,NEW.agreement_ref,NEW.approved_capacity,NEW.effective_from_tick,NEW.source_ref)
     OR OLD.occupancy_state IN ('closed','vacant') THEN
    RAISE EXCEPTION 'BP09 facility identity is immutable and closed/vacant records cannot be reopened';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER facility_use_guard BEFORE UPDATE OR DELETE ON sw_police.facility_use
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_facility_use_change();
CREATE TRIGGER facility_use_no_truncate BEFORE TRUNCATE ON sw_police.facility_use
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER facility_use_event_immutable BEFORE UPDATE OR DELETE ON sw_police.facility_use_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER facility_use_event_no_truncate BEFORE TRUNCATE ON sw_police.facility_use_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_FACILITY_USE_REGISTERED','Police facility occupancy or use registered'),
 ('POLICE_FACILITY_USE_CHANGED','Police facility occupancy state changed'),
 ('RESOURCE_EXCEPTION_RECORDED','Police resource loss, damage, recovery, write-off or disposal recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_record_facility_use(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_facility_use_id text,p_property_ref text,p_building_ref text,p_space_ref text,
  p_facility_function text,p_component_ref text,p_agreement_ref text,
  p_occupancy_state text,p_approved_capacity integer,p_reason text,
  p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $facility_use$
DECLARE actor text; prior sw_police.facility_use%ROWTYPE; event_id bigint; attrs jsonb; code text;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','facility_use',p_facility_use_id,p_expected_tick);
  IF p_facility_use_id IS NULL OR length(btrim(p_facility_use_id)) NOT BETWEEN 1 AND 160
     OR p_property_ref IS NULL OR p_building_ref IS NULL OR p_space_ref IS NULL
     OR p_component_ref IS NULL OR p_agreement_ref IS NULL
     OR p_facility_function NOT IN ('headquarters','station','substation','garage','secure_store',
       'interview_room','custody_space','training_room','laboratory','administrative','temporary_site','other')
     OR p_occupancy_state NOT IN ('occupied','shared','vacant','suspended','closed')
     OR p_approved_capacity IS NULL OR p_approved_capacity<0
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 facility-use registration requires valid BP02/BP04 references, occupancy and reason';
  END IF;
  attrs:=jsonb_build_object('operation','facility_use','facility_use_id',p_facility_use_id,
    'property_ref',p_property_ref,'building_ref',p_building_ref,'space_ref',p_space_ref,
    'facility_function',p_facility_function,'component_ref',p_component_ref,
    'agreement_ref',p_agreement_ref,'occupancy_state',p_occupancy_state,
    'approved_capacity',p_approved_capacity,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'facility_use_id'=p_facility_use_id
        AND e.attributes->>'occupancy_state'=p_occupancy_state
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 facility-use idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO prior FROM sw_police.facility_use WHERE facility_use_id=p_facility_use_id FOR UPDATE;
  IF FOUND THEN
    IF (prior.property_ref,prior.building_ref,prior.space_ref,prior.facility_function,
        prior.occupying_component_ref,prior.agreement_ref,prior.approved_capacity)
       IS DISTINCT FROM (p_property_ref,p_building_ref,p_space_ref,p_facility_function,
        p_component_ref,p_agreement_ref,p_approved_capacity)
       OR prior.occupancy_state IN ('closed','vacant') THEN
      RAISE EXCEPTION 'BP09 facility-use identity conflict or closed record';
    END IF;
    code:='POLICE_FACILITY_USE_CHANGED';
  ELSE
    code:='POLICE_FACILITY_USE_REGISTERED';
  END IF;
  event_id:=sw_police.bp09_emit_event(code,p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  IF prior.facility_use_id IS NULL THEN
    INSERT INTO sw_police.facility_use(
      facility_use_id,property_ref,building_ref,space_ref,facility_function,
      occupying_component_ref,agreement_ref,occupancy_state,approved_capacity,
      effective_from_tick,source_ref
    ) VALUES(p_facility_use_id,p_property_ref,p_building_ref,p_space_ref,p_facility_function,
      p_component_ref,p_agreement_ref,p_occupancy_state,p_approved_capacity,p_expected_tick,p_source_ref);
  ELSE
    UPDATE sw_police.facility_use SET occupancy_state=p_occupancy_state,
      effective_to_tick=CASE WHEN p_occupancy_state IN ('closed','vacant') THEN p_expected_tick ELSE NULL END
      WHERE facility_use_id=p_facility_use_id;
  END IF;
  INSERT INTO sw_police.facility_use_event(
    facility_use_id,event_kind,effective_tick,prior_state,resulting_state,
    actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_facility_use_id,CASE WHEN prior.facility_use_id IS NULL THEN 'registered'
    WHEN p_occupancy_state IN ('closed','vacant') THEN 'closed' ELSE 'occupancy_changed' END,
    p_expected_tick,prior.occupancy_state,p_occupancy_state,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$facility_use$;

CREATE TABLE sw_police.resource_exception_case (
  exception_case_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  case_kind text NOT NULL CHECK(case_kind IN ('loss','theft','damage','recovery','write_off','disposal')),
  case_state text NOT NULL CHECK(case_state IN ('open','recovered','resolved','closed')),
  linked_case_id text REFERENCES sw_police.resource_exception_case(exception_case_id) ON DELETE RESTRICT,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  closed_tick bigint,
  closing_actor_ref text,
  closing_decision_id text,
  closing_reason text,
  closing_source_ref text,
  closing_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  CHECK((case_state='open' AND closed_tick IS NULL AND closing_event_id IS NULL)
     OR (case_state<>'open' AND closed_tick IS NOT NULL AND closing_event_id IS NOT NULL
       AND closing_actor_ref IS NOT NULL AND closing_decision_id IS NOT NULL
       AND closing_reason IS NOT NULL AND closing_source_ref IS NOT NULL))
);
CREATE UNIQUE INDEX resource_exception_one_open_loss
  ON sw_police.resource_exception_case(asset_id) WHERE case_state='open' AND case_kind IN ('loss','theft','damage');
CREATE TABLE sw_police.resource_exception_event (
  exception_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  exception_case_id text NOT NULL REFERENCES sw_police.resource_exception_case(exception_case_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('opened','recovered','resolved','written_off','disposed')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_exception_event_history_idx
  ON sw_police.resource_exception_event(exception_case_id,exception_event_id);

CREATE FUNCTION sw_police.guard_resource_exception_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 exception changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 exception cases cannot be deleted'; END IF;
  IF (OLD.exception_case_id,OLD.asset_id,OLD.case_kind,OLD.linked_case_id,OLD.effective_tick,
      OLD.actor_ref,OLD.decision_id,OLD.reason,OLD.source_ref,OLD.source_event_id)
     IS DISTINCT FROM
     (NEW.exception_case_id,NEW.asset_id,NEW.case_kind,NEW.linked_case_id,NEW.effective_tick,
      NEW.actor_ref,NEW.decision_id,NEW.reason,NEW.source_ref,NEW.source_event_id)
     OR OLD.case_state<>'open' OR NEW.case_state NOT IN ('recovered','resolved','closed') THEN
    RAISE EXCEPTION 'BP09 exception origin is immutable and may close only once';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_exception_case_guard BEFORE UPDATE OR DELETE ON sw_police.resource_exception_case
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_exception_change();
CREATE TRIGGER resource_exception_case_no_truncate BEFORE TRUNCATE ON sw_police.resource_exception_case
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_exception_event_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_exception_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_exception_event_no_truncate BEFORE TRUNCATE ON sw_police.resource_exception_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

CREATE FUNCTION sw_police.bp09_record_resource_exception(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_exception_case_id text,p_asset_id text,p_case_kind text,p_linked_case_id text,
  p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $resource_exception$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; prior sw_police.resource_exception_case%ROWTYPE;
  linked sw_police.resource_exception_case%ROWTYPE; event_id bigint; attrs jsonb;
  event_code text; event_kind text; next_lifecycle text; next_serviceability text;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_exception_case',p_exception_case_id,p_expected_tick);
  IF p_case_kind NOT IN ('loss','theft','damage','recovery','write_off','disposal')
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 exception requires a supported case kind and reason';
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  attrs:=jsonb_build_object('operation','resource_exception','exception_case_id',p_exception_case_id,
    'asset_id',p_asset_id,'case_kind',p_case_kind,'linked_case_id',p_linked_case_id,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'exception_case_id'=p_exception_case_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'case_kind'=p_case_kind
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 exception idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF p_case_kind='recovery' THEN
    SELECT * INTO STRICT linked FROM sw_police.resource_exception_case
      WHERE exception_case_id=p_linked_case_id AND asset_id=p_asset_id
      AND case_kind IN ('loss','theft') AND case_state='open' FOR UPDATE;
    event_code:='RESOURCE_EXCEPTION_RECORDED'; event_kind:='recovered';
    UPDATE sw_police.resource_exception_case SET case_state='recovered',
      closed_tick=p_expected_tick,closing_actor_ref=actor,closing_decision_id=p_decision_id,
      closing_reason=p_reason,closing_source_ref=p_source_ref,closing_event_id=NULL
      WHERE exception_case_id=p_linked_case_id;
  ELSE
    IF p_case_kind IN ('loss','theft','damage') AND EXISTS(
      SELECT 1 FROM sw_police.resource_exception_case WHERE asset_id=p_asset_id
        AND case_state='open' AND case_kind IN ('loss','theft','damage')
    ) THEN RAISE EXCEPTION 'asset already has an open loss, theft or damage case'; END IF;
    event_code:='RESOURCE_EXCEPTION_RECORDED';
    event_kind:=CASE p_case_kind WHEN 'write_off' THEN 'written_off'
      WHEN 'disposal' THEN 'disposed' ELSE 'opened' END;
  END IF;
  event_id:=sw_police.bp09_emit_event(event_code,p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
  IF p_case_kind='recovery' THEN
    UPDATE sw_police.resource_exception_case SET closing_event_id=event_id
      WHERE exception_case_id=p_linked_case_id;
  ELSE
    INSERT INTO sw_police.resource_exception_case(
      exception_case_id,asset_id,case_kind,case_state,linked_case_id,effective_tick,
      actor_ref,decision_id,reason,source_ref,source_event_id,
      closed_tick,closing_actor_ref,closing_decision_id,closing_reason,closing_source_ref,closing_event_id
    ) VALUES(p_exception_case_id,p_asset_id,p_case_kind,
      CASE WHEN p_case_kind IN ('write_off','disposal') THEN 'closed' ELSE 'open' END,
      p_linked_case_id,p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id,
      CASE WHEN p_case_kind IN ('write_off','disposal') THEN p_expected_tick END,
      CASE WHEN p_case_kind IN ('write_off','disposal') THEN actor END,
      CASE WHEN p_case_kind IN ('write_off','disposal') THEN p_decision_id END,
      CASE WHEN p_case_kind IN ('write_off','disposal') THEN p_reason END,
      CASE WHEN p_case_kind IN ('write_off','disposal') THEN p_source_ref END,
      CASE WHEN p_case_kind IN ('write_off','disposal') THEN event_id END);
  END IF;
  PERFORM set_config('sw_police.bp09_writer','on',true);
  IF p_case_kind='loss' OR p_case_kind='theft' THEN
    next_lifecycle:='lost'; next_serviceability:='unserviceable';
  ELSIF p_case_kind='damage' THEN
    next_lifecycle:='quarantined'; next_serviceability:='unserviceable';
  ELSIF p_case_kind='recovery' THEN
    next_lifecycle:='maintenance'; next_serviceability:='unserviceable';
  ELSIF p_case_kind='write_off' THEN
    next_lifecycle:='written_off'; next_serviceability:='unserviceable';
  ELSIF p_case_kind='disposal' THEN
    next_lifecycle:='disposed'; next_serviceability:='unserviceable';
  ELSE
    next_lifecycle:=asset.lifecycle_state; next_serviceability:=asset.serviceability_state;
  END IF;
  IF (asset.lifecycle_state,asset.serviceability_state) IS DISTINCT FROM (next_lifecycle,next_serviceability) THEN
    UPDATE sw_police.resource_asset SET lifecycle_state=next_lifecycle,
      serviceability_state=next_serviceability WHERE asset_id=p_asset_id;
    INSERT INTO sw_police.resource_asset_event(
      asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
      prior_serviceability_state,resulting_serviceability_state,effective_tick,
      source_event_id,actor_ref,reason,source_ref
    ) VALUES(p_asset_id,CASE p_case_kind WHEN 'loss' THEN 'lost' WHEN 'theft' THEN 'lost'
      WHEN 'recovery' THEN 'recovered' ELSE 'lifecycle_changed' END,
      asset.lifecycle_state,next_lifecycle,asset.serviceability_state,next_serviceability,
      p_expected_tick,event_id,actor,p_reason,p_source_ref);
  END IF;
  INSERT INTO sw_police.resource_exception_event(
    exception_case_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(CASE WHEN p_case_kind='recovery' THEN p_linked_case_id ELSE p_exception_case_id END,
    event_kind,p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$resource_exception$;

CREATE VIEW sw_police.facility_use_readiness AS
SELECT facility_use_id,property_ref,building_ref,space_ref,facility_function,
  occupying_component_ref,occupancy_state,approved_capacity,effective_from_tick,effective_to_tick,
  (occupancy_state IN ('occupied','shared') AND effective_to_tick IS NULL) AS facility_available
FROM sw_police.facility_use;

CREATE VIEW sw_police.resource_exception_status AS
SELECT c.exception_case_id,c.asset_id,c.case_kind,c.case_state,c.effective_tick,
  c.actor_ref,c.reason,c.closed_tick,c.closing_actor_ref
FROM sw_police.resource_exception_case c;

ALTER TABLE sw_police.facility_use OWNER TO sw_police_owner;
ALTER TABLE sw_police.facility_use_event OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_exception_case OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_exception_event OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_facility_use_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_exception_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_record_facility_use(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,integer,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_record_resource_exception(uuid,uuid,text,bigint,text,text,text,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.facility_use,sw_police.facility_use_event,
  sw_police.resource_exception_case,sw_police.resource_exception_event,
  sw_police.facility_use_readiness,sw_police.resource_exception_status
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.facility_use,sw_police.facility_use_event,
  sw_police.resource_exception_case,sw_police.resource_exception_event,
  sw_police.facility_use_readiness,sw_police.resource_exception_status
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_facility_use_change(),
  sw_police.guard_resource_exception_change(),
  sw_police.bp09_record_facility_use(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,integer,text,text,text),
  sw_police.bp09_record_resource_exception(uuid,uuid,text,bigint,text,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_record_facility_use(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,integer,text,text,text),
  sw_police.bp09_record_resource_exception(uuid,uuid,text,bigint,text,text,text,text,text,text,text)
  TO sw_game_command;
