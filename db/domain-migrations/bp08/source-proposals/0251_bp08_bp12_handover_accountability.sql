-- BP08/BP12 bridge: preserve active deployment accountability when incident command changes.
-- BP12 remains authoritative for the handover; BP08 records which active deployments
-- were in scope at the handover tick without changing BP05 organisational command.
BEGIN;

CREATE TABLE sw_police.unit_deployment_command_handover (
 deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
 command_handover_id bigint NOT NULL, -- BP12 append-only row is the trigger's source; avoid blocking its guarded TRUNCATE test.
 incident_id integer NOT NULL REFERENCES sw_incident.incident(incident_id),
 handover_ref text NOT NULL,
 unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
 deployment_status text NOT NULL CHECK(deployment_status IN
  ('issued','acknowledged','mobilising','active','paused')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 outgoing_commander_ref text NOT NULL,
 incoming_commander_ref text NOT NULL,
 assigned_crew_count integer NOT NULL CHECK(assigned_crew_count>=0),
 source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(deployment_id,command_handover_id)
);
CREATE INDEX unit_deployment_handover_history_idx
 ON sw_police.unit_deployment_command_handover(deployment_id,effective_tick,command_handover_id);

CREATE FUNCTION sw_police.reject_deployment_handover_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP08 deployment handover reconciliation is append-only'; END
$guard$;
CREATE TRIGGER unit_deployment_handover_append_only
 BEFORE UPDATE OR DELETE ON sw_police.unit_deployment_command_handover
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_deployment_handover_mutation();

CREATE FUNCTION sw_police.reconcile_deployments_for_incident_handover()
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
 WHERE d.deployment_type='incident' AND d.task_ref=v_incident_ref
  AND d.status IN ('issued','acknowledged','mobilising','active','paused')
  AND d.start_tick<=NEW.effective_world_tick
  AND (d.actual_end_tick IS NULL OR d.actual_end_tick>=NEW.effective_world_tick)
 ON CONFLICT(deployment_id,command_handover_id) DO NOTHING;
 RETURN NEW;
END
$bp08$;

CREATE TRIGGER bp08_reconcile_incident_deployments_after_command_handover
 AFTER INSERT ON sw_incident.command_handover
 FOR EACH ROW EXECUTE FUNCTION sw_police.reconcile_deployments_for_incident_handover();

CREATE FUNCTION sw_police.incident_deployment_handover_history(p_deployment_id uuid)
RETURNS TABLE(
 deployment_id uuid,command_handover_id bigint,incident_id integer,handover_ref text,
 unit_id text,deployment_status text,effective_tick bigint,
 outgoing_commander_ref text,incoming_commander_ref text,
 assigned_crew_count integer,source_event_id bigint
)
LANGUAGE sql STABLE
SET search_path=pg_catalog,sw_police
AS $bp08$
 SELECT h.deployment_id,h.command_handover_id,h.incident_id,h.handover_ref,
  h.unit_id,h.deployment_status,h.effective_tick,h.outgoing_commander_ref,
  h.incoming_commander_ref,h.assigned_crew_count,h.source_event_id
 FROM sw_police.unit_deployment_command_handover h
 WHERE h.deployment_id=p_deployment_id
 ORDER BY h.effective_tick,h.command_handover_id
$bp08$;

REVOKE ALL ON sw_police.unit_deployment_command_handover FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_deployment_command_handover TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.incident_deployment_handover_history(uuid)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.incident_deployment_handover_history(uuid)
 TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.unit_deployment_command_handover IS
 'BP08 append-only snapshot of active incident deployments and assigned crew when BP12 records an accepted incident-command handover. Does not alter BP05 organisational command or BP12 handover ownership.';
COMMIT;
