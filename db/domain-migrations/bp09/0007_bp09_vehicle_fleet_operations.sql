-- BP09 vehicle fleet identity, operation history and dispatch-readiness projection.
-- Dispatch authority, driver qualification and task suitability remain BP10/BP11 responsibilities.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
     OR to_regclass('sw_police.resource_asset_calibration_status') IS NULL THEN
    RAISE EXCEPTION 'BP09 fleet operations require authorized resource and calibration interfaces';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_vehicle_profile (
  asset_id text PRIMARY KEY REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  fleet_number text NOT NULL UNIQUE,
  registration_mark text NOT NULL UNIQUE,
  vehicle_type text NOT NULL,
  make_model text NOT NULL,
  ownership_kind text NOT NULL CHECK(ownership_kind IN ('owned','leased','rented','government_pool')),
  ownership_ref text NOT NULL,
  home_base_ref text NOT NULL,
  assigned_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id) ON DELETE RESTRICT,
  energy_kind text NOT NULL CHECK(energy_kind IN ('petrol','diesel','electric','hybrid')),
  energy_capacity numeric(18,3) NOT NULL CHECK(energy_capacity>0),
  minimum_dispatch_energy numeric(18,3) NOT NULL CHECK(minimum_dispatch_energy>=0 AND minimum_dispatch_energy<=energy_capacity),
  current_energy numeric(18,3) NOT NULL DEFAULT 0 CHECK(current_energy>=0 AND current_energy<=energy_capacity),
  odometer_value numeric(18,3) NOT NULL DEFAULT 0 CHECK(odometer_value>=0),
  odometer_unit text NOT NULL CHECK(odometer_unit IN ('km','mi')),
  roadworthiness_state text NOT NULL DEFAULT 'unknown'
    CHECK(roadworthiness_state IN ('unknown','roadworthy','unroadworthy','restricted')),
  roadworthiness_certificate_ref text,
  roadworthiness_due_tick bigint,
  insurance_expiry_tick bigint,
  permit_expiry_tick bigint,
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_vehicle_unit_idx ON sw_police.resource_vehicle_profile(assigned_unit_id,fleet_number);

