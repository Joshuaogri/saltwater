-- BP04-39: expose provider disruption impacts on dependent facilities/services.
-- Read-only derived projection: it never fabricates provider or consumer events,
-- mutates facility state, or writes to production by itself.
BEGIN;

CREATE VIEW sw_property.facility_service_dependency_impact AS
SELECT
  f.facility_id,
  f.property_id,
  f.facility_type,
  consumer.service_id AS affected_service_id,
  consumer.service_type AS affected_service_type,
  d.dependency_id,
  d.dependency_type,
  d.provider_organisation_id,
  d.provider_service_ref,
  d.dependency_status AS declared_dependency_status,
  d.effective_from_tick AS dependency_effective_from_tick,
  d.effective_to_tick AS dependency_effective_to_tick,
  provider_event.event_id AS provider_event_id,
  provider_event.event_type AS provider_event_type,
  provider_event.effective_tick AS provider_event_effective_tick,
  provider_event.recorded_tick AS provider_event_recorded_tick,
  provider_event.source_ref AS provider_event_source_ref,
  provider_event.event_payload->>'reason' AS provider_event_reason,
  CASE
    WHEN d.effective_to_tick IS NOT NULL THEN 'inactive'
    WHEN d.dependency_status='interrupted' THEN 'disrupted'
    WHEN d.dependency_status='degraded' THEN 'degraded'
    WHEN d.dependency_status='unknown' THEN 'unknown'
    WHEN provider_event.event_id IS NULL THEN 'no_observed_provider_event'
    WHEN provider_event.event_type IN ('service_suspended','service_withdrawn')
      OR provider_event.event_payload->>'availability_status'='unavailable'
      THEN 'disrupted'
    WHEN provider_event.event_type='service_disrupted'
      AND provider_event.event_payload->>'availability_status'='limited'
      THEN 'degraded'
    WHEN provider_event.event_type='availability_changed'
      AND provider_event.event_payload->>'availability_status'='limited'
      THEN 'degraded'
    WHEN provider_event.event_type='service_restored'
      OR provider_event.event_payload->>'availability_status'='available'
      THEN 'restored'
    ELSE 'no_observed_provider_impact'
  END AS dependency_impact_status,
  CASE
    WHEN d.effective_to_tick IS NOT NULL THEN 'dependency_ended'
    WHEN d.dependency_status IN ('interrupted','degraded','unknown')
      THEN 'dependency_register'
    WHEN provider_event.event_id IS NOT NULL THEN 'provider_service_event'
    ELSE 'no_observation'
  END AS impact_evidence_source
FROM sw_property.facility_dependency AS d
JOIN sw_property.facility AS f ON f.facility_id=d.facility_id
JOIN sw_property.facility_service AS consumer ON consumer.facility_id=f.facility_id
LEFT JOIN LATERAL (
  SELECT e.*
  FROM sw_property.facility_service_event AS e
  WHERE d.provider_service_ref IS NOT NULL
    AND e.service_id=d.provider_service_ref
    AND e.event_type IN (
      'service_activated','service_suspended','service_disrupted',
      'service_restored','service_withdrawn','availability_changed'
    )
    AND e.effective_tick>=d.effective_from_tick
    AND (d.effective_to_tick IS NULL OR e.effective_tick<d.effective_to_tick)
  ORDER BY e.effective_tick DESC,e.recorded_tick DESC,e.created_at DESC,e.event_id DESC
  LIMIT 1
) AS provider_event ON TRUE;

COMMENT ON VIEW sw_property.facility_service_dependency_impact IS
  'Read-only causal projection from provider-service events to dependent facility services. Reports impact and source event without mutating consumer state or inventing a consumer event. A provider_service_ref must identify the provider facility_service.service_id for event-derived propagation.';

COMMIT;
