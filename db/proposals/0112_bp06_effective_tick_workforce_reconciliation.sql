-- BP06-owned read-only workforce reconciliation across BP06, BP08 and BP33.
-- Reconstructs each source as of an explicit effective tick and returns one row per
-- canonical BP03 person plus a distinct-person summary. It never adds overlapping
-- source counts into a fabricated workforce total and never uses BP10 roll-call.
BEGIN;

DO $bp06_preflight$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_police.personnel') IS NULL
     OR to_regclass('sw_police.personnel_service_engagement') IS NULL
     OR to_regclass('sw_police.personnel_service_event') IS NULL
     OR to_regclass('sw_police.unit_membership') IS NULL
     OR to_regclass('sw_hr.employment') IS NULL
     OR to_regclass('sw_hr.employment_event') IS NULL THEN
    RAISE EXCEPTION 'BP06 workforce reader requires canonical BP03 identity and existing BP06/BP08/BP33 source ledgers';
  END IF;
END
$bp06_preflight$;

CREATE FUNCTION sw_police.workforce_person_sources_at_tick(p_tick bigint)
RETURNS TABLE(
  person_id integer,
  service_state text,
  personnel_category text,
  is_serving_police boolean,
  is_assigned_unit_member boolean,
  is_bp33_employed boolean,
  active_unit_membership_count integer,
  active_bp33_employment_episode_count integer
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_hr
AS $bp06_workforce_people$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP06 workforce reconciliation requires an explicit non-negative effective tick';
  END IF;

  RETURN QUERY
  WITH latest_service_state AS (
    SELECT DISTINCT ON (se.appointment_id)
      se.appointment_id,se.personnel_id,se.new_state AS service_state,
      se.effective_tick,se.service_event_id
    FROM sw_police.personnel_service_event se
    WHERE se.effective_tick<=p_tick
      AND se.new_state IN
        ('pending_start','probationary','active','leave','suspended','secondment_out',
         'secondment_in','notice','separated','retired','deceased','rescinded')
    ORDER BY se.appointment_id,se.effective_tick DESC,se.service_event_id DESC
  ),
  latest_category_before AS (
    SELECT DISTINCT ON (se.appointment_id)
      se.appointment_id,se.new_state AS personnel_category
    FROM sw_police.personnel_service_event se
    WHERE se.event_kind='category_changed' AND se.effective_tick<=p_tick
    ORDER BY se.appointment_id,se.effective_tick DESC,se.service_event_id DESC
  ),
  earliest_category_after AS (
    SELECT DISTINCT ON (se.appointment_id)
      se.appointment_id,se.prior_state AS personnel_category
    FROM sw_police.personnel_service_event se
    WHERE se.event_kind='category_changed' AND se.effective_tick>p_tick
    ORDER BY se.appointment_id,se.effective_tick,se.service_event_id
  ),
  service_at_tick AS (
    SELECT DISTINCT ON (p.person_id)
      p.person_id,ls.service_state,
      coalesce(cb.personnel_category,ca.personnel_category,e.personnel_category) AS personnel_category
    FROM sw_police.personnel_service_engagement e
    JOIN sw_police.personnel p ON p.personnel_id=e.personnel_id
    JOIN latest_service_state ls ON ls.appointment_id=e.appointment_id
    LEFT JOIN latest_category_before cb ON cb.appointment_id=e.appointment_id
    LEFT JOIN earliest_category_after ca ON ca.appointment_id=e.appointment_id
    WHERE e.is_primary
      AND e.effective_from_tick<=p_tick
      AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_tick)
    ORDER BY p.person_id,e.effective_from_tick DESC,ls.effective_tick DESC,ls.service_event_id DESC
  ),
  serving AS (
    SELECT s.person_id,s.service_state,s.personnel_category
    FROM service_at_tick s
    WHERE s.service_state IN
      ('probationary','active','leave','suspended','secondment_out','secondment_in','notice')
      AND s.personnel_category IN
        ('sworn_officer','civilian_employee','technical_professional','auxiliary')
  ),
  unit_members AS (
    SELECT p.person_id,count(DISTINCT um.membership_id)::integer AS membership_count
    FROM sw_police.unit_membership um
    JOIN sw_police.personnel p ON p.personnel_id=um.personnel_id
    WHERE um.effective_from_tick<=p_tick
      AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=p_tick)
      AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=p_tick)
    GROUP BY p.person_id
  ),
  latest_employment_state AS (
    SELECT DISTINCT ON (ee.employment_id)
      ee.employment_id,ee.event_payload->>'employment_status' AS employment_status
    FROM sw_hr.employment_event ee
    WHERE ee.effective_tick<=p_tick
    ORDER BY ee.employment_id,ee.effective_tick DESC,ee.created_at DESC,ee.event_id DESC
  ),
  active_employment AS (
    SELECT e.person_id,count(DISTINCT e.employment_id)::integer AS episode_count
    FROM sw_hr.employment e
    JOIN latest_employment_state le ON le.employment_id=e.employment_id
    WHERE le.employment_status='active'
    GROUP BY e.person_id
  ),
  person_union AS (
    SELECT s.person_id FROM serving s
    UNION
    SELECT u.person_id FROM unit_members u
    UNION
    SELECT e.person_id FROM active_employment e
  )
  SELECT
    pu.person_id,
    sat.service_state,
    sat.personnel_category,
    (sv.person_id IS NOT NULL),
    (um.person_id IS NOT NULL),
    (ae.person_id IS NOT NULL),
    coalesce(um.membership_count,0),
    coalesce(ae.episode_count,0)
  FROM person_union pu
  LEFT JOIN service_at_tick sat ON sat.person_id=pu.person_id
  LEFT JOIN serving sv ON sv.person_id=pu.person_id
  LEFT JOIN unit_members um ON um.person_id=pu.person_id
  LEFT JOIN active_employment ae ON ae.person_id=pu.person_id
  ORDER BY pu.person_id;
END
$bp06_workforce_people$;

CREATE FUNCTION sw_police.workforce_reconciliation_at_tick(p_tick bigint)
RETURNS TABLE(
  as_of_tick bigint,
  serving_police_people bigint,
  assigned_unit_members bigint,
  bp33_employed_people bigint,
  non_police_bp33_employed_people bigint,
  police_and_unit_overlap bigint,
  police_and_employment_overlap bigint,
  unit_and_employment_overlap bigint,
  all_three_overlap bigint,
  unique_people_union bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp06_workforce_summary$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP06 workforce summary requires an explicit non-negative effective tick';
  END IF;
  RETURN QUERY
  SELECT p_tick,
    count(*) FILTER(WHERE r.is_serving_police),
    count(*) FILTER(WHERE r.is_assigned_unit_member),
    count(*) FILTER(WHERE r.is_bp33_employed),
    count(*) FILTER(WHERE r.is_bp33_employed AND NOT r.is_serving_police),
    count(*) FILTER(WHERE r.is_serving_police AND r.is_assigned_unit_member),
    count(*) FILTER(WHERE r.is_serving_police AND r.is_bp33_employed),
    count(*) FILTER(WHERE r.is_assigned_unit_member AND r.is_bp33_employed),
    count(*) FILTER(WHERE r.is_serving_police AND r.is_assigned_unit_member AND r.is_bp33_employed),
    count(*)
  FROM sw_police.workforce_person_sources_at_tick(p_tick) r;
END
$bp06_workforce_summary$;

REVOKE ALL ON FUNCTION sw_police.workforce_person_sources_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.workforce_reconciliation_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.workforce_person_sources_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.workforce_reconciliation_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;

COMMIT;