CREATE TABLE sw_police.resource_vehicle_operation_event (
  vehicle_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_vehicle_profile(asset_id) ON DELETE RESTRICT,
  operation_kind text NOT NULL CHECK(operation_kind IN ('profile_registered','refuel','recharge','usage','roadworthiness','insurance','permit')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  prior_energy numeric(18,3),
  resulting_energy numeric(18,3),
  prior_odometer numeric(18,3),
  resulting_odometer numeric(18,3),
  roadworthiness_state text,
  provider_ref text,
  certificate_ref text,
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_vehicle_event_history_idx
  ON sw_police.resource_vehicle_operation_event(asset_id,vehicle_event_id);

CREATE FUNCTION sw_police.guard_resource_vehicle_profile_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 vehicle profile changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 vehicle profiles cannot be deleted'; END IF;
  IF (OLD.asset_id,OLD.fleet_number,OLD.registration_mark,OLD.vehicle_type,OLD.make_model,
      OLD.ownership_kind,OLD.ownership_ref,OLD.assigned_unit_id,OLD.energy_kind,
      OLD.energy_capacity,OLD.minimum_dispatch_energy,OLD.odometer_unit,OLD.source_ref)
     IS DISTINCT FROM
     (NEW.asset_id,NEW.fleet_number,NEW.registration_mark,NEW.vehicle_type,NEW.make_model,
      NEW.ownership_kind,NEW.ownership_ref,NEW.assigned_unit_id,NEW.energy_kind,
      NEW.energy_capacity,NEW.minimum_dispatch_energy,NEW.odometer_unit,NEW.source_ref) THEN
    RAISE EXCEPTION 'BP09 vehicle identity, ownership and approved capacity facts are immutable';
  END IF;
  IF NEW.current_energy<0 OR NEW.current_energy>NEW.energy_capacity
     OR NEW.odometer_value<OLD.odometer_value THEN
    RAISE EXCEPTION 'BP09 vehicle energy must remain within capacity and odometer cannot decrease';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_vehicle_profile_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_vehicle_profile
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_vehicle_profile_change();
CREATE TRIGGER resource_vehicle_profile_no_truncate
BEFORE TRUNCATE ON sw_police.resource_vehicle_profile
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_vehicle_operation_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_vehicle_operation_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_vehicle_operation_no_truncate
BEFORE TRUNCATE ON sw_police.resource_vehicle_operation_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_VEHICLE_PROFILE_REGISTERED','Police fleet vehicle profile registered'),
 ('RESOURCE_VEHICLE_REFUELLED','Fleet vehicle refuel recorded'),
 ('RESOURCE_VEHICLE_RECHARGED','Fleet vehicle recharge recorded'),
 ('RESOURCE_VEHICLE_USED','Fleet vehicle usage and odometer update recorded'),
 ('RESOURCE_VEHICLE_ROADWORTHINESS_RECORDED','Fleet vehicle roadworthiness certificate recorded'),
 ('RESOURCE_VEHICLE_INSURANCE_RECORDED','Fleet vehicle insurance certificate recorded'),
 ('RESOURCE_VEHICLE_PERMIT_RECORDED','Fleet vehicle operating permit recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_register_vehicle_profile(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_fleet_number text,p_registration_mark text,p_vehicle_type text,
  p_make_model text,p_ownership_kind text,p_ownership_ref text,p_home_base_ref text,
  p_assigned_unit_id text,p_energy_kind text,p_energy_capacity numeric,
  p_minimum_dispatch_energy numeric,p_odometer_unit text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_vehicle_profile$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  IF p_asset_id IS NULL OR p_assigned_unit_id IS NULL OR p_ownership_kind IS NULL
     OR p_energy_kind IS NULL OR p_odometer_unit IS NULL
     OR p_fleet_number IS NULL OR length(btrim(p_fleet_number)) NOT BETWEEN 1 AND 80
     OR p_registration_mark IS NULL OR length(btrim(p_registration_mark)) NOT BETWEEN 1 AND 80
     OR p_vehicle_type IS NULL OR length(btrim(p_vehicle_type)) NOT BETWEEN 1 AND 100
     OR p_make_model IS NULL OR length(btrim(p_make_model)) NOT BETWEEN 1 AND 160
     OR p_ownership_kind NOT IN ('owned','leased','rented','government_pool')
     OR p_ownership_ref IS NULL OR length(btrim(p_ownership_ref)) NOT BETWEEN 1 AND 200
     OR p_home_base_ref IS NULL OR length(btrim(p_home_base_ref)) NOT BETWEEN 1 AND 200
     OR p_energy_kind NOT IN ('petrol','diesel','electric','hybrid')
     OR p_energy_capacity IS NULL OR p_energy_capacity<=0
     OR p_minimum_dispatch_energy IS NULL OR p_minimum_dispatch_energy<0
     OR p_minimum_dispatch_energy>p_energy_capacity
     OR p_odometer_unit NOT IN ('km','mi') THEN
    RAISE EXCEPTION 'BP09 vehicle profile contains invalid identity, ownership, energy or odometer data';
  END IF;
  attrs:=jsonb_build_object('operation','vehicle_profile_register','asset_id',p_asset_id,
    'fleet_number',p_fleet_number,'registration_mark',p_registration_mark,'vehicle_type',p_vehicle_type,
    'make_model',p_make_model,'ownership_kind',p_ownership_kind,'ownership_ref',p_ownership_ref,
    'home_base_ref',p_home_base_ref,'assigned_unit_id',p_assigned_unit_id,'energy_kind',p_energy_kind,
    'energy_capacity',p_energy_capacity,'minimum_dispatch_energy',p_minimum_dispatch_energy,
    'odometer_unit',p_odometer_unit,'decision_id',p_decision_id);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'asset_id'=p_asset_id
        AND e.attributes->>'fleet_number'=p_fleet_number
        AND e.attributes->>'registration_mark'=p_registration_mark
        AND e.attributes->>'vehicle_type'=p_vehicle_type AND e.attributes->>'make_model'=p_make_model
        AND e.attributes->>'ownership_kind'=p_ownership_kind AND e.attributes->>'ownership_ref'=p_ownership_ref
        AND e.attributes->>'home_base_ref'=p_home_base_ref AND e.attributes->>'assigned_unit_id'=p_assigned_unit_id
        AND e.attributes->>'energy_kind'=p_energy_kind AND e.attributes->>'energy_capacity'=p_energy_capacity::text
        AND e.attributes->>'minimum_dispatch_energy'=p_minimum_dispatch_energy::text
        AND e.attributes->>'odometer_unit'=p_odometer_unit
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 vehicle profile idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  IF asset.lifecycle_state IN ('lost','retired','written_off','disposed')
     OR asset.serviceability_state NOT IN ('serviceable','unknown') THEN
    RAISE EXCEPTION 'vehicle profile cannot be added to an unavailable resource asset';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.resource_model m
    JOIN sw_police.resource_category c ON c.category_code=m.category_code
    WHERE m.resource_model_id=asset.resource_model_id AND upper(c.category_code)='VEHICLE'
  ) THEN
    RAISE EXCEPTION 'vehicle profile requires a resource model in the VEHICLE category';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.resource_allocation a
    WHERE a.asset_id=p_asset_id AND a.unit_id=p_assigned_unit_id
      AND a.status='active' AND a.effective_to_tick IS NULL
      AND a.allocation_type='unit_pool' AND a.effective_from_tick<=p_expected_tick
  ) THEN
    RAISE EXCEPTION 'vehicle fleet profile must match an active unit-pool allocation; observed %',
      (SELECT COALESCE(jsonb_agg(jsonb_build_object('unit_id',a.unit_id,'allocation_type',a.allocation_type,
        'status',a.status,'effective_from_tick',a.effective_from_tick,'effective_to_tick',a.effective_to_tick)),'[]'::jsonb)
       FROM sw_police.resource_allocation a WHERE a.asset_id=p_asset_id);
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_VEHICLE_PROFILE_REGISTERED',p_expected_tick,
    actor,p_source_ref,p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_vehicle_profile(
    asset_id,fleet_number,registration_mark,vehicle_type,make_model,ownership_kind,
    ownership_ref,home_base_ref,assigned_unit_id,energy_kind,energy_capacity,
    minimum_dispatch_energy,odometer_unit,source_ref
  ) VALUES(p_asset_id,p_fleet_number,p_registration_mark,p_vehicle_type,p_make_model,p_ownership_kind,
    p_ownership_ref,p_home_base_ref,p_assigned_unit_id,p_energy_kind,p_energy_capacity,
    p_minimum_dispatch_energy,p_odometer_unit,p_source_ref);
  INSERT INTO sw_police.resource_vehicle_operation_event(
    asset_id,operation_kind,effective_tick,prior_energy,resulting_energy,
    prior_odometer,resulting_odometer,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_asset_id,'profile_registered',p_expected_tick,0,0,0,0,actor,p_decision_id,
    'Vehicle fleet profile registered',p_source_ref,event_id);
  RETURN event_id;
END
$bp09_vehicle_profile$;

CREATE FUNCTION sw_police.bp09_record_vehicle_operation(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_operation_kind text,p_energy_delta numeric,p_odometer_value numeric,
  p_roadworthiness_state text,p_provider_ref text,p_certificate_ref text,
  p_due_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_vehicle_operation$
DECLARE actor text; vehicle sw_police.resource_vehicle_profile%ROWTYPE;
  asset sw_police.resource_asset%ROWTYPE; event_id bigint; next_energy numeric;
  next_odometer numeric; event_code text; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  IF p_operation_kind IS NULL OR p_operation_kind NOT IN ('refuel','recharge','usage','roadworthiness','insurance','permit')
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 vehicle operation requires a supported operation and reason';
  END IF;
  SELECT * INTO STRICT vehicle FROM sw_police.resource_vehicle_profile WHERE asset_id=p_asset_id FOR UPDATE;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  attrs:=jsonb_build_object('operation',p_operation_kind,'asset_id',p_asset_id,
    'energy_delta',p_energy_delta,'odometer_value',p_odometer_value,
    'roadworthiness_state',p_roadworthiness_state,'provider_ref',p_provider_ref,
    'certificate_ref',p_certificate_ref,'due_tick',p_due_tick,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'asset_id'=p_asset_id
        AND e.attributes->>'operation'=p_operation_kind AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason
        AND e.attributes->>'energy_delta' IS NOT DISTINCT FROM p_energy_delta::text
        AND e.attributes->>'odometer_value' IS NOT DISTINCT FROM p_odometer_value::text
        AND e.attributes->>'roadworthiness_state' IS NOT DISTINCT FROM p_roadworthiness_state
        AND e.attributes->>'provider_ref' IS NOT DISTINCT FROM p_provider_ref
        AND e.attributes->>'certificate_ref' IS NOT DISTINCT FROM p_certificate_ref
        AND e.attributes->>'due_tick' IS NOT DISTINCT FROM p_due_tick::text;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 vehicle operation idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  next_energy:=vehicle.current_energy;
  next_odometer:=vehicle.odometer_value;
  IF p_operation_kind IN ('refuel','recharge') THEN
    IF p_energy_delta IS NULL OR p_energy_delta<=0 OR p_odometer_value IS NOT NULL THEN
      RAISE EXCEPTION 'refuel or recharge requires a positive energy amount and no odometer change';
    END IF;
    IF (p_operation_kind='refuel' AND vehicle.energy_kind NOT IN ('petrol','diesel','hybrid'))
       OR (p_operation_kind='recharge' AND vehicle.energy_kind NOT IN ('electric','hybrid')) THEN
      RAISE EXCEPTION 'energy operation does not match the vehicle energy type';
    END IF;
    IF p_provider_ref IS NULL OR length(btrim(p_provider_ref)) NOT BETWEEN 1 AND 200 THEN
      RAISE EXCEPTION 'vehicle refuel or recharge requires a provider reference';
    END IF;
    next_energy:=vehicle.current_energy+p_energy_delta;
    IF next_energy>vehicle.energy_capacity THEN RAISE EXCEPTION 'vehicle energy exceeds approved capacity'; END IF;
  ELSIF p_operation_kind='usage' THEN
    IF p_odometer_value IS NULL OR p_odometer_value<vehicle.odometer_value
       OR p_energy_delta IS NULL OR p_energy_delta>0 THEN
      RAISE EXCEPTION 'vehicle usage requires a non-decreasing odometer and non-positive energy delta';
    END IF;
    next_odometer:=p_odometer_value;
    next_energy:=vehicle.current_energy+p_energy_delta;
    IF next_energy<0 THEN RAISE EXCEPTION 'vehicle usage cannot consume more energy than is recorded'; END IF;
  ELSIF p_operation_kind='roadworthiness' THEN
    IF p_roadworthiness_state IS NULL OR p_roadworthiness_state NOT IN ('roadworthy','unroadworthy','restricted')
       OR p_certificate_ref IS NULL OR length(btrim(p_certificate_ref)) NOT BETWEEN 1 AND 240
       OR p_due_tick IS NULL OR p_due_tick<=p_expected_tick
       OR p_energy_delta IS NOT NULL OR p_odometer_value IS NOT NULL THEN
      RAISE EXCEPTION 'roadworthiness update requires a valid state, certificate and future due tick';
    END IF;
  ELSE
    IF p_provider_ref IS NULL OR length(btrim(p_provider_ref)) NOT BETWEEN 1 AND 200
       OR p_certificate_ref IS NULL OR length(btrim(p_certificate_ref)) NOT BETWEEN 1 AND 240
       OR p_due_tick IS NULL OR p_due_tick<=p_expected_tick
       OR p_roadworthiness_state IS NOT NULL
       OR p_energy_delta IS NOT NULL OR p_odometer_value IS NOT NULL THEN
      RAISE EXCEPTION 'insurance or permit update requires issuer, certificate and future expiry tick';
    END IF;
  END IF;
  event_code:=CASE p_operation_kind
    WHEN 'usage' THEN 'RESOURCE_VEHICLE_USED'
    WHEN 'roadworthiness' THEN 'RESOURCE_VEHICLE_ROADWORTHINESS_RECORDED'
    WHEN 'insurance' THEN 'RESOURCE_VEHICLE_INSURANCE_RECORDED'
    WHEN 'permit' THEN 'RESOURCE_VEHICLE_PERMIT_RECORDED'
    WHEN 'recharge' THEN 'RESOURCE_VEHICLE_RECHARGED'
    ELSE 'RESOURCE_VEHICLE_REFUELLED' END;
  event_id:=sw_police.bp09_emit_event(event_code,p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_vehicle_profile SET current_energy=next_energy,
    odometer_value=next_odometer,
    roadworthiness_state=COALESCE(p_roadworthiness_state,roadworthiness_state),
    roadworthiness_certificate_ref=COALESCE(p_certificate_ref,roadworthiness_certificate_ref),
    roadworthiness_due_tick=CASE WHEN p_operation_kind='roadworthiness' THEN p_due_tick ELSE roadworthiness_due_tick END,
    insurance_expiry_tick=CASE WHEN p_operation_kind='insurance' THEN p_due_tick ELSE insurance_expiry_tick END,
    permit_expiry_tick=CASE WHEN p_operation_kind='permit' THEN p_due_tick ELSE permit_expiry_tick END
    WHERE asset_id=p_asset_id;
  IF p_operation_kind='roadworthiness' AND p_roadworthiness_state<>'roadworthy' THEN
    UPDATE sw_police.resource_asset SET lifecycle_state='maintenance',
      serviceability_state='unserviceable' WHERE asset_id=p_asset_id;
  END IF;
  INSERT INTO sw_police.resource_vehicle_operation_event(
    asset_id,operation_kind,effective_tick,prior_energy,resulting_energy,
    prior_odometer,resulting_odometer,roadworthiness_state,provider_ref,certificate_ref,
    actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_asset_id,p_operation_kind,p_expected_tick,vehicle.current_energy,next_energy,
    vehicle.odometer_value,next_odometer,p_roadworthiness_state,p_provider_ref,p_certificate_ref,
    actor,p_decision_id,p_reason,p_source_ref,event_id);
  IF p_operation_kind='roadworthiness' THEN
    INSERT INTO sw_police.resource_asset_event(
      asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
      prior_serviceability_state,resulting_serviceability_state,effective_tick,
      source_event_id,actor_ref,reason,source_ref
    ) VALUES(p_asset_id,'serviceability_changed',asset.lifecycle_state,
      CASE WHEN p_roadworthiness_state='roadworthy' THEN asset.lifecycle_state ELSE 'maintenance' END,
      asset.serviceability_state,
      CASE WHEN p_roadworthiness_state='roadworthy' THEN asset.serviceability_state ELSE 'unserviceable' END,
      p_expected_tick,event_id,actor,p_reason,p_source_ref);
  END IF;
  RETURN event_id;
END
$bp09_vehicle_operation$;

CREATE VIEW sw_police.resource_vehicle_readiness AS
SELECT v.asset_id,v.fleet_number,v.registration_mark,v.vehicle_type,v.make_model,
  v.assigned_unit_id,v.energy_kind,v.current_energy,v.minimum_dispatch_energy,
  v.odometer_value,v.odometer_unit,v.roadworthiness_state,
  a.lifecycle_state,a.serviceability_state,
  c.calibration_current,
  (a.lifecycle_state='allocated' AND a.serviceability_state='serviceable'
    AND v.roadworthiness_state='roadworthy'
    AND v.current_energy>=v.minimum_dispatch_energy
    AND EXISTS(SELECT 1 FROM sw_police.resource_allocation al WHERE al.asset_id=v.asset_id
      AND al.unit_id=v.assigned_unit_id AND al.status='active' AND al.effective_to_tick IS NULL
      AND al.allocation_type='unit_pool')
    AND v.roadworthiness_due_tick>s.world_tick
    AND v.insurance_expiry_tick>s.world_tick
    AND v.permit_expiry_tick>s.world_tick
    AND c.calibration_current
    AND NOT EXISTS(SELECT 1 FROM sw_police.resource_asset_defect_status ds
      JOIN sw_police.resource_asset_defect d ON d.defect_id=ds.defect_id
      WHERE d.asset_id=v.asset_id AND ds.defect_state IN ('open','work_ordered'))
    AND NOT EXISTS(SELECT 1 FROM sw_police.resource_asset_custody cu
      WHERE cu.asset_id=v.asset_id AND cu.returned_tick IS NULL)
    AND NOT EXISTS(SELECT 1 FROM sw_police.resource_work_order wo
      WHERE wo.asset_id=v.asset_id AND wo.work_state IN ('open','in_progress','completed_pending_acceptance'))
  ) AS vehicle_resource_ready
FROM sw_police.resource_vehicle_profile v
CROSS JOIN sw_runtime.state s
JOIN sw_police.resource_asset a ON a.asset_id=v.asset_id
JOIN sw_police.resource_asset_calibration_status c ON c.asset_id=v.asset_id;

REVOKE ALL ON sw_police.resource_vehicle_profile,sw_police.resource_vehicle_operation_event,
  sw_police.resource_vehicle_readiness FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_vehicle_profile,sw_police.resource_vehicle_operation_event,
  sw_police.resource_vehicle_readiness TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_vehicle_profile_change() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_register_vehicle_profile(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,numeric,numeric,text,text,text),
  sw_police.bp09_record_vehicle_operation(uuid,uuid,text,bigint,text,text,numeric,numeric,text,text,text,bigint,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_register_vehicle_profile(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,numeric,numeric,text,text,text),
  sw_police.bp09_record_vehicle_operation(uuid,uuid,text,bigint,text,text,numeric,numeric,text,text,text,bigint,text,text,text)
  TO sw_game_command;
