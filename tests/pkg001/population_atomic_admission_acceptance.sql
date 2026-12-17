\set ON_ERROR_STOP on
BEGIN;
\i tests/pkg001/population_cap_fixture.sql
DO $bp03_uncapped_admission$
DECLARE
 v_before_people bigint;
 v_first integer;
 v_second integer;
 v_after integer;
BEGIN
 SELECT count(*) INTO v_before_people FROM sw_people.person;
 IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>9999
  OR NOT (SELECT reconciled FROM sw_people.population_reconciliation) THEN
  RAISE EXCEPTION 'uncapped admission fixture requires a reconciled 9,999-person population';
 END IF;

 v_first:=sw_people.create_person(
  'BP03','AtomicArrival','BP03-ATOMIC-ARRIVAL:PERSON',
  'test:bp03','Resident arrival above the former population ceiling'
 );
 v_after:=sw_people.set_population_qualifications(
  v_first,true,false,false,'BP03-ATOMIC-ARRIVAL:QUALIFICATION',
  'test:bp03','Admit resident arrival at 10,000'
 );
 IF v_after<>10000 THEN RAISE EXCEPTION '10,000th resident was not admitted: %',v_after; END IF;

 v_second:=sw_people.create_person(
  'BP03','AtomicBirth','BP03-ATOMIC-BIRTH:PERSON',
  'test:bp03','Resident birth above the former population ceiling'
 );
 v_after:=sw_people.set_population_qualifications(
  v_second,true,false,false,'BP03-ATOMIC-BIRTH:QUALIFICATION',
  'test:bp03','Admit resident birth above 10,000'
 );
 IF v_after<>10001 THEN RAISE EXCEPTION '10,001st resident was not admitted: %',v_after; END IF;

 IF (SELECT count(*) FROM sw_people.person)<>v_before_people+2
  OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10001
  OR (SELECT total_living_countable FROM sw_people.population_summary)<>10001
  OR NOT (SELECT reconciled FROM sw_people.population_reconciliation)
  OR NOT EXISTS(SELECT 1 FROM sw_people.population_state WHERE person_id=v_first AND usual_resident)
  OR NOT EXISTS(SELECT 1 FROM sw_people.population_state WHERE person_id=v_second AND usual_resident) THEN
  RAISE EXCEPTION 'admissions above 10,000 failed canonical identity, qualification or counter reconciliation';
 END IF;
END
$bp03_uncapped_admission$;
ROLLBACK;
SELECT 'BP03 uncapped admission acceptance passed' AS result;
