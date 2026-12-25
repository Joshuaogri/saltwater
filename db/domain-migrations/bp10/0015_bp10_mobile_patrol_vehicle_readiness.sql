-- BP10/BP09 integration: revalidate a ready unit-assigned vehicle for mobile patrol
-- at field-activity start and arrival. BP09 owns the canonical vehicle
-- readiness projection; BP08 owns the authoritative unit deployment.
BEGIN;

CREATE FUNCTION sw_police.guard_mobile_patrol_vehicle_readiness()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10_mobile_patrol_readiness$
DECLARE
 v_ready_vehicle_count integer;
BEGIN
 IF NEW.activity_type<>'mobile_patrol' THEN
  RETURN NEW;
 END IF;

 IF TG_OP='INSERT' THEN
  NULL;
 ELSIF NEW.status='on_scene' AND OLD.status IS DISTINCT FROM NEW.status THEN
  NULL;
 ELSE
  RETURN NEW;
 END IF;

 IF NEW.deployment_id IS NULL THEN
  RAISE EXCEPTION 'mobile patrol requires an authoritative BP08 unit deployment';
 END IF;

 -- BP09's resource_vehicle_readiness projection is the current authority for
 -- active unit-pool allocation, roadworthiness, energy, insurance, permits,
 -- calibration, recalls, defects, custody and outstanding work orders.
 SELECT count(*)::integer
 INTO v_ready_vehicle_count
 FROM sw_police.unit_deployment d
 JOIN sw_police.resource_vehicle_readiness v
   ON v.assigned_unit_id=d.unit_id
 WHERE d.deployment_id=NEW.deployment_id
   AND v.vehicle_resource_ready IS TRUE;

 IF v_ready_vehicle_count=0 THEN
  RAISE EXCEPTION
   'mobile patrol requires at least one BP09-ready vehicle allocated to its deployed unit';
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
 IS 'BP10 task-boundary guard: mobile_patrol requires a current BP09-ready vehicle allocated to its authoritative BP08 deployed unit, checked at field-activity start and arrival. Does not impose vehicle requirements on foot patrol or other activity types, duplicate readiness policy, or authorise dispatch.';

COMMIT;
