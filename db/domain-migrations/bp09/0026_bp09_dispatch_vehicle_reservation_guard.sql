-- BP09 remains authoritative for vehicle serviceability and dispatch readiness.
-- BP08 owns the deployment-to-asset reservation row; this trigger enforces BP09's
-- canonical readiness projection at the reservation boundary.
BEGIN;
SET LOCAL ROLE sw_police_owner;

DO $preflight$
BEGIN
 IF to_regclass('sw_police.unit_deployment_resource') IS NULL THEN
  RAISE EXCEPTION 'BP09 0026 requires BP08 0017 unit_deployment_resource';
 END IF;
 IF to_regclass('sw_police.resource_vehicle_readiness') IS NULL THEN
  RAISE EXCEPTION 'BP09 vehicle readiness projection is missing';
 END IF;
 IF (SELECT COALESCE(max(version),0) FROM sw_police.bp08_schema_migration)<17 THEN
  RAISE EXCEPTION 'BP09 0026 requires BP08 migration 0017';
 END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_police.guard_deployment_vehicle_bp09_readiness()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_vehicle_guard$
DECLARE
 v_ready boolean;
BEGIN
 SELECT vehicle_resource_ready INTO v_ready
 FROM sw_police.resource_vehicle_readiness
 WHERE asset_id=NEW.asset_id;

 IF v_ready IS DISTINCT FROM TRUE THEN
  RAISE EXCEPTION 'BP09 vehicle readiness blocks deployment reservation: %',
   coalesce(v_ready::text,'unknown');
 END IF;
 RETURN NEW;
END
$bp09_vehicle_guard$;

DROP TRIGGER IF EXISTS unit_deployment_vehicle_bp09_readiness
 ON sw_police.unit_deployment_resource;
CREATE TRIGGER unit_deployment_vehicle_bp09_readiness
BEFORE INSERT OR UPDATE OF asset_id
ON sw_police.unit_deployment_resource
FOR EACH ROW
EXECUTE FUNCTION sw_police.guard_deployment_vehicle_bp09_readiness();

REVOKE ALL ON FUNCTION sw_police.guard_deployment_vehicle_bp09_readiness()
 FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMENT ON FUNCTION sw_police.guard_deployment_vehicle_bp09_readiness()
 IS 'BP09 reservation guard: requires the canonical resource_vehicle_readiness projection to report vehicle_resource_ready=true before a vehicle is attached to a deployment.';

COMMIT;
