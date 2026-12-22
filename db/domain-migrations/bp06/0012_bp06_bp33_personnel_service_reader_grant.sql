-- BP06-owned temporal personnel-service reader for BP07 and BP33.
BEGIN;
SET LOCAL ROLE sw_police_personnel_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_hr_owner') IS NULL
     OR to_regrole('sw_police_career_owner') IS NULL
     OR to_regclass('sw_police.personnel') IS NULL
     OR to_regclass('sw_police.personnel_service_engagement') IS NULL THEN
    RAISE EXCEPTION 'BP07/BP33 owner roles and canonical BP06 personnel/service relations must exist first';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_police.personnel_service_at_tick(
  p_personnel_id uuid,p_tick bigint
) RETURNS TABLE(
  personnel_id uuid,person_id integer,personnel_category text,service_state text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp06_service_reader$
  WITH matching AS (
    SELECT p.personnel_id,p.person_id,e.personnel_category,e.service_state
    FROM sw_police.personnel p
    JOIN sw_police.personnel_service_engagement e
      ON e.personnel_id=p.personnel_id
     AND e.is_primary
     AND e.effective_from_tick<=p_tick
     AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_tick)
    WHERE p.personnel_id=p_personnel_id AND p_tick>=0
  ), cardinality AS (SELECT count(*) AS n FROM matching)
  SELECT matching.personnel_id,matching.person_id,
         matching.personnel_category,matching.service_state
  FROM matching CROSS JOIN cardinality
  WHERE cardinality.n=1
$bp06_service_reader$;

REVOKE ALL ON FUNCTION sw_police.personnel_service_at_tick(uuid,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT SELECT ON TABLE sw_police.personnel TO sw_hr_owner,sw_police_career_owner;
GRANT EXECUTE ON FUNCTION sw_police.personnel_service_at_tick(uuid,bigint)
  TO sw_hr_owner,sw_police_career_owner;
RESET ROLE;
COMMIT;
