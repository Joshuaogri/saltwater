\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
 WHERE singleton=1 AND state IN (0,4,5);
UPDATE sw_runtime.state SET bootstrap_open=false
 WHERE singleton=1 AND bootstrap_open=true;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
DO $bp11_business_caller$
DECLARE
  v_tick bigint;
  v_contact uuid;
  v_person_contact uuid;
  v_anonymous_contact uuid;
  v_business text := 'SW-BP11-TEST-BUSINESS';
  v_business_result text;
  v_replayed boolean;
  v_blocked boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  INSERT INTO sw_property.business(
    business_id,display_name,sector,primary_activity,status,
    parent_business_id,primary_establishment_id,source_dataset,source_record
  ) VALUES (
    v_business,'BP11 Test Business','services','test caller','active',
    NULL,NULL,'bp11-disposable-fixture','{"fixture":true}'::jsonb
  );

  SELECT contact_id INTO v_contact
  FROM sw_comms.create_contact(
    'front_desk','business-caller:source:1',v_tick,'business-caller:contact:1',
    'officer-person:42',NULL,'Caller represents a registered business',false,
    NULL,NULL,'unresolved',NULL,'Business caller requests assistance',NULL,NULL,
    false,repeat('a',64)
  );

  SELECT business_id,replayed INTO v_business_result,v_replayed
  FROM sw_comms.link_contact_business_caller(
    v_contact,v_business,'officer-person:42',v_tick,
    'Caller identifies as representative of the registered business',
    'business-caller:link:1'
  );
  IF v_business_result<>v_business OR v_replayed THEN
    RAISE EXCEPTION 'BP11 failed to link the registered BP04 business caller';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_comms.contact
    WHERE contact_id=v_contact AND caller_business_ref=v_business
      AND caller_person_ref IS NULL AND anonymous=false
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_comms.contact_event
    WHERE contact_id=v_contact AND event_type='BusinessCallerLinked'
      AND payload->>'business_id'=v_business
      AND payload->>'owner_blueprint'='BP04'
  ) THEN
    RAISE EXCEPTION 'BP11 business caller reference/provenance was not retained';
  END IF;

  SELECT business_id,replayed INTO v_business_result,v_replayed
  FROM sw_comms.link_contact_business_caller(
    v_contact,v_business,'officer-person:42',v_tick,
    'Caller identifies as representative of the registered business',
    'business-caller:link:1'
  );
  IF v_business_result<>v_business OR NOT v_replayed THEN
    RAISE EXCEPTION 'BP11 business caller exact replay failed';
  END IF;

  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.link_contact_business_caller(
      v_contact,'SW-BP11-NONEXISTENT','officer-person:42',v_tick,
      'Unknown business must not be fabricated','business-caller:unknown:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 accepted a business caller without a BP04 business record';
  END IF;

  SELECT contact_id INTO v_person_contact
  FROM sw_comms.create_contact(
    'front_desk','business-caller:source:2',v_tick,'business-caller:contact:2',
    'officer-person:42','person:42',NULL,false,NULL,NULL,'unresolved',NULL,
    'Person caller',NULL,NULL,false,repeat('b',64)
  );
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.link_contact_business_caller(
      v_person_contact,v_business,'officer-person:42',v_tick,
      'Cannot overwrite person identity','business-caller:person-conflict:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 business caller overwrote a person caller reference';
  END IF;

  SELECT contact_id INTO v_anonymous_contact
  FROM sw_comms.create_contact(
    'front_desk','business-caller:source:3',v_tick,'business-caller:contact:3',
    'officer-person:42',NULL,'Anonymous caller',true,NULL,NULL,'unresolved',NULL,
    'Anonymous caller',NULL,NULL,false,repeat('c',64)
  );
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_comms.link_contact_business_caller(
      v_anonymous_contact,v_business,'officer-person:42',v_tick,
      'Cannot deanonymise caller','business-caller:anonymous:1'
    );
  EXCEPTION WHEN OTHERS THEN v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 business caller link deanonymised an anonymous contact';
  END IF;
END
$bp11_business_caller$;
SELECT 'BP11 BP04 business caller acceptance passed' AS result;
ROLLBACK;
