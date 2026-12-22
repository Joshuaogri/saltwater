-- BP08/BP12: case-support deployments linked to an incident remain in handover accountability.
-- BP12 owns the handover; BP15 owns the case; BP08 owns the deployment.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.reconcile_deployments_for_incident_handover()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_incident,sw_core
AS $bp08$
DECLARE v_incident_ref text;
BEGIN
 SELECT incident_ref INTO STRICT v_incident_ref
 FROM sw_incident.incident WHERE incident_id=NEW.incident_id;

 INSERT INTO sw_police.unit_deployment_command_handover(
  deployment_id,command_handover_id,incident_id,handover_ref,unit_id,
  deployment_status,effective_tick,outgoing_commander_ref,incoming_commander_ref,
  assigned_crew_count,source_event_id
 )
 SELECT d.deployment_id,NEW.command_handover_id,NEW.incident_id,NEW.handover_ref,
  d.unit_id,d.status,NEW.effective_world_tick,NEW.outgoing_commander_ref,
  NEW.incoming_commander_ref,
  (SELECT count(*)::integer FROM sw_police.unit_deployment_member dm
   WHERE dm.deployment_id=d.deployment_id
    AND dm.assigned_tick<=NEW.effective_world_tick
    AND (dm.released_tick IS NULL OR dm.released_tick>=NEW.effective_world_tick)),
  NEW.source_event_id
 FROM sw_police.unit_deployment d
 WHERE d.status IN ('issued','acknowledged','mobilising','active','paused')
  AND d.start_tick<=NEW.effective_world_tick
  AND (d.actual_end_tick IS NULL OR d.actual_end_tick>=NEW.effective_world_tick)
  AND (
    (d.deployment_type='incident' AND d.task_ref=v_incident_ref)
    OR
    (d.deployment_type='case_support' AND EXISTS(
      SELECT 1 FROM sw_police.case_record c
      WHERE c.case_id=d.task_ref
        AND v_incident_ref=ANY(c.incident_refs)
        AND c.case_state IN ('ALLOCATED','ACTIVE')
        AND c.owner_ref IS NOT NULL
    ))
  )
 ON CONFLICT(deployment_id,command_handover_id) DO NOTHING;

 RETURN NEW;
END
$bp08$;

COMMENT ON FUNCTION sw_police.reconcile_deployments_for_incident_handover() IS
 'Captures active BP08 incident deployments and active BP08 case-support deployments linked through BP15 incident_refs when BP12 records a command handover.';

COMMIT;
