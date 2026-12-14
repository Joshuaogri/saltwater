-- BP11 revalidates reserved vehicle readiness at the operational dispatch boundary.
-- BP09 remains the sole owner of vehicle readiness policy; BP11 owns deployment lifecycle.
-- Deployments without a reserved vehicle remain eligible for foot/non-vehicle response.
BEGIN;

CREATE FUNCTION sw_police.guard_deployment_vehicle_readiness_at_dispatch()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp11_dispatch_vehicle_readiness$
DECLARE
 v_reserved_vehicle_count integer;
 v_ready_vehicle_count integer;
BEGIN
 IF NEW.event_kind NOT IN ('mobilising','started') THEN
  RETURN NEW;
 END IF;

 -- A deployment with no reserved vehicle may proceed using a non-vehicle mode.
 -- If vehicles are reserved, at least one must still be active for this
 -- deployment and eligible in BP09's canonical current-readiness projection.
 SELECT count(*)::integer,
        count(*) FILTER (WHERE v.resource_readiness='resource_eligible')::integer
 INTO v_reserved_vehicle_count,v_ready_vehicle_count
 FROM sw_police.unit_deployment_resource r
 LEFT JOIN sw_police.vehicle_dispatch_readiness v
   ON v.vehicle_asset_id=r.asset_id
 WHERE r.deployment_id=NEW.deployment_id
   AND r.role_code IN ('primary_vehicle','support_vehicle')
   AND r.assigned_tick<=NEW.effective_tick
   AND (r.released_tick IS NULL OR r.released_tick>=NEW.effective_tick);

 IF v_reserved_vehicle_count>0 AND v_ready_vehicle_count=0 THEN
  RAISE EXCEPTION
   'deployment cannot mobilise: no reserved vehicle is currently BP09 resource-eligible';
 END IF;
 RETURN NEW;
END
$bp11_dispatch_vehicle_readiness$;

CREATE TRIGGER unit_deployment_vehicle_readiness_at_dispatch
BEFORE INSERT ON sw_police.unit_deployment_event
FOR EACH ROW
EXECUTE FUNCTION sw_police.guard_deployment_vehicle_readiness_at_dispatch();

REVOKE ALL ON FUNCTION sw_police.guard_deployment_vehicle_readiness_at_dispatch()
 FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMENT ON FUNCTION sw_police.guard_deployment_vehicle_readiness_at_dispatch()
 IS 'BP11 dispatch-boundary revalidation for mobilising/started deployment events. When vehicles are reserved, at least one active deployment vehicle must be resource_eligible in BP09 vehicle_dispatch_readiness at the event tick. Deployments with no reserved vehicle remain eligible for foot/non-vehicle response. Does not duplicate readiness policy, create resource assignments, or grant dispatch authority.';

COMMIT;
