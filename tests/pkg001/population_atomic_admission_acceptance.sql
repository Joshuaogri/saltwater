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
  RAISE EXCEPTION 'atomic admission fixture requires a reconciled full 10,000-person population';
 END IF;

 FOR v_attempt IN 1..2 LOOP
  BEGIN
   IF v_attempt=1 THEN
    v_person:=sw_people.create_person(
     'BP03','AtomicArrival','BP03-ATOMIC-ARRIVAL:PERSON',
     'test:bp03','Disposable arrival must be fully rolled back at population capacity'
    );
    PERFORM sw_people.set_population_qualifications(
     v_person,true,false,false,'BP03-ATOMIC-ARRIVAL:QUALIFICATION',
     'test:bp03','Attempt resident arrival beyond the 10,000-person cap'
    );
   ELSE
    v_person:=sw_people.create_person(
     'BP03','AtomicBirth','BP03-ATOMIC-BIRTH:PERSON',
     'test:bp03','Disposable birth must be fully rolled back at population capacity'
    );
    PERFORM sw_people.set_population_qualifications(
     v_person,true,false,false,'BP03-ATOMIC-BIRTH:QUALIFICATION',
     'test:bp03','Attempt resident birth beyond the 10,000-person cap'
    );
   END IF;
   RAISE EXCEPTION 'BP03 accepted an arrival or birth above the 10,000-person cap';
  EXCEPTION WHEN raise_exception THEN
   IF SQLERRM<>'Saltwater distinct living population union cap of 10000 would be exceeded' THEN
    RAISE;
   END IF;
   v_rejected:=v_rejected+1;
  END;
 END LOOP;

 IF v_rejected<>2
  OR (SELECT count(*) FROM sw_people.person)<>v_before_people
  OR (SELECT count(*) FROM sw_core.simulation_event)<>v_before_events
  OR (SELECT count(*) FROM sw_people.population_state)<>v_before_population_state
  OR (SELECT count(*) FROM sw_people.population_qualification_history)<>v_before_qualification_history
  OR (SELECT count(*) FROM sw_people.person_simulation_state)<>v_before_tier_state
  OR (SELECT count(*) FROM sw_people.person_simulation_history)<>v_before_tier_history
  OR (SELECT count(*) FROM sw_names.name_reservation)<>v_before_names
  OR EXISTS(SELECT 1 FROM sw_people.person WHERE source_ref IN ('BP03-ATOMIC-ARRIVAL:PERSON','BP03-ATOMIC-BIRTH:PERSON'))
  OR EXISTS(SELECT 1 FROM sw_core.simulation_event
    WHERE source_ref IN ('BP03-ATOMIC-ARRIVAL:PERSON','BP03-ATOMIC-ARRIVAL:QUALIFICATION',
     'BP03-ATOMIC-BIRTH:PERSON','BP03-ATOMIC-BIRTH:QUALIFICATION'))
  OR EXISTS(SELECT 1 FROM sw_names.name_reservation
    WHERE source_ref IN ('BP03-ATOMIC-ARRIVAL:PERSON','BP03-ATOMIC-BIRTH:PERSON'))
  OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
  OR NOT (SELECT reconciled FROM sw_people.population_reconciliation) THEN
  RAISE EXCEPTION 'failed arrival left partial person, event, qualification or population-counter effects';
 END IF;
END
$bp03_atomic_admission$;
ROLLBACK;
SELECT 'BP03 atomic admission rollback acceptance passed' AS result;
