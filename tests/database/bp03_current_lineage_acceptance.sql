\set ON_ERROR_STOP on

-- Current-lineage BP03 acceptance. Runs only on disposable PostgreSQL.
-- All fixture writes are rolled back; the canonical simulation clock is never advanced.

BEGIN;

-- Prove the current migration chain installed the expected owner interfaces.
DO $schema$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_people.population_state') IS NULL
     OR to_regclass('sw_people.population_counter') IS NULL
     OR to_regclass('sw_people.person_residence_record') IS NULL
     OR to_regclass('sw_people.person_residence_current') IS NULL
     OR to_regprocedure('sw_people.create_person(text,text,text,text,text,text)') IS NULL
     OR to_regprocedure('sw_people.set_person_residence(integer,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'current BP03 person/population/residence contract is incomplete';
  END IF;
  IF to_regclass('sw_geo.bp02_address') IS NULL
     OR to_regclass('sw_geo.bp02_parcel') IS NULL THEN
    RAISE EXCEPTION 'BP03 BP02 source address/parcel owner relations are missing';
  END IF;
  IF to_regclass('sw_people.person_activity_event') IS NULL
     OR to_regprocedure('sw_people.record_person_activity(integer,text,bigint,bigint,bigint,text,integer,text,text,text)') IS NULL
     OR (SELECT count(*) FROM sw_people.bp03_schema_migration) <> 8 THEN
    RAISE EXCEPTION 'expected all eight current BP03 owner migrations including persistent activity and attribute claims';
  END IF;
  IF (SELECT count(*) FROM sw_geo.bp02_schema_migration) <> 10 THEN
    RAISE EXCEPTION 'expected BP02 operational geography migrations 0001-0010';
  END IF;
END
$schema$;

-- Minimal BP02-owned source fixture. BP03 stores references; it does not create
-- or mutate BP02 geography identities.
SET LOCAL ROLE sw_geo_owner;
INSERT INTO sw_geo.bp02_parcel(source_id,operational_status,record)
VALUES ('BP03-CI-PARCEL','ACTIVE_IN_GAME',
        '{"source_candidate_parcel_id":"BP04-CI-PARCEL"}'::jsonb);
INSERT INTO sw_geo.bp02_address(source_id,parcel_source_id,operational_status,record)
VALUES ('BP03-CI-ADDRESS','BP03-CI-PARCEL','ACTIVE_IN_GAME',
        '{"source_address_id":"BP04-CI-ADDRESS","source_candidate_parcel_id":"BP04-CI-PARCEL","source_address_attributes":{"source_ref":"SW-GEO-V1:BP04-CI-PARCEL"}}'::jsonb);
RESET ROLE;

-- Create one canonical person through the supported BP03 command interface.
SET LOCAL ROLE sw_game_command;
SELECT sw_people.create_person(
  'Avery','Acceptance','BP03:CI:PERSON:0001','bp03-ci',
  'Disposable current-lineage BP03 acceptance fixture'
) AS bp03_person_id \gset

-- Exact replay must return the same canonical person, not create another.
SELECT sw_people.create_person(
  'Avery','Acceptance','BP03:CI:PERSON:0001','bp03-ci',
  'Disposable current-lineage BP03 acceptance fixture'
) AS bp03_person_replay_id \gset

DO $person$
BEGIN
  IF (SELECT count(*) FROM sw_people.person WHERE source_ref='BP03:CI:PERSON:0001') <> 1 THEN
    RAISE EXCEPTION 'canonical person source replay created duplicate people';
  END IF;
  IF (SELECT count(*) FROM sw_names.name_reservation
      WHERE entity_type='PERSON' AND entity_id=(SELECT person_id FROM sw_people.person WHERE source_ref='BP03:CI:PERSON:0001')
        AND name_form='canonical' AND status='active') <> 1 THEN
    RAISE EXCEPTION 'canonical person does not have exactly one active SW-UNS name reservation';
  END IF;
END
$person$;

-- Assign a permanent dwelling through BP03's controlled residence writer.
SELECT sw_people.set_person_residence(
  :'bp03_person_id'::integer,
  'BP03-CI-ADDRESS',
  'permanent',
  'SW-BP03:OPENING-RESIDENCE:CI-0001',
  'bp03-ci',
  'Disposable BP03 residence crosswalk acceptance',
  'BP04-CI-UNIT',
  'BP04-CI-PROPERTY',
  'BP04-CI-BUILDING',
  'BP04-CI-PREMISES',
  'BP04-CI-ADDRESS',
  'BP04-CI-PARCEL',
  'SW-GEO-V1:BP04-CI-PARCEL',
  'BP03-CI-PARCEL',
  repeat('a',64),
  repeat('b',64)
) AS bp03_residence_id \gset

-- Exact residence replay must be idempotent.
SELECT sw_people.set_person_residence(
  :'bp03_person_id'::integer,
  'BP03-CI-ADDRESS',
  'permanent',
  'SW-BP03:OPENING-RESIDENCE:CI-0001',
  'bp03-ci',
  'Disposable BP03 residence crosswalk acceptance',
  'BP04-CI-UNIT',
  'BP04-CI-PROPERTY',
  'BP04-CI-BUILDING',
  'BP04-CI-PREMISES',
  'BP04-CI-ADDRESS',
  'BP04-CI-PARCEL',
  'SW-GEO-V1:BP04-CI-PARCEL',
  'BP03-CI-PARCEL',
  repeat('a',64),
  repeat('b',64)
) AS bp03_residence_replay_id \gset

DO $residence$
DECLARE
  v_person integer;
  v_residence bigint;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person WHERE source_ref='BP03:CI:PERSON:0001';
  SELECT residence_id INTO v_residence FROM sw_people.person_residence_current WHERE source_ref='SW-BP03:OPENING-RESIDENCE:CI-0001';
  IF (SELECT count(*) FROM sw_people.person_residence_current WHERE source_ref='SW-BP03:OPENING-RESIDENCE:CI-0001') <> 1 THEN
    RAISE EXCEPTION 'residence replay created a duplicate record';
  END IF;
  IF (SELECT count(*) FROM sw_people.person_residence_current WHERE person_id=v_person) <> 1 THEN
    RAISE EXCEPTION 'person does not have exactly one current residence';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_people.person_residence_current
    WHERE residence_id=v_residence AND person_id=v_person
      AND address_source_id='BP03-CI-ADDRESS'
      AND bp04_unit_source_id='BP04-CI-UNIT'
      AND bp04_property_source_id='BP04-CI-PROPERTY'
      AND bp04_building_source_id='BP04-CI-BUILDING'
      AND bp04_premises_source_id='BP04-CI-PREMISES'
      AND bp04_property_world_sha256=repeat('a',64)
      AND bp03_allocation_manifest_sha256=repeat('b',64)
      AND allocation_ref='CI-0001'
  ) THEN
    RAISE EXCEPTION 'current residence lost its exact BP02/BP04 source crosswalk or fingerprints';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_people.population_state
    WHERE person_id=v_person AND life_status=1 AND usual_resident
      AND NOT physically_present AND NOT active_police_service
  ) THEN
    RAISE EXCEPTION 'permanent residence did not establish the usual-resident qualification';
  END IF;
  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1) <> 1
     OR (SELECT total_living_countable FROM sw_people.population_summary) <> 1 THEN
    RAISE EXCEPTION 'distinct-person population counter did not reconcile to one';
  END IF;
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1) <> 0 THEN
    RAISE EXCEPTION 'BP03 residence operation changed the canonical world tick';
  END IF;
