-- BP06 police appointments remain valid above the former 10,000-person ceiling.
-- Legacy filename retained; the 9,999-person fixture and appointments are disposable and rolled back.
\set ON_ERROR_STOP on
BEGIN;
\i tests/pkg001/population_baseline_fixture.sql

DO $bp06_population$
DECLARE
  v_admin uuid:=gen_random_uuid();
  v_first_person integer;
  v_second_person integer;
  v_first_personnel uuid:=gen_random_uuid();
  v_second_personnel uuid:=gen_random_uuid();
  v_event bigint;
  v_tick bigint;
  v_rejected boolean:=false;
  v_linked_principal uuid:=gen_random_uuid();
  v_orphan_principal uuid:=gen_random_uuid();
  v_orphan_rejected boolean:=false;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES(v_admin,'saltwater-test','bp06-population-population-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_admin,'recruitment_approver',v_admin);

  v_first_person:=sw_people.create_person(
    'NPC','UnpopulationpedBaseline','BP06-UNUNCAPPEDPED:PERSON:ONE','simulation:npc-director',
    'Create canonical NPC whose police service establishes the 10,000 baseline',NULL
  );
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_first_person,
      'BP06-UNUNCAPPEDPED:APPOINT:ONE',
      jsonb_build_object('personnel_category','sworn_officer',
        'service_standing','established','authorised_by_principal_id',v_admin),
      'BP06-UNUNCAPPEDPED:APPOINT:ONE'
    FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'
    RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES(
    v_first_personnel,v_first_person,'SWP-BP06-UNUNCAPPEDPED-ONE','established','active',
    'sworn_officer',NULL,v_tick,'BP06-UNUNCAPPEDPED:AUTHORITY',v_event
  );

  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR NOT EXISTS(
       SELECT 1 FROM sw_people.population_state
       WHERE person_id=v_first_person AND life_status=1 AND active_police_service
     )
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.personnel_service_current
       WHERE personnel_id=v_first_personnel AND service_state='active'
     ) THEN
    RAISE EXCEPTION 'first BP06 service admission did not establish exactly 10,000 living persons';
  END IF;

  -- An additional login principal and role assignment must reference an
  -- existing canonical person; neither operation may mint a 10,001st person.
  INSERT INTO sw_auth.principal
    (principal_id,issuer,subject,principal_kind,person_id)
  VALUES(v_linked_principal,'saltwater-test','bp06-population-linked-account','officer',v_first_person);
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_linked_principal,'case_supervisor',v_admin);

  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR (SELECT count(*) FROM sw_people.person)<>10000
     OR (SELECT active_police_service_members FROM sw_people.population_summary)<>1 THEN
    RAISE EXCEPTION 'principal or role creation changed canonical population at the 10,000-person baseline';
  END IF;

  BEGIN
    INSERT INTO sw_auth.principal
      (principal_id,issuer,subject,principal_kind,person_id)
    VALUES(v_orphan_principal,'saltwater-test','bp06-population-orphan-account','officer',2147483647);
  EXCEPTION WHEN foreign_key_violation THEN
    v_orphan_rejected:=true;
  END;

  IF NOT v_orphan_rejected
     OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR (SELECT count(*) FROM sw_people.person)<>10000 THEN
    RAISE EXCEPTION 'an unbound account bypassed canonical person identity or changed the unpopulationped population count';
  END IF;

  v_second_person:=sw_people.create_person(
    'NPC','UnpopulationpedNext','BP06-UNUNCAPPEDPED:PERSON:TWO','simulation:npc-director',
    'Create canonical NPC whose police service takes population above 10,000',NULL
  );
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_second_person,
      'BP06-UNUNCAPPEDPED:APPOINT:TWO',
      jsonb_build_object('personnel_category','sworn_officer',
        'service_standing','established','authorised_by_principal_id',v_admin),
      'BP06-UNUNCAPPEDPED:APPOINT:TWO'
    FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'
    RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES(
    v_second_personnel,v_second_person,'SWP-BP06-UNUNCAPPEDPED-TWO','established','active',
    'sworn_officer',NULL,v_tick,'BP06-UNUNCAPPEDPED:AUTHORITY',v_event
  );
  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10001
     OR NOT EXISTS(SELECT 1 FROM sw_people.population_state
       WHERE person_id=v_second_person AND life_status=1 AND active_police_service)
     OR NOT EXISTS(SELECT 1 FROM sw_police.personnel_service_current
       WHERE personnel_id=v_second_personnel AND service_state='active')
     OR (SELECT active_police_service_members FROM sw_people.population_summary)<>2 THEN
    RAISE EXCEPTION 'BP06 appointment above 10,000 did not reconcile at 10,001';
  END IF;
END
$bp06_population$;
ROLLBACK;
SELECT 'BP06 unpopulationped population acceptance passed' AS result;
