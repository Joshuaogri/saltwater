\set ON_ERROR_STOP on
BEGIN;
DO $bp03_uncapped_admission$
DECLARE
 v_before_people bigint;
 v_before_population integer;
 v_first integer;
 v_second integer;
 v_after integer;
BEGIN
 SELECT count(*) INTO v_before_people FROM sw_people.person;
 SELECT living_included INTO v_before_population
 FROM sw_people.population_counter WHERE singleton=1;
 IF v_before_population<10000
  OR (SELECT total_living_countable FROM sw_people.population_summary)<>v_before_population
  OR (SELECT count(*) FROM sw_people.population_state
      WHERE life_status=1 AND (usual_resident OR physically_present OR active_police_service))<>v_before_population THEN
  RAISE EXCEPTION 'uncapped admission test requires a reconciled population of at least 10,000; found %',v_before_population;
 END IF;

 v_first:=sw_people.create_person(
  'BP03','AtomicArrival','BP03-ATOMIC-ARRIVAL:PERSON',
  'test:bp03','Resident arrival above the former population ceiling'
 );
 v_after:=sw_people.set_population_qualifications(
  v_first,true,false,false,'BP03-ATOMIC-ARRIVAL:QUALIFICATION',
  'test:bp03','Admit resident arrival above 10,000'
 );
 IF v_after<>v_before_population+1 THEN
  RAISE EXCEPTION 'first resident admission did not increment population: expected %, found %',
    v_before_population+1,v_after;
 END IF;

 v_second:=sw_people.create_person(
  'BP03','AtomicBirth','BP03-ATOMIC-BIRTH:PERSON',
  'test:bp03','Resident birth above the former population ceiling'
 );
 v_after:=sw_people.set_population_qualifications(
  v_second,true,false,false,'BP03-ATOMIC-BIRTH:QUALIFICATION',
  'test:bp03','Admit resident birth above 10,000'
 );
 IF v_after<>v_before_population+2 THEN
  RAISE EXCEPTION 'second resident admission did not increment population: expected %, found %',
    v_before_population+2,v_after;
 END IF;

 IF (SELECT count(*) FROM sw_people.person)<>v_before_people+2
  OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>v_before_population+2
  OR (SELECT total_living_countable FROM sw_people.population_summary)<>v_before_population+2
  OR (SELECT count(*) FROM sw_people.population_state
      WHERE life_status=1 AND (usual_resident OR physically_present OR active_police_service))<>v_before_population+2
  OR NOT EXISTS(SELECT 1 FROM sw_people.population_state WHERE person_id=v_first AND usual_resident)
  OR NOT EXISTS(SELECT 1 FROM sw_people.population_state WHERE person_id=v_second AND usual_resident) THEN
  RAISE EXCEPTION 'admissions above 10,000 failed canonical identity, qualification or counter reconciliation';
 END IF;
END
$bp03_uncapped_admission$;
ROLLBACK;
SELECT 'BP03 uncapped admission acceptance passed' AS result;