END
$residence$;

-- Reusing a source reference with altered dwelling facts must fail closed.
DO $conflict$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person WHERE source_ref='BP03:CI:PERSON:0001';
  BEGIN
    PERFORM sw_people.set_person_residence(
      v_person,'BP03-CI-ADDRESS','permanent',
      'SW-BP03:OPENING-RESIDENCE:CI-0001','bp03-ci',
      'Conflicting replay must be rejected','BP04-CI-UNIT-ALTERED',
      'BP04-CI-PROPERTY','BP04-CI-BUILDING','BP04-CI-PREMISES',
      'BP04-CI-ADDRESS','BP04-CI-PARCEL','SW-GEO-V1:BP04-CI-PARCEL',
      'BP03-CI-PARCEL',repeat('a',64),repeat('b',64)
    );
    RAISE EXCEPTION 'conflicting residence replay unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='conflicting residence replay unexpectedly succeeded' THEN RAISE; END IF;
  END;
END
$conflict$;

-- Owner and player-role access boundaries.
DO $acl$
BEGIN
  IF has_table_privilege('sw_game_command','sw_people.person_residence_record','INSERT')
     OR has_table_privilege('sw_game_command','sw_people.person_residence_record','UPDATE')
     OR has_table_privilege('sw_game_command','sw_people.person_residence_record','DELETE')
     OR has_table_privilege('sw_game_readonly','sw_people.person_residence_record','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_people.person_residence_record','UPDATE')
     OR has_table_privilege('sw_game_readonly','sw_people.person_residence_record','DELETE') THEN
    RAISE EXCEPTION 'game roles have direct residence-history mutation privileges';
  END IF;
  IF has_function_privilege('sw_game_readonly',
       'sw_people.set_person_residence(integer,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'read-only game role can execute the residence writer';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_people.set_person_residence(integer,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'game command role cannot execute the controlled residence writer';
  END IF;
END
$acl$;
RESET ROLE;

-- The history is append-only even to the BP03 owner.
SET LOCAL ROLE sw_people_owner;
DO $immutable$
BEGIN
  BEGIN
    UPDATE sw_people.person_residence_record
       SET reason='tampered'
     WHERE source_ref='SW-BP03:OPENING-RESIDENCE:CI-0001';
    RAISE EXCEPTION 'residence UPDATE unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='residence UPDATE unexpectedly succeeded' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM sw_people.person_residence_record
     WHERE source_ref='SW-BP03:OPENING-RESIDENCE:CI-0001';
    RAISE EXCEPTION 'residence DELETE unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='residence DELETE unexpectedly succeeded' THEN RAISE; END IF;
  END;
END
$immutable$;
RESET ROLE;

-- Current uncapped population policy: nonnegative accounting, no 10,000 ceiling.
DO $uncapped$
DECLARE
  v_checks text;
BEGIN
  SELECT string_agg(pg_get_constraintdef(oid),' ')
    INTO v_checks
  FROM pg_constraint
  WHERE conrelid='sw_people.population_counter'::regclass AND contype='c';
  IF v_checks IS NULL OR v_checks NOT LIKE '%living_included >= 0%' THEN
    RAISE EXCEPTION 'nonnegative population-counter constraint is missing';
  END IF;
  IF v_checks LIKE '%10000%' THEN
    RAISE EXCEPTION 'legacy 10,000-person population ceiling remains installed';
  END IF;
END
$uncapped$;

ROLLBACK;

SELECT 'BP03 current-lineage population/residence acceptance passed; disposable fixture rolled back; world tick unchanged' AS result;
