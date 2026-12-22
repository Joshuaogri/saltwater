-- BP06 core structural and integrity acceptance on disposable PostgreSQL only.
BEGIN;

INSERT INTO sw_police.personnel(
  personnel_id,person_id,personnel_category,service_classification,
  dossier_state,identity_link_state,created_tick,source_ref,created_by_ref
) VALUES
 ('00000000-0000-4000-8000-000000000001',1001,'sworn_officer','sworn','serving','verified',0,'test:personnel:1','test:fixture'),
 ('00000000-0000-4000-8000-000000000002',1002,'recruit','sworn','serving','verified',0,'test:personnel:2','test:fixture');

INSERT INTO sw_police.personnel_service_engagement(
  appointment_id,personnel_id,personnel_category,appointment_type,service_state,
  is_primary,effective_from_tick,source_ref
) VALUES
 ('10000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001',
  'sworn_officer','direct_entry','active',true,0,'test:appointment:1'),
 ('10000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000002',
  'recruit','recruit_entry','probationary',true,0,'test:appointment:2');

INSERT INTO sw_police.personnel_service_event(
  personnel_id,appointment_id,event_kind,new_state,effective_tick,actor_ref,source_ref,reason
) VALUES (
 '00000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000001',
 'appointed','active',0,'test:actor','test:service-event:1','Initial disposable fixture appointment'
);

INSERT INTO sw_police.service_number_history(
  personnel_id,service_number,event_kind,effective_tick,source_ref
) VALUES (
 '00000000-0000-4000-8000-000000000001','SW-TEST-0001','issued',0,'test:service-number:1'
);

INSERT INTO sw_police.personnel_supervision_link(
  supervision_link_id,supervisor_personnel_id,supervisee_personnel_id,
  relationship_type,effective_from_tick,authority_source,source_ref
) VALUES (
 '20000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000002',
 'recruit_supervisor',0,'test-authority','test:supervision:1'
);

INSERT INTO sw_police.personnel_file_reference(
  file_reference_id,personnel_id,section_code,record_owner,record_ref,
  classification,effective_tick,source_ref
) VALUES (
 '30000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000001',
 'SERVICE','BP06','TEST-RECORD-1','personnel',0,'test:file-reference:1'
);

DO $$
DECLARE blocked boolean;
BEGIN
  -- BP06 may lock the runtime singleton but must not mutate simulation state.
  SET LOCAL ROLE sw_police_personnel_owner;
  PERFORM singleton FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  blocked := false;
  BEGIN
    UPDATE sw_runtime.state SET world_tick=1 WHERE singleton=1;
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'BP06 personnel owner must not update runtime world_tick'; END IF;
  RESET ROLE;

  blocked := false;
  BEGIN
    INSERT INTO sw_police.personnel_service_engagement(
      appointment_id,personnel_id,personnel_category,appointment_type,service_state,
      is_primary,effective_from_tick,source_ref
    ) VALUES (
      '10000000-0000-4000-8000-000000000003',
      '00000000-0000-4000-8000-000000000001',
      'sworn_officer','rehire','active',true,1,'test:duplicate-primary'
    );
  EXCEPTION WHEN unique_violation THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'one-active-primary appointment guard failed'; END IF;

  blocked := false;
  BEGIN
    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      created_tick,source_ref,created_by_ref
    ) VALUES (
      '00000000-0000-4000-8000-000000000004',1003,'civilian_employee','sworn',0,
      'test:invalid-civilian-sworn','test:fixture'
    );
  EXCEPTION WHEN check_violation THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'civilian personnel must not receive sworn service classification'; END IF;

  blocked := false;
  BEGIN
    INSERT INTO sw_police.personnel(
      personnel_id,person_id,personnel_category,service_classification,
      created_tick,source_ref,created_by_ref
    ) VALUES (
      '00000000-0000-4000-8000-000000000003',9999,'sworn_officer','sworn',0,
      'test:unknown-person','test:fixture'
    );
  EXCEPTION WHEN foreign_key_violation THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'BP03 canonical person FK failed'; END IF;

  blocked := false;
  BEGIN
    UPDATE sw_police.personnel_service_event
       SET reason='tampered'
     WHERE source_ref='test:service-event:1';
  EXCEPTION WHEN raise_exception THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'service event append-only guard failed'; END IF;

  blocked := false;
  BEGIN
    DELETE FROM sw_police.service_number_history
     WHERE source_ref='test:service-number:1';
  EXCEPTION WHEN raise_exception THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'service-number history append-only guard failed'; END IF;

  blocked := false;
  BEGIN
    DELETE FROM sw_police.personnel
     WHERE personnel_id='00000000-0000-4000-8000-000000000001';
  EXCEPTION WHEN raise_exception THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'personnel identity no-delete guard failed'; END IF;

  blocked := false;
  BEGIN
    INSERT INTO sw_police.personnel_supervision_link(
      supervision_link_id,supervisor_personnel_id,supervisee_personnel_id,
      relationship_type,effective_from_tick,authority_source,source_ref
    ) VALUES (
      '20000000-0000-4000-8000-000000000002',
      '00000000-0000-4000-8000-000000000001',
      '00000000-0000-4000-8000-000000000001',
      'mentor',1,'test-authority','test:self-supervision'
    );
  EXCEPTION WHEN check_violation THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'self-supervision guard failed'; END IF;

  IF (SELECT service_number FROM sw_police.personnel
      WHERE personnel_id='00000000-0000-4000-8000-000000000001') <> 'SW-TEST-0001' THEN
    RAISE EXCEPTION 'service number history must update the personnel current-number projection';
  END IF;
  IF (SELECT count(*) FROM sw_police.personnel) <> 2
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement) <> 2
     OR (SELECT count(*) FROM sw_police.personnel_service_event) <> 1
     OR (SELECT count(*) FROM sw_police.service_number_history) <> 1
     OR (SELECT count(*) FROM sw_police.personnel_supervision_link) <> 1
     OR (SELECT count(*) FROM sw_police.personnel_file_reference) <> 1 THEN
    RAISE EXCEPTION 'BP06 fixture row-count reconciliation failed';
  END IF;
  IF (SELECT count(*) FROM sw_people.person) <> 3 THEN
    RAISE EXCEPTION 'BP06 changed BP03 canonical people';
  END IF;
END $$;

ROLLBACK;
