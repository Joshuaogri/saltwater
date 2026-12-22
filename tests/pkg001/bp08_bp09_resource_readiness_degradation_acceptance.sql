\set ON_ERROR_STOP on
-- BP08/BP09 cross-owner readiness degradation test.
-- Direct asset mutation is a disposable fixture only and is rolled back.
-- Gameplay changes must use the BP09 controlled resource lifecycle writers.
BEGIN;
DO $bp08_resource_degradation$
DECLARE
  v_model text;
  v_before record;
  v_after record;
  v_changed integer;
BEGIN
  SELECT * INTO STRICT v_before
  FROM sw_police.unit_resource_readiness
  WHERE unit_id='SWPS-UNIT-PATROL';

  IF v_before.resources_ready IS DISTINCT FROM true
     OR v_before.requirement_count<1
     OR v_before.satisfied_requirements<>v_before.requirement_count THEN
    RAISE EXCEPTION 'Patrol must begin with every required BP09 resource available in the opening baseline';
  END IF;

  SELECT req.resource_model_id
  INTO STRICT v_model
  FROM sw_police.unit_resource_requirement req
  WHERE req.unit_id='SWPS-UNIT-PATROL'
    AND req.required_for_dispatch
  ORDER BY req.resource_model_id
  LIMIT 1;

  UPDATE sw_police.resource_asset AS asset
  SET serviceability_state='unserviceable'
  FROM sw_police.resource_allocation AS allocation
  WHERE allocation.asset_id=asset.asset_id
    AND allocation.unit_id='SWPS-UNIT-PATROL'
    AND allocation.status='active'
    AND allocation.effective_to_tick IS NULL
    AND asset.resource_model_id=v_model
    AND asset.lifecycle_state='allocated';

  GET DIAGNOSTICS v_changed=ROW_COUNT;
  IF v_changed<1 THEN
    RAISE EXCEPTION 'fixture failed to degrade a required Patrol resource category';
  END IF;

  SELECT * INTO STRICT v_after
  FROM sw_police.unit_resource_readiness
  WHERE unit_id='SWPS-UNIT-PATROL';

  IF v_after.resources_ready IS DISTINCT FROM false
     OR v_after.satisfied_requirements>=v_after.requirement_count THEN
    RAISE EXCEPTION 'unserviceable required resources must degrade the BP09 unit resource readiness projection';
  END IF;

  IF (SELECT resources_ready FROM sw_police.unit_readiness
      WHERE unit_id='SWPS-UNIT-PATROL') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'BP08 canonical unit readiness must inherit BP09 resource degradation';
  END IF;
END
$bp08_resource_degradation$;
ROLLBACK;
SELECT 'BP08/BP09 resource degradation and dispatch-readiness acceptance passed' AS result;
