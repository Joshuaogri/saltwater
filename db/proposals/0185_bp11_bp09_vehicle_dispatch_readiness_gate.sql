-- BP11/BP09 integration: require the canonical BP09 fleet readiness projection
-- whenever a vehicle is reserved to an operational deployment.
-- The BP11 assignment command remains the owner of deployment authority and lifecycle.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.guard_deployment_vehicle_bp09_readiness()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp11_vehicle_readiness_gate$
DECLARE
 v_readiness text;
BEGIN
 -- Serialize with vehicle profile/asset operational updates before evaluating
 -- the canonical BP09 readiness projection.
 PERFORM 1 FROM sw_police.resource_asset
 WHERE asset_id=NEW.asset_id FOR SHARE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'deployment vehicle asset does not exist';
 END IF;
 PERFORM 1 FROM sw_police.vehicle_profile
 WHERE vehicle_asset_id=NEW.asset_id FOR SHARE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'deployment vehicle has no BP09 fleet profile';
 END IF;

 SELECT resource_readiness INTO v_readiness
 FROM sw_police.vehicle_dispatch_readiness
 WHERE vehicle_asset_id=NEW.asset_id;

 IF v_readiness IS DISTINCT FROM 'resource_eligible' THEN
  RAISE EXCEPTION 'BP09 vehicle dispatch readiness blocks deployment reservation: %',
   coalesce(v_readiness,'unknown');
 END IF;
 RETURN NEW;
END
$bp11_vehicle_readiness_gate$;

CREATE TRIGGER unit_deployment_vehicle_bp09_readiness
BEFORE INSERT ON sw_police.unit_deployment_resource
FOR EACH ROW
EXECUTE FUNCTION sw_police.guard_deployment_vehicle_bp09_readiness();

REVOKE ALL ON FUNCTION sw_police.guard_deployment_vehicle_bp09_readiness()
 FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMENT ON FUNCTION sw_police.guard_deployment_vehicle_bp09_readiness()
 IS 'BP11 reservation-boundary guard: requires the canonical BP09 vehicle_dispatch_readiness projection to be resource_eligible before a deployment vehicle reservation can be inserted. Does not duplicate fleet policy or grant deployment authority.';

COMMIT;
