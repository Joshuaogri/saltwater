-- BP06 must not bypass the canonical BP03 distinct-living-population ceiling.
-- The 9,999-person fixture and both attempted appointments are disposable and rolled back.
\set ON_ERROR_STOP on
BEGIN;
\i tests/pkg001/population_cap_fixture.sql

DO $bp06_cap$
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
  VALUES(v_admin,'saltwater-test','bp06-population-cap-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_admin,'recruitment_approver',v_admin);

  v_first_person:=sw_people.create_person(
    'NPC','CapCloser','BP06-CAP:PERSON:ONE','simulation:npc-director',
    'Create canonical NPC whose police service reaches the population ceiling',NULL
  );
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_first_person,
      'BP06-CAP:APPOINT:ONE',
      jsonb_build_object('personnel_category','sworn_officer',
        'service_standing','established','authorised_by_principal_id',v_admin),
      'BP06-CAP:APPOINT:ONE'
    FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'
    RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES(
    v_first_personnel,v_first_person,'SWP-BP06-CAP-ONE','established','active',
    'sworn_officer',NULL,v_tick,'BP06-CAP:AUTHORITY',v_event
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
    RAISE EXCEPTION 'first BP06 service admission did not reach exactly 10,000 living persons';
  END IF;

  -- An additional login principal and role assignment must reference an
  -- existing canonical person; neither operation may mint a 10,001st person.
  INSERT INTO sw_auth.principal
    (principal_id,issuer,subject,principal_kind,person_id)
  VALUES(v_linked_principal,'saltwater-test','bp06-cap-linked-account','officer',v_first_person);
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_linked_principal,'case_supervisor',v_admin);

  IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR (SELECT count(*) FROM sw_people.person)<>10000
     OR (SELECT active_police_service_members FROM sw_people.population_summary)<>1 THEN
    RAISE EXCEPTION 'principal or role creation changed canonical population at the 10,000-person cap';
  END IF;

  BEGIN
    INSERT INTO sw_auth.principal
      (principal_id,issuer,subject,principal_kind,person_id)
    VALUES(v_orphan_principal,'saltwater-test','bp06-cap-orphan-account','officer',2147483647);
  EXCEPTION WHEN foreign_key_violation THEN
    v_orphan_rejected:=true;
  END;

  IF NOT v_orphan_rejected
     OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR (SELECT count(*) FROM sw_people.person)<>10000 THEN
    RAISE EXCEPTION 'an unbound account bypassed canonical person identity or the population ceiling';
  END IF;

  v_second_person:=sw_people.create_person(
    'NPC','CapBlocked','BP06-CAP:PERSON:TWO','simulation:npc-director',
    'Create canonical NPC whose police service must be blocked above the ceiling',NULL
  );
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
    ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_second_person,
        'BP06-CAP:APPOINT:TWO',
        jsonb_build_object('personnel_category','sworn_officer',
          'service_standing','established','authorised_by_principal_id',v_admin),
        'BP06-CAP:APPOINT:TWO'
      FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'
      RETURNING event_id INTO v_event;
    INSERT INTO sw_police.personnel(
      personnel_id,person_id,service_number,service_standing,service_status,
      personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
    ) VALUES(
      v_second_personnel,v_second_person,'SWP-BP06-CAP-TWO','established','active',
      'sworn_officer',NULL,v_tick,'BP06-CAP:AUTHORITY',v_event
    );
    RAISE EXCEPTION 'BP06 admitted another active police appointment above the 10,000-person cap';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='BP06 admitted another active police appointment above the 10,000-person cap' THEN RAISE; END IF;
    v_rejected:=true;
  END;

  IF NOT v_rejected
     OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10000
     OR EXISTS(SELECT 1 FROM sw_police.personnel WHERE personnel_id=v_second_personnel)
     OR EXISTS(SELECT 1 FROM sw_police.personnel_service_engagement WHERE personnel_id=v_second_personnel)
     OR EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key='BP06-CAP:APPOINT:TWO')
     OR (SELECT active_police_service_members FROM sw_people.population_summary)<>1 THEN
    RAISE EXCEPTION 'BP06 population ceiling rejection did not roll back the appointment and preserve exact headcount';
  END IF;
END
$bp06_cap$;
ROLLBACK;
SELECT 'BP06 population ceiling acceptance passed' AS result;
