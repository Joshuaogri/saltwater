-- Both independent concurrent transactions must commit and reconcile.
\set ON_ERROR_STOP on
DO $concurrent_verify$
BEGIN
  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10002
     OR (SELECT total_living_countable FROM sw_people.population_summary)<>10002
     OR (SELECT count(*) FROM sw_people.population_state
         WHERE life_status=1 AND (usual_resident OR physically_present OR active_police_service))<>10002
     OR (SELECT count(*) FROM sw_people.person WHERE family_name IN ('ConcurrentOne','ConcurrentTwo'))<>2 THEN
    RAISE EXCEPTION 'two concurrent valid admissions did not both commit with exact 10,002 reconciliation';
  END IF;
END
$concurrent_verify$;
SELECT 'BP43 concurrent uncapped admission acceptance passed' AS result;
