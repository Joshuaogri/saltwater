-- Disposable BP03 police identity fixture for the BP06 cohort integration test.
BEGIN;
INSERT INTO sw_people.person(person_id,source_ref)
SELECT 10000+n,'SW-OPENING-POLICE-PERSON-SEED-V1:SWPSEED-'||lpad(n::text,6,'0')
FROM generate_series(1,500) AS n;
INSERT INTO sw_people.population_state(person_id,life_status,scope_status,active_police_service)
SELECT 10000+n,1,1,true FROM generate_series(1,500) AS n;
COMMIT;
