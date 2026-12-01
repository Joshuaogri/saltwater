\set ON_ERROR_STOP on
BEGIN;
DO $bp06_at01$
DECLARE
  v_tick bigint;
  v_person_id integer;
  v_personnel_id uuid:=gen_random_uuid();
  v_career_id uuid:=gen_random_uuid();
  v_rank_assignment_id uuid;
  v_rank_replay_id uuid;
  v_post_id text;
  v_position_id text;
  v_appointment_id uuid;
  v_event_id bigint;
  v_replay_event_id bigint;
  v_rank_code text:='CONSTABLE';
  v_rejected boolean:=false;
BEGIN
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND state=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1 AND state=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSON_CREATED'),
    clock_timestamp(),v_tick,'person','BP06-AT01:PERSON',
    jsonb_build_object('npc_fixture',true),'BP06-AT01:PERSON'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('BP06','Acceptance-NPC',v_tick,'BP06-AT01:PERSON',v_event_id)
  RETURNING person_id INTO v_person_id;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'),
    clock_timestamp(),v_tick,'person',v_person_id,'BP06-AT01:POPULATION',
    jsonb_build_object('life_status',1,'scope_status',1),'BP06-AT01:POPULATION'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service
  ) VALUES (v_person_id,1,1,v_tick,v_event_id,false);

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'),
    clock_timestamp(),v_tick,'person',v_person_id,'BP06-AT01:APPOINTMENT',
    jsonb_build_object('personnel_category','sworn_officer','service_standing','established'),
    'BP06-AT01:APPOINTMENT'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,
    appointment_source,appointment_event_id
  ) VALUES (
    v_personnel_id,v_person_id,'SWP-BP06-AT01-001','established','active',
    'sworn_officer',NULL,v_tick,'BP06 consolidated acceptance',v_event_id
  );

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED'),
    clock_timestamp(),v_tick,'person',v_person_id,'BP06-AT01:CAREER',
    jsonb_build_object('career_id',v_career_id,'career_stage','established','npc_fixture',true),
    'BP06-AT01:CAREER'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,
    started_tick,start_event_id
  ) VALUES (
    v_career_id,NULL,v_personnel_id,1,'established','active',v_tick,v_event_id
  );

  BEGIN
    PERFORM sw_police.assign_npc_initial_constable_rank(
      v_personnel_id,'SERGEANT',v_tick,
      'test:bp06-at01','test:bp06-at01-authority',
      'Invalid initial senior rank decision',
      'An NPC cannot enter service directly at Sergeant through the initial-rank pathway',
      'BP06-AT01:INVALID-RANK','bp06-at01-invalid-rank-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM sw_police.career_rank_assignment
    WHERE personnel_id=v_personnel_id
  ) THEN
    RAISE EXCEPTION 'BP06 initial-rank pathway must reject a non-Constable rank without creating history';
  END IF;

  v_rank_assignment_id:=sw_police.assign_npc_initial_constable_rank(
    v_personnel_id,v_rank_code,v_tick,
    'test:bp06-at01','test:bp06-at01-authority',
    'BP06-AT01 initial substantive rank decision',
    'Assign the initial substantive constable rank to the established NPC career',
    'BP06-AT01:RANK','bp06-at01-rank-0001'
  );
  v_rank_replay_id:=sw_police.assign_npc_initial_constable_rank(
    v_personnel_id,v_rank_code,v_tick,
    'test:bp06-at01','test:bp06-at01-authority',
    'BP06-AT01 initial substantive rank decision',
    'Assign the initial substantive constable rank to the established NPC career',
    'BP06-AT01:RANK','bp06-at01-rank-0001'
  );
  IF v_rank_assignment_id<>v_rank_replay_id THEN
    RAISE EXCEPTION 'BP06 initial rank assignment exact replay returned a different assignment';
  END IF;

  SELECT ap.post_id,ap.position_id INTO STRICT v_post_id,v_position_id
  FROM sw_police.authorised_post ap
  WHERE ap.position_id='SWPS-POS-PATROL'
    AND ap.post_status='vacant'
    AND ap.authorised_tick<=v_tick
    AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,v_tick,NULL)='vacant'
  ORDER BY ap.post_id LIMIT 1;

  v_appointment_id:=sw_police.appoint_npc_to_authorised_post(
    v_personnel_id,v_post_id,'substantive',v_tick,
    'test:bp06-at01','test:bp06-at01-post-authority',
    'Appoint the established NPC Constable to a vacant authorised Patrol post',
    'BP06-AT01:POST','bp06-at01-post-0001'
  );

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.personnel_service_current s
    WHERE s.personnel_id=v_personnel_id AND s.person_id=v_person_id
      AND s.service_state='active' AND s.service_standing='established'
      AND s.personnel_category='sworn_officer'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_police.npc_career_episode c
    WHERE c.career_id=v_career_id AND c.personnel_id=v_personnel_id
      AND c.career_stage='established' AND c.career_status='active'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_police.career_current_rank r
    WHERE r.career_id=v_career_id AND r.rank_code=v_rank_code
      AND r.assignment_type='substantive'
  ) OR NOT EXISTS (
    SELECT 1 FROM sw_police.career_current_post p
    WHERE p.career_id=v_career_id AND p.position_appointment_id=v_appointment_id
      AND p.post_id=v_post_id AND p.position_id=v_position_id
  ) THEN
    RAISE EXCEPTION 'BP06 personnel and career current views do not agree after NPC rank/post progression';
  END IF;

  IF (SELECT count(*) FROM sw_police.personnel_service_event
      WHERE personnel_id=v_personnel_id AND event_kind='appointed')<>1
     OR (SELECT count(*) FROM sw_police.career_event
         WHERE career_id=v_career_id AND event_kind IN ('career_opened','rank_assigned','post_appointed'))<>3
     OR (SELECT count(*) FROM sw_police.unit_membership
         WHERE position_appointment_id=v_appointment_id AND unit_id='SWPS-UNIT-PATROL')<>1 THEN
    RAISE EXCEPTION 'BP06 personnel, career, rank, post or BP08 membership history is incomplete';
  END IF;

  IF has_function_privilege(
       'sw_game_readonly',
       'sw_police.assign_npc_initial_constable_rank(uuid,text,bigint,text,text,text,text,text,text)',
       'EXECUTE')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_police.assign_npc_initial_constable_rank(uuid,text,bigint,text,text,text,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'NPC rank assignment writer privileges are not correctly scoped';
  END IF;
END
$bp06_at01$;
ROLLBACK;
SELECT 'BP06-AT-01 NPC personnel, substantive rank and authorised post lifecycle acceptance passed' AS result;
