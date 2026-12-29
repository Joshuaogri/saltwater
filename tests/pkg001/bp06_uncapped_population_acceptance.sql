-- BP06 police appointments remain valid above the former 10,000-person ceiling.
-- The 9,999-person baseline and appointments are disposable and rolled back.
\set ON_ERROR_STOP on
BEGIN;
\i tests/pkg001/population_baseline_fixture.sql

DO $bp06_uncapped$
DECLARE
  v_admin uuid:=gen_random_uuid();
  v_first_person integer;
  v_second_person integer;
  v_first_personnel uuid:=gen_random_uuid();
  v_second_personnel uuid:=gen_random_uuid();
  v_tick bigint;
  v_linked_principal uuid:=gen_random_uuid();
  v_orphan_principal uuid:=gen_random_uuid();
  v_orphan_rejected boolean:=false;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES(v_admin,'saltwater-test','bp06-uncapped-population-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_admin,'recruitment_approver',v_admin);

  v_first_person:=sw_people.create_person(
    'NPC','UncappedBaseline','BP06-UNCAPPED:PERSON:ONE','simulation:npc-director',
    'Create canonical NPC whose police service establishes the 10,000 baseline',NULL
  );
  PERFORM sw_people.set_population_qualifications(
    v_first_person,false,false,true,'BP06-UNCAPPED:QUALIFICATION:ONE',
    'test:bp06','Active police-service appointment above former population threshold'
  );
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,personnel_category,service_classification,service_number,
    dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
  ) VALUES(
    v_first_personnel,v_first_person,'sworn_officer','sworn','SWP-BP06-UNCAPPED-ONE',
    'serving','verified',v_tick,'BP06-UNCAPPED:PERSONNEL:ONE','test:bp06'
  );
  INSERT INTO sw_police.personnel_service_engagement(
    appointment_id,personnel_id,personnel_category,appointment_type,service_state,
    is_primary,effective_from_tick,effective_to_tick,source_ref,authority_ref
  ) VALUES(
    gen_random_uuid(),v_first_personnel,'sworn_officer','direct_entry','active',
    true,v_tick,NULL,'BP06-UNCAPPED:ENGAGEMENT:ONE','BP06-UNCAPPED:AUTHORITY'
  );
  INSERT INTO sw_police.personnel_service_event(
    personnel_id,appointment_id,event_kind,prior_state,new_state,effective_tick,
    actor_ref,authority_ref,source_ref,reason
  ) SELECT personnel_id,appointment_id,'appointed',NULL,'active',v_tick,
      'test:bp06','BP06-UNCAPPED:AUTHORITY','BP06-UNCAPPED:SERVICE-EVENT:ONE',
      'Record active sworn service in uncapped population acceptance'
    FROM sw_police.personnel_service_engagement
    WHERE personnel_id=v_first_personnel;

  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR NOT EXISTS(
       SELECT 1 FROM sw_people.population_state
       WHERE person_id=v_first_person AND life_status=1 AND active_police_service
     )
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.personnel_service_current
       WHERE personnel_id=v_first_personnel AND service_state='active'
     ) THEN
    RAISE EXCEPTION 'first BP06 service admission did not reconcile at the 10,000 baseline';
  END IF;

  -- An additional login principal and role assignment must reference an
  -- existing canonical person; neither operation may mint a new canonical person.
  INSERT INTO sw_auth.principal
    (principal_id,issuer,subject,principal_kind,status,person_id)
  VALUES(v_linked_principal,'saltwater-test','bp06-uncapped-linked-account','officer','active',v_first_person);
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_linked_principal,'case_supervisor',v_admin);

  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR (SELECT count(*) FROM sw_people.person)<>10000
     OR (SELECT active_police_service_members FROM sw_people.population_summary)<>1 THEN
    RAISE EXCEPTION 'principal or role creation changed canonical population at the 10,000-person baseline';
  END IF;

  BEGIN
    INSERT INTO sw_auth.principal
      (principal_id,issuer,subject,principal_kind,status,person_id)
    VALUES(v_orphan_principal,'saltwater-test','bp06-uncapped-orphan-account','officer','active',2147483647);
  EXCEPTION WHEN foreign_key_violation THEN
    v_orphan_rejected:=true;
  END;

  IF NOT v_orphan_rejected
     OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR (SELECT count(*) FROM sw_people.person)<>10000 THEN
    RAISE EXCEPTION 'an unbound account bypassed canonical person identity or changed the uncapped population count';
  END IF;

  v_second_person:=sw_people.create_person(
    'NPC','UncappedNext','BP06-UNCAPPED:PERSON:TWO','simulation:npc-director',
    'Create canonical NPC whose police service takes population above 10,000',NULL
  );
  PERFORM sw_people.set_population_qualifications(
    v_second_person,false,false,true,'BP06-UNCAPPED:QUALIFICATION:TWO',
    'test:bp06','Active police-service appointment above 10,000'
  );
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,personnel_category,service_classification,service_number,
    dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
  ) VALUES(
    v_second_personnel,v_second_person,'sworn_officer','sworn','SWP-BP06-UNCAPPED-TWO',
    'serving','verified',v_tick,'BP06-UNCAPPED:PERSONNEL:TWO','test:bp06'
  );
  INSERT INTO sw_police.personnel_service_engagement(
    appointment_id,personnel_id,personnel_category,appointment_type,service_state,
    is_primary,effective_from_tick,effective_to_tick,source_ref,authority_ref
  ) VALUES(
    gen_random_uuid(),v_second_personnel,'sworn_officer','direct_entry','active',
    true,v_tick,NULL,'BP06-UNCAPPED:ENGAGEMENT:TWO','BP06-UNCAPPED:AUTHORITY'
  );
  INSERT INTO sw_police.personnel_service_event(
    personnel_id,appointment_id,event_kind,prior_state,new_state,effective_tick,
    actor_ref,authority_ref,source_ref,reason
  ) SELECT personnel_id,appointment_id,'appointed',NULL,'active',v_tick,
      'test:bp06','BP06-UNCAPPED:AUTHORITY','BP06-UNCAPPED:SERVICE-EVENT:TWO',
      'Record active sworn service in uncapped population acceptance'
    FROM sw_police.personnel_service_engagement
    WHERE personnel_id=v_second_personnel;
  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10001
     OR NOT EXISTS(SELECT 1 FROM sw_people.population_state
       WHERE person_id=v_second_person AND life_status=1 AND active_police_service)
     OR NOT EXISTS(SELECT 1 FROM sw_police.personnel_service_current
       WHERE personnel_id=v_second_personnel AND service_state='active')
     OR (SELECT active_police_service_members FROM sw_people.population_summary)<>2 THEN
    RAISE EXCEPTION 'BP06 appointment above 10,000 did not reconcile at 10,001';
  END IF;
END
$bp06_uncapped$;
ROLLBACK;
SELECT 'BP06 uncapped population acceptance passed' AS result;
