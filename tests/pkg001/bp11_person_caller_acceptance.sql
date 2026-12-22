\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
 WHERE singleton=1 AND state IN (0,4,5);
UPDATE sw_runtime.state SET bootstrap_open=false
 WHERE singleton=1 AND bootstrap_open=true;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
DO $bp11_person_caller$
DECLARE
  v_tick bigint;
  v_contact uuid;
  v_anonymous_contact uuid;
  v_person_id integer;
  v_population_before bigint;
  v_population_after bigint;
  v_result_person integer;
  v_replayed boolean;
  v_blocked boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT min(person_id),count(*) INTO v_person_id,v_population_before
  FROM sw_people.person;
  IF v_person_id IS NULL THEN
    RAISE EXCEPTION 'BP11 person caller test requires an existing BP03 person';
  END IF;

  SELECT contact_id INTO v_contact
  FROM sw_comms.create_contact(
    'front_desk','person-caller:source:1',v_tick,'person-caller:contact:1',
    'officer-person:42',NULL,'Caller is materially connected to an incident',false,
    NULL,NULL,'unresolved',NULL,'I witnessed the event',NULL,NULL,
    false,repeat('d',64)
  );

  SELECT person_id,replayed INTO v_result_person,v_replayed
  FROM sw_comms.link_contact_person_caller(
    v_contact,v_person_id,'officer-person:42',v_tick,
    'Caller identity checked against the existing BP03 person record',
    'person-caller:link:1'
  );
  IF v_result_person<>v_person_id OR v_replayed THEN
    RAISE EXCEPTION 'BP11 did not link the existing BP03 person';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.contact
    WHERE contact_id=v_contact
      AND caller_person_id=v_person_id
      AND caller_person_ref='person:'||v_person_id::text
      AND caller_business_ref IS NULL
      AND anonymous=false
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_event
    WHERE contact_id=v_contact AND event_type='PersonCallerLinked'
      AND payload->>'person_id'=v_person_id::text
      AND payload->>'owner_blueprint'='BP03'
  ) THEN
    RAISE EXCEPTION 'BP11 materially connected caller reference/provenance was not retained';
  END IF;

  SELECT person_id,replayed INTO v_result_person,v_replayed
  FROM sw_comms.link_contact_person_caller(
    v_contact,v_person_id,'officer-person:42',v_tick,
    'Caller identity checked against the existing BP03 person record',
    'person-caller:link:1'
  );
  IF v_result_person<>v_person_id OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 person caller exact replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.link_contact_person_caller(
      v_contact,v_person_id+10000000,'officer-person:42',v_tick,
      'Unknown person must not be fabricated','person-caller:unknown:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 accepted a caller person absent from BP03';
  END IF;

  SELECT contact_id INTO v_anonymous_contact
  FROM sw_comms.create_contact(
    'front_desk','person-caller:source:2',v_tick,'person-caller:contact:2',
    'officer-person:42',NULL,'Anonymous caller',true,NULL,NULL,'unresolved',NULL,
    'Anonymous caller',NULL,NULL,false,repeat('e',64)
  );
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.link_contact_person_caller(
      v_anonymous_contact,v_person_id,'officer-person:42',v_tick,
      'Cannot deanonymise caller','person-caller:anonymous:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 person caller link deanonymised an anonymous contact';
  END IF;

  SELECT count(*) INTO v_population_after FROM sw_people.person;
  IF v_population_after<>v_population_before THEN
    RAISE EXCEPTION 'BP11 caller linking changed the BP03 population: before %, after %',
      v_population_before,v_population_after;
  END IF;
END
$bp11_person_caller$;
SELECT 'BP11 BP03 materially connected person caller acceptance passed' AS result;
ROLLBACK;
