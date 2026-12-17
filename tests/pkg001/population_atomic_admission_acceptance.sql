\set ON_ERROR_STOP on
BEGIN;
DO $bp03_atomic_admission$
DECLARE
 v_before_people bigint;
 v_before_events bigint;
 v_before_population_state bigint;
 v_before_qualification_history bigint;
 v_before_tier_state bigint;
 v_before_tier_history bigint;
 v_before_names bigint;
 v_person integer;
 v_rejected integer:=0;
 v_attempt integer;
BEGIN
 SELECT count(*) INTO v_before_people FROM sw_people.person;
 SELECT count(*) INTO v_before_events FROM sw_core.simulation_event;
 SELECT count(*) INTO v_before_population_state FROM sw_people.population_state;
 SELECT count(*) INTO v_before_qualification_history FROM sw_people.population_qualification_history;
 SELECT count(*) INTO v_before_tier_state FROM sw_people.person_simulation_state;
 SELECT count(*) INTO v_before_tier_history FROM sw_people.person_simulation_history;
 SELECT count(*) INTO v_before_names FROM sw_names.name_reservation;
 IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
  OR NOT (SELECT reconciled FROM sw_people.population_reconciliation) THEN
  RAISE EXCEPTION 'atomic admission fixture requires a reconciled 10,000-person starting population';
 END IF;

 FOR v_attempt IN 1..2 LOOP
  IF v_attempt=1 THEN
   v_person:=sw_people.create_person(
    'BP03','AtomicArrival','BP03-ATOMIC-ARRIVAL:PERSON',
    'test:bp03','Disposable arrival above the former population ceiling'
   );
   PERFORM sw_people.set_population_qualifications(
    v_person,true,false,false,'BP03-ATOMIC-ARRIVAL:QUALIFICATION',
    'test:bp03','Accept resident arrival above the former population ceiling'
   );
  ELSE
   v_person:=sw_people.create_person(
    'BP03','AtomicBirth','BP03-ATOMIC-BIRTH:PERSON',
    'test:bp03','Disposable birth above the former population ceiling'
   );
   PERFORM sw_people.set_population_qualifications(
    v_person,true,false,false,'BP03-ATOMIC-BIRTH:QUALIFICATION',
    'test:bp03','Accept resident birth above the former population ceiling'
   );
  END IF;
 END LOOP;

 IF (SELECT count(*) FROM sw_people.person)<>v_before_people+2
  OR (SELECT count(*) FROM sw_core.simulation_event)<>v_before_events+6
  OR (SELECT count(*) FROM sw_people.population_state)<>v_before_population_state+2
  OR (SELECT count(*) FROM sw_people.population_qualification_history)<>v_before_qualification_history+2
  OR (SELECT count(*) FROM sw_names.name_reservation)<>v_before_names+2
  OR NOT EXISTS(SELECT 1 FROM sw_people.person WHERE source_ref='BP03-ATOMIC-ARRIVAL:PERSON')
  OR NOT EXISTS(SELECT 1 FROM sw_people.person WHERE source_ref='BP03-ATOMIC-BIRTH:PERSON')
  OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10002
  OR NOT (SELECT reconciled FROM sw_people.population_reconciliation) THEN
  RAISE EXCEPTION 'uncapped arrival/birth admission failed to preserve canonical records and population count';
 END IF;
END
$bp03_atomic_admission$;
ROLLBACK;
SELECT 'BP03 uncapped atomic admission acceptance passed' AS result;
