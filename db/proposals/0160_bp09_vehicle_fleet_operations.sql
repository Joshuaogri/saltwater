-- BP09 fleet identity, vehicle usage, fuel/charge and roadworthiness.
-- Proposal only; not applied to Neon or executed against disposable PostgreSQL.
BEGIN;

CREATE TABLE sw_police.vehicle_profile (
 vehicle_asset_id text PRIMARY KEY REFERENCES sw_police.resource_asset(asset_id),
 fleet_number text NOT NULL UNIQUE,
 registration_mark text NOT NULL UNIQUE,
 vehicle_type text NOT NULL,
 make_model text NOT NULL,
 ownership_kind text NOT NULL CHECK(ownership_kind IN ('owned','leased','loaned')),
 ownership_ref text NOT NULL,
 home_base_ref text NOT NULL,
 assigned_unit_id text REFERENCES sw_police.unit_profile(unit_id),
 energy_kind text NOT NULL CHECK(energy_kind IN ('petrol','diesel','hybrid','electric','other')),
 energy_capacity numeric(12,3) NOT NULL CHECK(energy_capacity>0),
 minimum_dispatch_energy numeric(12,3) NOT NULL CHECK(minimum_dispatch_energy>=0),
 odometer_value numeric(14,2) NOT NULL DEFAULT 0 CHECK(odometer_value>=0),
 current_energy numeric(12,3) NOT NULL DEFAULT 0 CHECK(current_energy>=0),
 odometer_unit text NOT NULL DEFAULT 'km' CHECK(odometer_unit IN ('km','mi')),
 roadworthiness_state text NOT NULL DEFAULT 'unknown'
  CHECK(roadworthiness_state IN ('unknown','roadworthy','restricted','unroadworthy')),
 insurance_ref text,
 permit_ref text,
 source_ref text NOT NULL UNIQUE,
 CHECK(minimum_dispatch_energy<=energy_capacity)
);

