-- Disposable integration fixture for the BP33 PostgreSQL roster read adapter.
-- Run after proposals 0285-0290 and the existing BP33 writer/shift acceptance.
-- This file is never run against production Neon.
UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1;

DO $bp33_roster_read_fixture$
DECLARE
  v_person_id integer;
BEGIN
  SELECT person_id INTO STRICT v_person_id
  FROM sw_hr.employment
  WHERE employment_id='BP33-FIXTURE-EMPLOYMENT';

  INSERT INTO sw_property.business(
    business_id,display_name,sector,primary_activity,status,source_dataset
  ) VALUES (
    'BP33-ROSTER-READ-BUSINESS','BP33 roster read fixture','RET',
    'retail','active','bp33:roster-read-fixture'
  );

  INSERT INTO sw_property.establishment(
    establishment_id,business_id,display_name,establishment_type,status,source_dataset
  ) VALUES (
    'BP33-ROSTER-READ-ESTABLISHMENT','BP33-ROSTER-READ-BUSINESS',
    'BP33 roster read fixture establishment','retail','active','bp33:roster-read-fixture'
  );

  UPDATE sw_property.business
  SET primary_establishment_id='BP33-ROSTER-READ-ESTABLISHMENT'
  WHERE business_id='BP33-ROSTER-READ-BUSINESS';

  INSERT INTO sw_property.business_daily_schedule(
    business_schedule_id,business_id,establishment_id,day_of_week,day_number,
    operating_status,is_open_to_customers,customer_open_time,customer_close_time,
    service_window,staff_shift_pattern,delivery_window_start,delivery_window_end,
    emergency_contact_route,valid_from_tick,valid_to_tick,source_generator,source_dataset
  ) VALUES
    ('BP33-ROSTER-READ-MON','BP33-ROSTER-READ-BUSINESS','BP33-ROSTER-READ-ESTABLISHMENT','monday',0,'open',true,'08:00','18:00','customer_service','standard_day',NULL,NULL,'business_contact',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-READ-TUE','BP33-ROSTER-READ-BUSINESS','BP33-ROSTER-READ-ESTABLISHMENT','tuesday',1,'open',true,'08:00','18:00','customer_service','standard_day',NULL,NULL,'business_contact',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-READ-WED','BP33-ROSTER-READ-BUSINESS','BP33-ROSTER-READ-ESTABLISHMENT','wednesday',2,'open',true,'08:00','18:00','customer_service','standard_day',NULL,NULL,'business_contact',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-READ-THU','BP33-ROSTER-READ-BUSINESS','BP33-ROSTER-READ-ESTABLISHMENT','thursday',3,'open',true,'08:00','18:00','customer_service','standard_day',NULL,NULL,'business_contact',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-READ-FRI','BP33-ROSTER-READ-BUSINESS','BP33-ROSTER-READ-ESTABLISHMENT','friday',4,'open',true,'08:00','18:00','customer_service','standard_day',NULL,NULL,'business_contact',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-READ-SAT','BP33-ROSTER-READ-BUSINESS','BP33-ROSTER-READ-ESTABLISHMENT','saturday',5,'closed',false,NULL,NULL,'closed','none',NULL,NULL,'business_contact',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-READ-SUN','BP33-ROSTER-READ-BUSINESS','BP33-ROSTER-READ-ESTABLISHMENT','sunday',6,'closed',false,NULL,NULL,'closed','none',NULL,NULL,'business_contact',1,NULL,'bp33-test','bp33:roster-read-fixture');

  INSERT INTO sw_property.organisation(
    organisation_id,display_name,organisation_type,registered_city,status,source_dataset
  ) VALUES (
    'BP33-ROSTER-READ-ORGANISATION','BP33 roster read organisation',
    'public_service','Saltwater','active','bp33:roster-read-fixture'
  );

  INSERT INTO sw_property.organisation_daily_schedule(
    organisation_schedule_id,organisation_id,day_of_week,day_number,
    operating_status,is_open,open_time,close_time,service_window,
    staff_shift_pattern,valid_from_tick,valid_to_tick,source_generator,source_dataset
  ) VALUES
    ('BP33-ROSTER-ORG-MON','BP33-ROSTER-READ-ORGANISATION','monday',0,'open',true,'09:00','17:00','public_service','standard_day',1,19,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-ORG-MON-V2','BP33-ROSTER-READ-ORGANISATION','monday',0,'open',true,'10:00','16:00','public_service','standard_day',20,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-ORG-TUE','BP33-ROSTER-READ-ORGANISATION','tuesday',1,'open',true,'09:00','17:00','public_service','standard_day',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-ORG-WED','BP33-ROSTER-READ-ORGANISATION','wednesday',2,'open',true,'09:00','17:00','public_service','standard_day',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-ORG-THU','BP33-ROSTER-READ-ORGANISATION','thursday',3,'open',true,'09:00','17:00','public_service','standard_day',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-ORG-FRI','BP33-ROSTER-READ-ORGANISATION','friday',4,'open',true,'09:00','17:00','public_service','standard_day',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-ORG-SAT','BP33-ROSTER-READ-ORGANISATION','saturday',5,'closed',false,NULL,NULL,'closed','none',1,NULL,'bp33-test','bp33:roster-read-fixture'),
    ('BP33-ROSTER-ORG-SUN','BP33-ROSTER-READ-ORGANISATION','sunday',6,'closed',false,NULL,NULL,'closed','none',1,NULL,'bp33-test','bp33:roster-read-fixture');

  PERFORM * FROM sw_hr.start_civilian_employment(
    'BP33-ROSTER-READ-EMPLOYMENT',v_person_id,
    NULL,'BP33-ROSTER-READ-ORGANISATION',NULL,
    'Administrative officer','active',10,10,'bp33:roster-read-fixture',
    'npc-director:main','generated_fictional_canon',
    'bp33:roster-read:employment:start',
    'OCC-ADM-001','administration','experienced',
    ARRAY['communication','customer_service','teamwork','food_safety'],
    ARRAY[]::text[],'standard_day',40
  );
END
$bp33_roster_read_fixture$;

SELECT 'PASS: canonical BP03 person, BP04 organisation schedule and BP33 organisation employment fixture created' AS result;
