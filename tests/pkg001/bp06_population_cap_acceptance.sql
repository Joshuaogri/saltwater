-- BP06 personnel appointments remain canonical population qualifications.
-- The disposable fixture starts at 9,999; two appointments must take it above
-- the former 10,000 ceiling without bypassing identity or service records.
\set ON_ERROR_STOP on
BEGIN;
\i tests/pkg001/population_cap_fixture.sql

DO $bp06_uncapped$
DECLARE
  v_admin uuid:=gen_random_uuid();
  v_person integer;
  v_personnel uuid;
  v_event bigint;
  v_tick bigint;
  v_linked_principal uuid:=gen_random_uuid();
  v_orphan_principal uuid:=gen_random_uuid();
  v_orphan_rejected boolean:=false;
  i integer;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES(v_admin,'saltwater-test','bp06-uncapped-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_admin,'recruitment_approver',v_admin);

  FOR i IN 1..2 LOOP
    v_person:=sw_people.create_person(
      'NPC','UncappedOfficer'||i,'BP06-UNCAPPED:PERSON:'||i,
      'simulation:npc-director','Create canonical NPC for uncapped personnel admission',NULL
    );
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
    ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_person,
        'BP06-UNCAPPED:APPOINT:'||i,
        jsonb_build_object('personnel_category','sworn_officer',
          'service_standing','established','authorised_by_principal_id',v_admin),
        'BP06-UNCAPPED:APPOINT:'||i
      FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'
      RETURNING event_id INTO v_event;
    v_personnel:=gen_random_uuid();
    INSERT INTO sw_police.personnel(
      personnel_id,person_id,service_number,service_standing,service_status,
      personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
    ) VALUES(
      v_personnel,v_person,'SWP-BP06-UNCAPPED-'||i,'established','active',
      'sworn_officer',NULL,v_tick,'BP06-UNCAPPED:AUTHORITY',v_event
    );
    IF (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>9999+i THEN
      RAISE EXCEPTION 'personnel admission % did not reconcile to expected count %',i,9999+i;
    END IF;
  END LOOP;

  INSERT INTO sw_auth.principal
    (principal_id,issuer,subject,principal_kind,person_id)
  VALUES(v_linked_principal,'saltwater-test','bp06-uncapped-linked-account','officer',v_person);
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES(v_linked_principal,'case_supervisor',v_admin);

  BEGIN
    INSERT INTO sw_auth.principal
      (principal_id,issuer,subject,principal_kind,person_id)
    VALUES(v_orphan_principal,'saltwater-test','bp06-uncapped-orphan-account','officer',2147483647);
    RAISE EXCEPTION 'orphan account unexpectedly passed canonical person foreign key';
  EXCEPTION WHEN foreign_key_violation THEN
    v_orphan_rejected:=true;
  END;

  IF NOT v_orphan_rejected
     OR (SELECT living_included FROM sw_people.population_counter WHERE singleton=1)<>10001
     OR (SELECT count(*) FROM sw_police.personnel WHERE service_number LIKE 'SWP-BP06-UNCAPPED-%')<>2
     OR (SELECT active_police_service_members FROM sw_people.population_summary)<>2 THEN
    RAISE EXCEPTION 'uncapped personnel population reconciliation failed';
  END IF;
END
$bp06_uncapped$;
ROLLBACK;
SELECT 'BP06 uncapped population acceptance passed' AS result;
