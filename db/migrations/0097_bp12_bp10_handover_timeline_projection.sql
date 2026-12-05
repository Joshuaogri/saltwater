-- BP12 read-only projection of accepted BP10 field-activity handovers.
-- Reuses the BP10 source event and ledger; creates no second incident event.
BEGIN;

CREATE OR REPLACE FUNCTION sw_incident.operational_timeline(p_incident_id integer)
RETURNS TABLE (
  event_id bigint,
  incident_id integer,
  event_code text,
  occurred_at timestamptz,
  world_tick bigint,
  source_ref text,
  attributes jsonb
)
LANGUAGE sql STABLE AS $bp12$
  SELECT se.event_id,se.subject_id,et.event_code,se.occurred_at,se.world_tick,
         se.source_ref,se.attributes
  FROM sw_core.simulation_event se
  JOIN sw_core.event_type et USING(event_type_id)
  WHERE se.subject_kind='incident' AND se.subject_id=p_incident_id
    AND et.event_code IN ('DISPATCH_ACKNOWLEDGED','UNIT_ARRIVED')

  UNION ALL

  SELECT se.event_id,i.incident_id,et.event_code,se.occurred_at,se.world_tick,
         se.source_ref,
         se.attributes || jsonb_build_object(
           'handover_id',h.handover_id,
           'field_activity_id',h.field_activity_id,
           'releasing_deployment_id',h.releasing_deployment_id,
           'receiving_deployment_id',h.receiving_deployment_id,
           'releasing_actor_ref',h.releasing_actor_ref,
           'accepting_actor_ref',h.accepting_actor_ref,
           'location_ref',h.location_ref,
           'reason',h.reason
         )
  FROM sw_police.field_activity_handover h
  JOIN sw_core.simulation_event se ON se.event_id=h.source_event_id
  JOIN sw_core.event_type et USING(event_type_id)
  JOIN sw_police.unit_deployment d
    ON d.deployment_id=h.receiving_deployment_id
   AND d.deployment_type='incident'
  JOIN sw_incident.incident i ON i.incident_ref=d.task_ref
  WHERE i.incident_id=p_incident_id
    AND et.event_code='FIELD_ACTIVITY_HANDED_OVER'
  ORDER BY world_tick,event_id
$bp12$;

COMMENT ON FUNCTION sw_incident.operational_timeline(integer) IS
  'BP12 incident chronology. Includes dispatch/arrival events and accepted BP10 field handovers linked through the receiving incident deployment task_ref. Reuses the original BP10 simulation event and handover ledger; does not create a duplicate incident event or copy the handover into BP12 storage.';

COMMIT;