CREATE TABLE sw_police.vehicle_operational_event (
 vehicle_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 vehicle_asset_id text NOT NULL REFERENCES sw_police.vehicle_profile(vehicle_asset_id),
 event_kind text NOT NULL CHECK(event_kind IN
  ('usage','refuel','recharge','roadworthiness_passed','roadworthiness_failed','roadworthiness_restricted')),
 prior_odometer numeric(14,2),
 resulting_odometer numeric(14,2) NOT NULL CHECK(resulting_odometer>=0),
 prior_energy numeric(12,3),
 resulting_energy numeric(12,3) NOT NULL CHECK(resulting_energy>=0),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 provider_ref text,
 certificate_ref text,
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX vehicle_operational_event_history_idx
 ON sw_police.vehicle_operational_event(vehicle_asset_id,effective_tick DESC,vehicle_event_id DESC);

CREATE FUNCTION sw_police.guard_vehicle_operational_event_immutable()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
 RAISE EXCEPTION 'vehicle operational history is append-only';
END
$bp09$;
CREATE TRIGGER vehicle_operational_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.vehicle_operational_event
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_vehicle_operational_event_immutable();

CREATE FUNCTION sw_police.guard_vehicle_profile_update()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
 IF NEW.vehicle_asset_id<>OLD.vehicle_asset_id
 OR NEW.fleet_number<>OLD.fleet_number
 OR NEW.registration_mark<>OLD.registration_mark
 OR NEW.ownership_kind<>OLD.ownership_kind
 OR NEW.ownership_ref<>OLD.ownership_ref
 OR NEW.source_ref<>OLD.source_ref THEN
  RAISE EXCEPTION 'vehicle identity and ownership provenance are immutable; use a controlled transfer record';
 END IF;
 IF NEW.odometer_value<OLD.odometer_value THEN
  RAISE EXCEPTION 'vehicle odometer cannot decrease';
 END IF;
 RETURN NEW;
END
$bp09$;
CREATE TRIGGER vehicle_profile_update_guard
BEFORE UPDATE ON sw_police.vehicle_profile
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_vehicle_profile_update();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_VEHICLE_USAGE_RECORDED','Vehicle odometer and energy usage recorded'),
 ('POLICE_VEHICLE_ENERGY_ADDED','Vehicle refuel or recharge recorded'),
 ('POLICE_VEHICLE_ROADWORTHINESS_RECORDED','Vehicle roadworthiness assessment recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_vehicle_operation(
 p_vehicle_asset_id text,p_operation text,p_odometer numeric,p_energy numeric,
 p_provider_ref text,p_certificate_ref text,p_roadworthiness text,
 p_actor_ref text,p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_vehicle$
DECLARE
 v_tick bigint; v_vehicle sw_police.vehicle_profile%ROWTYPE;
 v_asset sw_police.resource_asset%ROWTYPE; v_event_type smallint; v_event_id bigint;
 v_prior sw_core.simulation_event%ROWTYPE; v_attributes jsonb;
 v_kind text; v_new_energy numeric(12,3); v_prior_energy numeric(12,3); v_new_odo numeric(14,2);
 v_new_roadworthiness text; v_reason text;
BEGIN
 IF length(btrim(coalesce(p_vehicle_asset_id,''))) NOT BETWEEN 1 AND 160
 OR p_operation IS NULL OR p_operation NOT IN ('usage','refuel','recharge','roadworthiness')
 OR p_odometer IS NULL OR p_odometer<0 OR p_energy IS NULL OR p_energy<0
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'vehicle operation requires valid readings, actor, authority, reason and provenance';
 END IF;
 IF p_operation='roadworthiness' AND
  (p_roadworthiness IS NULL OR p_roadworthiness NOT IN ('roadworthy','restricted','unroadworthy')
   OR length(btrim(coalesce(p_certificate_ref,''))) NOT BETWEEN 1 AND 240) THEN
  RAISE EXCEPTION 'roadworthiness assessment requires a valid state and certificate';
 END IF;
 IF p_operation IN ('refuel','recharge') AND
  length(btrim(coalesce(p_provider_ref,''))) NOT BETWEEN 1 AND 200 THEN
  RAISE EXCEPTION 'energy addition requires a provider reference';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:VEHICLE:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attributes:=jsonb_build_object('operation','bp09_vehicle_operation',
  'vehicle_asset_id',p_vehicle_asset_id,'operation_kind',p_operation,
  'odometer',p_odometer,'energy',p_energy,'provider_ref',p_provider_ref,
  'certificate_ref',p_certificate_ref,'roadworthiness',p_roadworthiness,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:VEHICLE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_asset' OR v_prior.subject_ref <> p_vehicle_asset_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'vehicle operation idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_vehicle FROM sw_police.vehicle_profile
 WHERE vehicle_asset_id=p_vehicle_asset_id FOR UPDATE;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=p_vehicle_asset_id FOR UPDATE;
 IF p_odometer<v_vehicle.odometer_value THEN
  RAISE EXCEPTION 'odometer reading cannot move backwards';
 END IF;
 IF p_energy>v_vehicle.energy_capacity THEN
  RAISE EXCEPTION 'energy reading exceeds vehicle capacity';
 END IF;
 IF p_operation IN ('usage','roadworthiness') AND p_energy>v_vehicle.energy_capacity THEN
  RAISE EXCEPTION 'invalid energy reading';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  CASE WHEN p_operation='roadworthiness' THEN 'resource.vehicle.roadworthiness'
       WHEN p_operation IN ('refuel','recharge') THEN 'resource.vehicle.energy'
       ELSE 'resource.vehicle.usage' END,
  'resource_asset',p_vehicle_asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit this vehicle operation';
 END IF;
 v_new_odo:=p_odometer;
 v_prior_energy:=v_vehicle.current_energy;
 v_new_energy:=v_vehicle.current_energy;
 v_new_roadworthiness:=v_vehicle.roadworthiness_state;
 IF p_operation='usage' THEN
  IF p_energy>v_vehicle.current_energy THEN RAISE EXCEPTION 'recorded remaining energy cannot exceed previously recorded energy without a refuel/recharge event'; END IF;
  v_new_energy:=p_energy;
  v_kind:='usage'; v_reason:='Vehicle usage and remaining energy recorded.';
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='POLICE_VEHICLE_USAGE_RECORDED';
 ELSIF p_operation IN ('refuel','recharge') THEN
  IF p_odometer<>v_vehicle.odometer_value THEN
   RAISE EXCEPTION 'energy addition must use the current odometer reading';
  END IF;
  IF p_energy<=0 OR v_vehicle.odometer_value<0 THEN
   RAISE EXCEPTION 'energy addition quantity must be positive';
  END IF;
  IF p_operation='refuel' AND v_vehicle.energy_kind='electric'
   OR p_operation='recharge' AND v_vehicle.energy_kind NOT IN ('electric','hybrid') THEN
   RAISE EXCEPTION 'energy operation does not match vehicle energy type';
  END IF;
  IF v_vehicle.current_energy+p_energy>v_vehicle.energy_capacity THEN
   RAISE EXCEPTION 'energy addition exceeds vehicle capacity';
  END IF;
  v_new_energy:=v_vehicle.current_energy+p_energy;
  v_kind:=CASE WHEN p_operation='refuel' THEN 'refuel' ELSE 'recharge' END;
  v_reason:='Vehicle fuel or charge addition recorded.';
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='POLICE_VEHICLE_ENERGY_ADDED';
 ELSE
  IF p_odometer<>v_vehicle.odometer_value OR p_energy<>v_vehicle.current_energy THEN
   RAISE EXCEPTION 'roadworthiness record cannot alter usage or energy';
  END IF;
  v_new_roadworthiness:=p_roadworthiness;
  v_kind:=CASE p_roadworthiness WHEN 'roadworthy' THEN 'roadworthiness_passed'
   WHEN 'restricted' THEN 'roadworthiness_restricted' ELSE 'roadworthiness_failed' END;
  v_reason:='Vehicle roadworthiness assessment recorded.';
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='POLICE_VEHICLE_ROADWORTHINESS_RECORDED';
 END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,p_vehicle_asset_id,
  p_source_ref,v_attributes,'BP09:VEHICLE:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.vehicle_profile SET odometer_value=v_new_odo,
  current_energy=v_new_energy,roadworthiness_state=v_new_roadworthiness WHERE vehicle_asset_id=p_vehicle_asset_id;
 INSERT INTO sw_police.vehicle_operational_event(
  vehicle_asset_id,event_kind,prior_odometer,resulting_odometer,prior_energy,
  resulting_energy,effective_tick,provider_ref,certificate_ref,actor_ref,decision_id,
  reason,source_ref,source_event_id)
 VALUES(p_vehicle_asset_id,v_kind,v_vehicle.odometer_value,v_new_odo,
  v_prior_energy,v_new_energy,v_tick,p_provider_ref,p_certificate_ref,p_actor_ref,
  p_decision_id,v_reason,p_source_ref,v_event_id);
 IF p_roadworthiness='unroadworthy' OR p_roadworthiness='restricted' THEN
  UPDATE sw_police.resource_asset SET serviceability_state='unserviceable'
  WHERE asset_id=p_vehicle_asset_id;
 END IF;
 RETURN v_event_id;
END
$bp09_vehicle$;

CREATE VIEW sw_police.vehicle_dispatch_readiness AS
SELECT v.vehicle_asset_id,v.fleet_number,v.registration_mark,v.vehicle_type,
 v.assigned_unit_id,v.home_base_ref,v.odometer_value,v.odometer_unit,
 v.energy_kind,v.energy_capacity,v.current_energy,v.minimum_dispatch_energy,
 v.roadworthiness_state,a.lifecycle_state,a.serviceability_state,
 CASE
  WHEN a.lifecycle_state IN ('lost','retired','disposed','maintenance','quarantined') THEN 'unavailable'
  WHEN a.serviceability_state<>'serviceable' THEN 'unavailable'
  WHEN v.roadworthiness_state='unroadworthy' OR v.roadworthiness_state='unknown' THEN 'unavailable'
  WHEN v.roadworthiness_state='restricted' THEN 'restricted'
  WHEN NOT EXISTS(SELECT 1 FROM sw_police.resource_asset_inspection i
    WHERE i.asset_id=v.vehicle_asset_id AND i.inspection_kind IN ('routine','safety','pre_use')
     AND i.outcome='passed' AND (i.next_due_tick IS NULL OR i.next_due_tick>s.world_tick)
     AND i.inspected_tick=(SELECT max(i2.inspected_tick) FROM sw_police.resource_asset_inspection i2
       WHERE i2.asset_id=v.vehicle_asset_id AND i2.inspection_kind IN ('routine','safety','pre_use')))
    THEN 'inspection_due'
  WHEN EXISTS(SELECT 1 FROM sw_police.resource_asset_defect d
    WHERE d.asset_id=v.vehicle_asset_id AND d.defect_state IN ('open','work_ordered')
      AND d.severity='safety_critical') THEN 'unavailable'
  WHEN v.current_energy<v.minimum_dispatch_energy THEN 'insufficient_energy'
  ELSE 'resource_eligible'
 END AS resource_readiness
FROM sw_police.vehicle_profile v
JOIN sw_police.resource_asset a ON a.asset_id=v.vehicle_asset_id
JOIN sw_runtime.state s ON s.singleton=1;

REVOKE ALL ON sw_police.vehicle_profile,sw_police.vehicle_operational_event,
 sw_police.vehicle_dispatch_readiness FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.vehicle_profile,sw_police.vehicle_operational_event,
 sw_police.vehicle_dispatch_readiness TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_vehicle_operation(
 text,text,numeric,numeric,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_vehicle_operation(
 text,text,numeric,numeric,text,text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON VIEW sw_police.vehicle_dispatch_readiness IS
 'Vehicle resource eligibility only. BP10/BP11 must additionally verify driver, crew, task class, reservation, access and operational availability. Energy threshold is surfaced for a policy-aware consumer; no dispatch is authorised by this view.';
COMMENT ON FUNCTION sw_police.record_vehicle_operation(
 text,text,numeric,numeric,text,text,text,text,text,text,text,text
) IS
 'Controlled append-only vehicle usage, energy addition or roadworthiness writer; BP30-authorised and BP37-timed.';

COMMIT;
