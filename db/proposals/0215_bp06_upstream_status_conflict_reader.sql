-- PERS-027: read-only report of contradictory BP03/BP06/BP33 status sources.
-- Never repairs or overwrites source ledgers; NPC Director reviews the returned rows.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_people.population_state') IS NULL
     OR to_regclass('sw_police.personnel_service_engagement') IS NULL
     OR to_regclass('sw_police.personnel_service_event') IS NULL
     OR to_regclass('sw_police.personnel') IS NULL
     OR to_regclass('sw_hr.employment') IS NULL
     OR to_regclass('sw_hr.employment_event') IS NULL THEN
    RAISE EXCEPTION 'PERS-027 requires existing BP03, BP06 and BP33 status ledgers';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_police.personnel_upstream_status_conflicts()
RETURNS TABLE(
  conflict_code text,
  person_id integer,
  source_record_ref text,
  snapshot_status text,
  event_status text,
  detail text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_police,sw_hr
AS $conflicts$
  WITH latest_service AS (
    SELECT DISTINCT ON (se.appointment_id)
      se.appointment_id,se.personnel_id,se.new_state
    FROM sw_police.personnel_service_event se
    WHERE se.event_kind IN ('appointed','service_state_changed','appointment_rescinded','record_corrected')
      AND se.new_state IS NOT NULL
    ORDER BY se.appointment_id,se.service_event_id DESC
  ),
  service_conflicts AS (
    SELECT 'BP06_SNAPSHOT_EVENT_DISAGREEMENT'::text AS conflict_code,
      p.person_id,e.appointment_id::text AS source_record_ref,
      e.service_state AS snapshot_status,ls.new_state AS event_status,
      'BP06 engagement snapshot differs from its latest recorded service-state event'::text AS detail
    FROM sw_police.personnel_service_engagement e
    JOIN sw_police.personnel p ON p.personnel_id=e.personnel_id
    JOIN latest_service ls ON ls.appointment_id=e.appointment_id
    WHERE e.service_state IS DISTINCT FROM ls.new_state
  ),
  bp03_conflicts AS (
    SELECT 'BP03_BP06_POLICE_QUALIFICATION_DISAGREEMENT'::text,
      p.person_id,p.personnel_id::text,
      CASE WHEN ps.active_police_service THEN 'active_police_service' ELSE 'not_active_police_service' END,
      CASE WHEN EXISTS (
        SELECT 1 FROM sw_police.personnel_service_engagement e
        WHERE e.personnel_id=p.personnel_id AND e.is_primary
          AND e.personnel_category IN ('sworn_officer','civilian_employee','technical_professional','auxiliary')
          AND e.service_state IN ('probationary','active','leave','suspended','secondment_out','secondment_in','notice')
      ) THEN 'active_police_service' ELSE 'not_active_police_service' END,
      'BP03 population qualification differs from BP06 current primary service status'
    FROM sw_police.personnel p
    JOIN sw_people.population_state ps ON ps.person_id=p.person_id
    WHERE ps.active_police_service IS DISTINCT FROM EXISTS (
      SELECT 1 FROM sw_police.personnel_service_engagement e
      WHERE e.personnel_id=p.personnel_id AND e.is_primary
        AND e.personnel_category IN ('sworn_officer','civilian_employee','technical_professional','auxiliary')
        AND e.service_state IN ('probationary','active','leave','suspended','secondment_out','secondment_in','notice')
    )
  ),
  latest_employment AS (
    SELECT DISTINCT ON (ee.employment_id)
      ee.employment_id,ee.event_payload->>'employment_status' AS event_status
    FROM sw_hr.employment_event ee
    ORDER BY ee.employment_id,ee.effective_tick DESC,ee.recorded_tick DESC,ee.created_at DESC,ee.event_id DESC
  ),
  employment_conflicts AS (
    SELECT 'BP33_SNAPSHOT_EVENT_DISAGREEMENT'::text,
      e.person_id,e.employment_id,e.employment_status,le.event_status,
      'BP33 employment snapshot differs from its latest append-only employment event'::text
    FROM sw_hr.employment e
    JOIN latest_employment le ON le.employment_id=e.employment_id
    WHERE e.employment_status IS DISTINCT FROM le.event_status
  )
  SELECT * FROM service_conflicts
  UNION ALL SELECT * FROM bp03_conflicts
  UNION ALL SELECT * FROM employment_conflicts
  ORDER BY 2,1,3;
$conflicts$;

REVOKE ALL ON FUNCTION sw_police.personnel_upstream_status_conflicts()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.personnel_upstream_status_conflicts()
  TO sw_game_command,sw_game_readonly;

COMMIT;
