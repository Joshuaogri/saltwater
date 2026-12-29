-- Disposable-only proof that active police service remains part of the same
-- distinct living-person population above the former 10,000 ceiling.
\set ON_ERROR_STOP on
BEGIN;
DO $bp43_uncapped_police_population$
DECLARE
  v_person integer;
  v_after integer;
BEGIN
  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1) <> 10000 THEN
    RAISE EXCEPTION 'expected reconciled 10,000 baseline before police population qualification';
  END IF;

  v_person := sw_people.create_person(
    'BP43','PoliceAboveTenK','BP43-UNCAPPED:POLICE:PERSON',
    'test:bp43','Disposable proof of active police population accounting above 10,000'
  );
  v_after := sw_people.set_population_qualifications(
    v_person,false,false,true,'BP43-UNCAPPED:POLICE:QUALIFICATION',
    'test:bp43','Active police service contributes one distinct living person'
  );

  IF v_after <> 10001
     OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1) <> 10001
     OR (SELECT total_living_countable FROM sw_people.population_summary) <> 10001
     OR (SELECT count(*) FROM sw_people.population_state
         WHERE life_status=1 AND (usual_resident OR physically_present OR active_police_service)) <> 10001
     OR NOT EXISTS (
       SELECT 1 FROM sw_people.population_state
       WHERE person_id=v_person AND active_police_service
     ) THEN
    RAISE EXCEPTION 'active police service did not reconcile as person 10,001';
  END IF;
END
$bp43_uncapped_police_population$;
ROLLBACK;
