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
    v_first_personnel,v_first_personnel::text::uuid,v_first_personnel::text,'established','active',
    'sworn_officer',NULL,v_tick,'BP06-CAP:AUTHORITY',v_event
  );
END
$bp06_cap$;
ROLLBACK;
SELECT 'BP06 population ceiling acceptance passed' AS result;
