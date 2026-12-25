-- BP09 controlled police facility capacity, use and maintenance state.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 facility controls require the authorized resource writer foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_facility_profile (
  facility_id text PRIMARY KEY,
  facility_code text NOT NULL UNIQUE,
  facility_name text NOT NULL,
  facility_type text NOT NULL,
  location_ref text NOT NULL,
  owner_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id) ON DELETE RESTRICT,
  capacity integer NOT NULL CHECK(capacity>0),
  operational_state text NOT NULL CHECK(operational_state IN ('operational','maintenance','closed')),
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_police.resource_facility_use (
  facility_use_id text PRIMARY KEY,
  facility_id text NOT NULL REFERENCES sw_police.resource_facility_profile(facility_id) ON DELETE RESTRICT,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id) ON DELETE RESTRICT,
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id) ON DELETE RESTRICT,
  start_tick bigint NOT NULL CHECK(start_tick>=0),
  purpose text NOT NULL CHECK(length(btrim(purpose)) BETWEEN 5 AND 1000),
  use_state text NOT NULL CHECK(use_state IN ('active','closed')),
  opened_by_ref text NOT NULL,
  opening_decision_id text NOT NULL,
  opening_reason text NOT NULL,
  opening_source_ref text NOT NULL UNIQUE,
  opening_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  closed_tick bigint,
  closed_by_ref text,
  closing_decision_id text,
  closing_reason text,
  closing_source_ref text,
  closing_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  CHECK(
    (use_state='active' AND closed_tick IS NULL AND closed_by_ref IS NULL
      AND closing_decision_id IS NULL AND closing_reason IS NULL
      AND closing_source_ref IS NULL AND closing_event_id IS NULL)
    OR
    (use_state='closed' AND closed_tick IS NOT NULL AND closed_by_ref IS NOT NULL
      AND closing_decision_id IS NOT NULL AND closing_reason IS NOT NULL
      AND closing_source_ref IS NOT NULL AND closing_event_id IS NOT NULL
      AND closed_tick>=start_tick)
  )
);
CREATE UNIQUE INDEX resource_facility_one_active_use_per_person
  ON sw_police.resource_facility_use(facility_id,personnel_id) WHERE use_state='active';
CREATE INDEX resource_facility_use_active_idx
  ON sw_police.resource_facility_use(facility_id,use_state);

