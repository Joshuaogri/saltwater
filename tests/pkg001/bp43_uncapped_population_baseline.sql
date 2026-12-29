-- BP43 disposable-only baseline: establish exactly 10,000 living people
-- after population_baseline_fixture.sql stages the first 9,999.
\set ON_ERROR_STOP on
DO $bp43_uncapped_baseline$
DECLARE
  v_before integer;
  v_person integer;
  v_after integer;
BEGIN
  SELECT living_included INTO STRICT v_before
  FROM sw_people.population_counter WHERE singleton=1;
  IF v_before <> 9999 THEN
    RAISE EXCEPTION 'expected 9,999 fixture population before baseline admission; found %',v_before;
  END IF;
  v_person := sw_people.create_person(
    'BP43','UncappedBaseline','BP43-UNCAPPED:BASELINE:PERSON',
    'test:bp43','Establish exact 10,000 baseline for uncapped admission acceptance'
  );
  v_after := sw_people.set_population_qualifications(
    v_person,true,false,false,'BP43-UNCAPPED:BASELINE:QUALIFICATION',
    'test:bp43','Baseline resident admission before above-10,000 acceptance'
  );
  IF v_after <> 10000
     OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1) <> 10000
     OR (SELECT total_living_countable FROM sw_people.population_summary) <> 10000
     OR (SELECT count(*) FROM sw_people.population_state
         WHERE life_status=1 AND (usual_resident OR physically_present OR active_police_service)) <> 10000 THEN
    RAISE EXCEPTION 'baseline admission did not reconcile exactly 10,000 living people';
  END IF;
END
$bp43_uncapped_baseline$;
