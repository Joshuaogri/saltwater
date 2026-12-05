-- BP10/BP09 integration: revalidate a reserved vehicle for mobile patrol
-- at field-activity start and arrival. Foot patrol and other activity types
-- remain governed by their own task requirements; no generic vehicle mandate.
-- BP09 owns the canonical readiness projection; BP10 owns field activity.
BEGIN;

CREATE FUNCTION sw_police.guard_mobile_patrol_vehicle_readiness()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10_mobile_patrol_readiness$
DECLARE
 v_effective_tick bigint;
 v_ready_vehicle_count integer;
BEGIN
 IF NEW.activity_type<>'mobile_patrol' THEN
  RETURN NEW;
 END IF;

 IF TG_OP='INSERT' THEN
  v_effective_tick:=NEW.started_tick;
 ELSIF NEW.status='on_scene' AND OLD.status IS DISTINCT FROM NEW.status THEN
  v_effective_tick:=NEW.arrived_tick;
 ELSE
  RETURN NEW;
 END IF;

 -- A mobile patrol must have a vehicle reserved to this deployment for the
 -- effective activity time, and at least one such vehicle must still be
 -- resource-eligible at this command boundary. The BP09 projection evaluates
 -- current world state; effective_tick is chronology, not a future forecast.
 SELECT count(*)::integer
 INTO v_ready_vehicle_count
 FROM sw_police.unit_deployment_resource r
 JOIN sw_police.vehicle_dispatch_readiness v
   ON v.vehicle_asset_id=r.asset_id
 WHERE r.deployment_id=NEW.deployment_id
   AND r.role_code IN ('primary_vehicle','support_vehicle')
   AND r.assigned_tick<=v_effective_tick
   AND (r.released_tick IS NULL OR r.released_tick>=v_effective_tick)
   AND v.resource_readiness='resource_eligible';

 IF v_ready_vehicle_count=0 THEN
  RAISE EXCEPTION
   'mobile patrol requires a deployment-reserved vehicle that is currently BP09 resource-eligible';
 END IF;
 RETURN NEW;
END
$bp10_mobile_patrol_readiness$;

CREATE TRIGGER field_activity_mobile_patrol_vehicle_start
BEFORE INSERT ON sw_police.field_activity
FOR EACH ROW
EXECUTE FUNCTION sw_police.guard_mobile_patrol_vehicle_readiness();

CREATE TRIGGER field_activity_mobile_patrol_vehicle_arrival
BEFORE UPDATE OF status ON sw_police.field_activity
FOR EACH ROW
EXECUTE FUNCTION sw_police.guard_mobile_patrol_vehicle_readiness();

REVOKE ALL ON FUNCTION sw_police.guard_mobile_patrol_vehicle_readiness()
 FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMENT ON FUNCTION sw_police.guard_mobile_patrol_vehicle_readiness()
 IS 'BP10 task-boundary guard: mobile_patrol requires at least one vehicle reserved to its BP08 deployment and currently resource-eligible in the BP09 canonical projection, checked at field-activity start and arrival. Does not impose vehicle requirements on foot patrol or other activity types, duplicate readiness policy, or authorise dispatch.';

COMMIT;