CREATE TABLE sw_police.resource_facility_event (
  facility_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  facility_id text NOT NULL REFERENCES sw_police.resource_facility_profile(facility_id) ON DELETE RESTRICT,
  facility_use_id text REFERENCES sw_police.resource_facility_use(facility_use_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN
    ('registered','use_opened','use_closed','maintenance_started','maintenance_completed','closed')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_police.guard_resource_facility_profile_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 facility changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 facility profiles cannot be deleted'; END IF;
  IF (OLD.facility_id,OLD.facility_code,OLD.facility_name,OLD.facility_type,
      OLD.location_ref,OLD.owner_component_id,OLD.capacity,OLD.source_ref)
     IS DISTINCT FROM
     (NEW.facility_id,NEW.facility_code,NEW.facility_name,NEW.facility_type,
      NEW.location_ref,NEW.owner_component_id,NEW.capacity,NEW.source_ref)
     OR OLD.operational_state=NEW.operational_state
     OR NEW.operational_state NOT IN ('operational','maintenance','closed') THEN
    RAISE EXCEPTION 'BP09 facility identity and capacity are immutable; state changes require a transition';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE FUNCTION sw_police.guard_resource_facility_use_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 facility use changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 facility use records cannot be deleted'; END IF;
  IF (OLD.facility_use_id,OLD.facility_id,OLD.personnel_id,OLD.unit_id,OLD.start_tick,
      OLD.purpose,OLD.opened_by_ref,OLD.opening_decision_id,OLD.opening_reason,
      OLD.opening_source_ref,OLD.opening_event_id)
     IS DISTINCT FROM
     (NEW.facility_use_id,NEW.facility_id,NEW.personnel_id,NEW.unit_id,NEW.start_tick,
      NEW.purpose,NEW.opened_by_ref,NEW.opening_decision_id,NEW.opening_reason,
      NEW.opening_source_ref,NEW.opening_event_id)
     OR OLD.use_state<>'active' OR NEW.use_state<>'closed' THEN
    RAISE EXCEPTION 'BP09 facility use origin is immutable and may close only once';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_facility_profile_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_facility_profile
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_facility_profile_change();
CREATE TRIGGER resource_facility_profile_no_truncate
BEFORE TRUNCATE ON sw_police.resource_facility_profile
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_facility_use_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_facility_use
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_facility_use_change();
CREATE TRIGGER resource_facility_use_no_truncate
BEFORE TRUNCATE ON sw_police.resource_facility_use
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_facility_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_facility_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_facility_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_facility_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_FACILITY_REGISTERED','Police facility registered'),
 ('RESOURCE_FACILITY_USE_OPENED','Police facility use commenced'),
 ('RESOURCE_FACILITY_USE_CLOSED','Police facility use ended'),
 ('RESOURCE_FACILITY_MAINTENANCE_STARTED','Police facility closed for maintenance'),
 ('RESOURCE_FACILITY_MAINTENANCE_COMPLETED','Police facility restored after maintenance')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_register_facility(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_facility_id text,p_facility_code text,p_facility_name text,p_facility_type text,
  p_location_ref text,p_owner_component_id text,p_capacity integer,
  p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_register_facility$
DECLARE actor text; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_facility',p_facility_id,p_expected_tick);
  IF p_facility_id IS NULL OR length(btrim(p_facility_id)) NOT BETWEEN 1 AND 160
     OR p_facility_code IS NULL OR length(btrim(p_facility_code)) NOT BETWEEN 1 AND 80
     OR p_facility_name IS NULL OR length(btrim(p_facility_name)) NOT BETWEEN 1 AND 160
     OR p_facility_type IS NULL OR length(btrim(p_facility_type)) NOT BETWEEN 1 AND 100
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_owner_component_id IS NULL OR length(btrim(p_owner_component_id)) NOT BETWEEN 1 AND 160
     OR p_capacity IS NULL OR p_capacity<=0 THEN
    RAISE EXCEPTION 'BP09 facility requires valid identity, location and positive capacity';
  END IF;
  attrs:=jsonb_build_object('operation','facility_register','facility_id',p_facility_id,
    'facility_code',p_facility_code,'facility_name',p_facility_name,'facility_type',p_facility_type,
    'location_ref',p_location_ref,'owner_component_id',p_owner_component_id,
    'capacity',p_capacity,'decision_id',p_decision_id);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'facility_id'=p_facility_id
        AND e.attributes->>'facility_code'=p_facility_code
        AND e.attributes->>'facility_name'=p_facility_name AND e.attributes->>'facility_type'=p_facility_type
        AND e.attributes->>'location_ref'=p_location_ref
        AND e.attributes->>'owner_component_id'=p_owner_component_id
        AND e.attributes->>'capacity'=p_capacity::text
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 facility registration idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_FACILITY_REGISTERED',p_expected_tick,actor,
    p_source_ref,p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_facility_profile(
    facility_id,facility_code,facility_name,facility_type,location_ref,owner_component_id,
    capacity,operational_state,source_ref
  ) VALUES(p_facility_id,p_facility_code,p_facility_name,p_facility_type,p_location_ref,
    p_owner_component_id,p_capacity,'operational',p_source_ref);
  INSERT INTO sw_police.resource_facility_event(
    facility_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_facility_id,'registered',p_expected_tick,actor,p_decision_id,
    'Facility registered',p_source_ref,event_id);
  RETURN event_id;
END
$bp09_register_facility$;

CREATE FUNCTION sw_police.bp09_record_facility_operation(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_facility_id text,p_action text,p_facility_use_id text,p_personnel_id uuid,
  p_unit_id text,p_purpose text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_facility_operation$
DECLARE actor text; facility sw_police.resource_facility_profile%ROWTYPE;
  use_row sw_police.resource_facility_use%ROWTYPE; event_id bigint; event_code text;
  event_kind text; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_facility',p_facility_id,p_expected_tick);
  IF p_action IS NULL OR p_action NOT IN ('enter','exit','maintenance','restore')
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 facility operation requires a supported action and reason';
  END IF;
  SELECT * INTO STRICT facility FROM sw_police.resource_facility_profile
    WHERE facility_id=p_facility_id FOR UPDATE;
  attrs:=jsonb_build_object('operation','facility_operation','facility_id',p_facility_id,
    'action',p_action,'facility_use_id',p_facility_use_id,'personnel_id',p_personnel_id,
    'unit_id',p_unit_id,'purpose',p_purpose,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'facility_id'=p_facility_id
        AND e.attributes->>'action'=p_action
        AND e.attributes->>'facility_use_id' IS NOT DISTINCT FROM p_facility_use_id
        AND e.attributes->>'personnel_id' IS NOT DISTINCT FROM p_personnel_id::text
        AND e.attributes->>'unit_id' IS NOT DISTINCT FROM p_unit_id
        AND e.attributes->>'purpose' IS NOT DISTINCT FROM p_purpose
        AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 facility operation idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF p_action='enter' THEN
    IF facility.operational_state<>'operational'
       OR p_facility_use_id IS NULL OR p_personnel_id IS NULL OR p_unit_id IS NULL
       OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 5 AND 1000 THEN
      RAISE EXCEPTION 'facility entry requires operational facility, serving personnel, unit and purpose';
    END IF;
    IF NOT EXISTS(
      SELECT 1 FROM sw_police.unit_membership um
      JOIN sw_police.personnel_service_current ps ON ps.personnel_id=um.personnel_id
      WHERE um.personnel_id=p_personnel_id AND um.unit_id=p_unit_id
        AND um.membership_type IN ('primary','attachment')
        AND um.effective_from_tick<=p_expected_tick
        AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=p_expected_tick)
        AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=p_expected_tick)
        AND ps.service_state IN ('active','probationary')
    ) THEN RAISE EXCEPTION 'facility use requires a current serving unit member'; END IF;
    IF (SELECT count(*) FROM sw_police.resource_facility_use
        WHERE facility_id=p_facility_id AND use_state='active')>=facility.capacity THEN
      RAISE EXCEPTION 'facility is at its approved capacity'; END IF;
    event_code:='RESOURCE_FACILITY_USE_OPENED'; event_kind:='use_opened';
  ELSIF p_action='exit' THEN
    SELECT * INTO STRICT use_row FROM sw_police.resource_facility_use
      WHERE facility_use_id=p_facility_use_id AND facility_id=p_facility_id FOR UPDATE;
    IF use_row.use_state<>'active' THEN RAISE EXCEPTION 'facility use is not active'; END IF;
    event_code:='RESOURCE_FACILITY_USE_CLOSED'; event_kind:='use_closed';
  ELSIF p_action='maintenance' THEN
    IF facility.operational_state<>'operational' OR EXISTS(
      SELECT 1 FROM sw_police.resource_facility_use WHERE facility_id=p_facility_id AND use_state='active'
    ) THEN RAISE EXCEPTION 'facility maintenance requires an operational facility with no active users'; END IF;
    event_code:='RESOURCE_FACILITY_MAINTENANCE_STARTED'; event_kind:='maintenance_started';
  ELSE
    IF facility.operational_state<>'maintenance' THEN RAISE EXCEPTION 'only a facility in maintenance can be restored'; END IF;
    event_code:='RESOURCE_FACILITY_MAINTENANCE_COMPLETED'; event_kind:='maintenance_completed';
  END IF;
  event_id:=sw_police.bp09_emit_event(event_code,p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  IF p_action='enter' THEN
    INSERT INTO sw_police.resource_facility_use(
      facility_use_id,facility_id,personnel_id,unit_id,start_tick,purpose,use_state,
      opened_by_ref,opening_decision_id,opening_reason,opening_source_ref,opening_event_id
    ) VALUES(p_facility_use_id,p_facility_id,p_personnel_id,p_unit_id,p_expected_tick,p_purpose,
      'active',actor,p_decision_id,p_reason,p_source_ref,event_id);
  ELSIF p_action='exit' THEN
    UPDATE sw_police.resource_facility_use SET use_state='closed',closed_tick=p_expected_tick,
      closed_by_ref=actor,closing_decision_id=p_decision_id,closing_reason=p_reason,
      closing_source_ref=p_source_ref,closing_event_id=event_id
      WHERE facility_use_id=p_facility_use_id;
  ELSIF p_action='maintenance' THEN
    UPDATE sw_police.resource_facility_profile SET operational_state='maintenance'
      WHERE facility_id=p_facility_id;
  ELSE
    UPDATE sw_police.resource_facility_profile SET operational_state='operational'
      WHERE facility_id=p_facility_id;
  END IF;
  INSERT INTO sw_police.resource_facility_event(
    facility_id,facility_use_id,event_kind,effective_tick,actor_ref,decision_id,
    reason,source_ref,source_event_id
  ) VALUES(p_facility_id,p_facility_use_id,event_kind,p_expected_tick,actor,p_decision_id,
    p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_facility_operation$;

CREATE VIEW sw_police.resource_facility_readiness AS
SELECT f.facility_id,f.facility_code,f.facility_name,f.facility_type,f.location_ref,
  f.capacity,f.operational_state,count(u.facility_use_id) FILTER(WHERE u.use_state='active')::integer AS active_use_count,
  f.capacity-count(u.facility_use_id) FILTER(WHERE u.use_state='active')::integer AS capacity_remaining,
  (f.operational_state='operational'
    AND count(u.facility_use_id) FILTER(WHERE u.use_state='active')<f.capacity) AS facility_ready
FROM sw_police.resource_facility_profile f
LEFT JOIN sw_police.resource_facility_use u ON u.facility_id=f.facility_id
GROUP BY f.facility_id,f.facility_code,f.facility_name,f.facility_type,f.location_ref,
  f.capacity,f.operational_state;

REVOKE ALL ON sw_police.resource_facility_profile,sw_police.resource_facility_use,
  sw_police.resource_facility_event,sw_police.resource_facility_readiness
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_facility_profile,sw_police.resource_facility_use,
  sw_police.resource_facility_event,sw_police.resource_facility_readiness
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_facility_profile_change(),
  sw_police.guard_resource_facility_use_change() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_register_facility(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,text,text),
  sw_police.bp09_record_facility_operation(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_register_facility(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,text,text),
  sw_police.bp09_record_facility_operation(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,text)
  TO sw_game_command;
