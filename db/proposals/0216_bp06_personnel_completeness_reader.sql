-- PERS-030: read-only personnel dossier completeness diagnostics.
-- Reports missing/inconsistent identity, appointment, provenance, date and service-number references.
-- It never fills gaps or repairs authoritative BP03/BP06 records.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_police.personnel') IS NULL
     OR to_regclass('sw_police.personnel_service_engagement') IS NULL
     OR to_regclass('sw_police.personnel_service_event') IS NULL
     OR to_regclass('sw_police.service_number_history') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regclass('sw_core.event_type') IS NULL THEN
    RAISE EXCEPTION 'PERS-030 requires canonical BP03 identity and BP06 personnel/service history';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_police.personnel_completeness_at_tick(p_tick bigint)
RETURNS TABLE(
  issue_code text,
  personnel_id uuid,
  person_id integer,
  appointment_id uuid,
  source_ref text,
  detail text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_core
AS $completeness$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP06 personnel completeness report requires an explicit non-negative effective tick';
  END IF;

  RETURN QUERY
  WITH dossier AS (
    SELECT p.personnel_id,p.person_id,p.service_number,p.appointment_tick,
           p.appointment_source,p.appointment_event_id,
           canonical.person_id AS canonical_person_id,
           appointment_event.event_id AS personnel_event_id,
           appointment_event.subject_kind AS personnel_event_subject_kind,
           appointment_event.subject_id AS personnel_event_subject_id,
           appointment_event.world_tick AS personnel_event_tick,
           appointment_event.source_ref AS personnel_event_source_ref,
           appointment_type.event_code AS personnel_event_code
    FROM sw_police.personnel p
    LEFT JOIN sw_people.person canonical ON canonical.person_id=p.person_id
    LEFT JOIN sw_core.simulation_event appointment_event
      ON appointment_event.event_id=p.appointment_event_id
    LEFT JOIN sw_core.event_type appointment_type
      ON appointment_type.event_type_id=appointment_event.event_type_id
    WHERE p.appointment_tick<=p_tick
  ),
  engagement AS (
    SELECT d.*,e.appointment_id,e.appointment_source AS engagement_appointment_source,
           e.source_ref AS engagement_source_ref,e.effective_from_tick,
           e.appointment_event_id AS engagement_appointment_event_id
    FROM dossier d
    LEFT JOIN sw_police.personnel_service_engagement e
      ON e.personnel_id=d.personnel_id
     AND e.is_primary
     AND e.effective_from_tick<=p_tick
  ),
  issues AS (
    SELECT 'BP06_CANONICAL_PERSON_REFERENCE_MISSING'::text AS issue_code,
           d.personnel_id AS personnel_id,d.person_id AS person_id,
           NULL::uuid AS appointment_id,d.appointment_source AS source_ref,
           'Personnel dossier does not resolve to its canonical BP03 person'::text AS detail
    FROM dossier d WHERE d.canonical_person_id IS NULL

    UNION ALL
    SELECT 'BP06_PERSONNEL_APPOINTMENT_PROVENANCE_MISSING',
           d.personnel_id,d.person_id,NULL::uuid,d.appointment_source,
           'Personnel appointment source reference is blank'
    FROM dossier d WHERE nullif(btrim(d.appointment_source),'') IS NULL

    UNION ALL
    SELECT 'BP06_PERSONNEL_APPOINTMENT_EVENT_INVALID',
           d.personnel_id,d.person_id,NULL::uuid,d.personnel_event_source_ref,
           'Appointment event is missing or does not match the canonical person, appointment tick or required event type'
    FROM dossier d
    WHERE d.personnel_event_id IS NULL
       OR d.personnel_event_subject_kind IS DISTINCT FROM 'person'
       OR d.personnel_event_subject_id IS DISTINCT FROM d.person_id
       OR d.personnel_event_tick IS DISTINCT FROM d.appointment_tick
       OR d.personnel_event_code IS DISTINCT FROM 'PERSONNEL_APPOINTED'
       OR nullif(btrim(d.personnel_event_source_ref),'') IS NULL

    UNION ALL
    SELECT 'BP06_PRIMARY_SERVICE_ENGAGEMENT_MISSING',
           d.personnel_id,d.person_id,NULL::uuid,d.appointment_source,
           'No primary service engagement exists by the requested effective tick'
    FROM dossier d
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_police.personnel_service_engagement e
      WHERE e.personnel_id=d.personnel_id AND e.is_primary
        AND e.effective_from_tick<=p_tick
    )

    UNION ALL
    SELECT 'BP06_ENGAGEMENT_PROVENANCE_MISSING',
           e.personnel_id,e.person_id,e.appointment_id,e.engagement_source_ref,
           'Primary service engagement has a blank appointment-source or source reference'
    FROM engagement e
    WHERE e.appointment_id IS NOT NULL
      AND (nullif(btrim(e.engagement_appointment_source),'') IS NULL
        OR nullif(btrim(e.engagement_source_ref),'') IS NULL)

    UNION ALL
    SELECT 'BP06_ENGAGEMENT_EFFECTIVE_DATE_MISMATCH',
           e.personnel_id,e.person_id,e.appointment_id,e.engagement_source_ref,
           'Service engagement effective start differs from its appointment event tick'
    FROM engagement e
    LEFT JOIN sw_core.simulation_event event
      ON event.event_id=e.engagement_appointment_event_id
    WHERE e.appointment_id IS NOT NULL
      AND (event.event_id IS NULL OR event.world_tick IS DISTINCT FROM e.effective_from_tick)

    UNION ALL
    SELECT 'BP06_ENGAGEMENT_APPOINTMENT_EVENT_INVALID',
           e.personnel_id,e.person_id,e.appointment_id,e.engagement_source_ref,
           'Service engagement appointment event does not match its immutable appointed service event'
    FROM engagement e
    WHERE e.appointment_id IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.personnel_service_event se
        WHERE se.appointment_id=e.appointment_id
          AND se.event_kind='appointed'
          AND se.event_id=e.engagement_appointment_event_id
          AND nullif(btrim(se.actor_ref),'') IS NOT NULL
          AND nullif(btrim(se.source_ref),'') IS NOT NULL
          AND nullif(btrim(se.reason),'') IS NOT NULL
      )

    UNION ALL
    SELECT 'BP06_SERVICE_EVENT_PROVENANCE_MISSING',
           e.personnel_id,e.person_id,e.appointment_id,se.source_ref,
           'A service-history event has blank actor, source or reason provenance'
    FROM engagement e
    JOIN sw_police.personnel_service_event se ON se.appointment_id=e.appointment_id
    WHERE e.appointment_id IS NOT NULL
      AND (nullif(btrim(se.actor_ref),'') IS NULL
        OR nullif(btrim(se.source_ref),'') IS NULL
        OR nullif(btrim(se.reason),'') IS NULL
        OR se.effective_tick<e.effective_from_tick)

    UNION ALL
    SELECT 'BP06_SERVICE_NUMBER_HISTORY_MISSING',
           d.personnel_id,d.person_id,NULL::uuid,d.service_number,
           'No service-number history exists for the personnel dossier'
    FROM dossier d
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_police.service_number_history h
      WHERE h.personnel_id=d.personnel_id
    )

    UNION ALL
    SELECT 'BP06_SERVICE_NUMBER_HISTORY_MISMATCH',
           d.personnel_id,d.person_id,NULL::uuid,d.service_number,
           'Latest service-number history value differs from the current personnel service number'
    FROM dossier d
    WHERE EXISTS (
      SELECT 1 FROM sw_police.service_number_history h
      WHERE h.personnel_id=d.personnel_id
    )
    AND d.service_number IS DISTINCT FROM (
      SELECT h.service_number FROM sw_police.service_number_history h
      WHERE h.personnel_id=d.personnel_id
      ORDER BY h.service_number_event_id DESC LIMIT 1
    )
  )
  SELECT i.issue_code,i.personnel_id,i.person_id,i.appointment_id,i.source_ref,i.detail
  FROM issues i
  ORDER BY i.person_id,i.personnel_id,i.appointment_id,i.issue_code;
END
$completeness$;

COMMENT ON FUNCTION sw_police.personnel_completeness_at_tick(bigint) IS
  'Read-only PERS-030 report of missing or inconsistent BP03 identity, BP06 appointment provenance, effective dates, immutable service-event references and service-number history. It reports issues without repairing records.';

REVOKE ALL ON FUNCTION sw_police.personnel_completeness_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.personnel_completeness_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;

COMMIT;
