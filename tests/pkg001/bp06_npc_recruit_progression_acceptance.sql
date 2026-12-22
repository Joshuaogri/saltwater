\set ON_ERROR_STOP on
BEGIN;
DO $bp06_at01$
DECLARE
  t bigint; v_admin uuid:=gen_random_uuid();
  sup_person integer; sup_personnel uuid:=gen_random_uuid();
  sup2_person integer; sup2_personnel uuid:=gen_random_uuid();
  supervisor_link_id text; supervisor_link_replay text;
  acting_link_id text; acting_link_replay text;
  recruit_person integer; pid uuid; cid uuid; svc text;
  stage_event bigint; stage_replay bigint; rank_id uuid; rank_replay uuid;
  replay_pid uuid; replay_cid uuid; replay_svc text;
  v_post_id text; v_position_id text; post_appointment uuid; ev bigint;
  v_invalid_post_id text:='SWPS-POST-NOT-AUTHORISED'; v_rejected boolean;
  v_post_count bigint; v_membership_count bigint; v_event_count bigint;
  v_personnel_count bigint; v_career_count bigint;
  v_access_session uuid:=gen_random_uuid(); v_access_grants bigint;
  v_pause_tick bigint; v_probation_start_tick bigint;
  v_probation_elapsed_before bigint; v_probation_elapsed_after bigint; v_pause_rejected boolean;
BEGIN
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND state=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1 AND state=1;
  SELECT world_tick INTO STRICT t FROM sw_runtime.state WHERE singleton=1;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES (v_admin,'saltwater-test','bp06-fixture-supervisor-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES (v_admin,'recruitment_approver',v_admin);

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSON_CREATED'),clock_timestamp(),t,'person','BP06-AT01:SUP:PERSON','{"fixture":true}'::jsonb,'BP06-AT01:SUP:PERSON')
  RETURNING event_id INTO ev;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('BP06','Supervisor',t,'BP06-AT01:SUP:PERSON',ev) RETURNING person_id INTO sup_person;
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'),clock_timestamp(),t,'person',sup_person,'BP06-AT01:SUP:POP','{"life_status":1,"scope_status":1}'::jsonb,'BP06-AT01:SUP:POP')
  RETURNING event_id INTO ev;
  INSERT INTO sw_people.population_state(person_id,life_status,scope_status,effective_tick,last_event_id,usual_resident,physically_present,active_police_service)
  VALUES (sup_person,1,1,t,ev,true,false,false);
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'),clock_timestamp(),t,'person',sup_person,'BP06-AT01:SUP:APPOINT',jsonb_build_object('personnel_category','sworn_officer','service_standing','established','authorised_by_principal_id',v_admin),'BP06-AT01:SUP:APPOINT')
  RETURNING event_id INTO ev;
  INSERT INTO sw_police.personnel(personnel_id,person_id,service_number,service_standing,service_status,personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id)
  VALUES (sup_personnel,sup_person,'SWP-BP06-AT01-S','established','active','sworn_officer',NULL,t,'BP06 test supervisor',ev);
  INSERT INTO sw_police.recruit_supervisor_authorisation(person_id,authorised_by_principal_id,authority_source,effective_tick)
  VALUES (sup_person,v_admin,'BP06 disposable test supervisor authority',t);

  -- CAREER-002: a missing canonical BP03 identity must fail before any
  -- personnel dossier, career episode or appointment event is written.
  SELECT count(*) INTO v_personnel_count FROM sw_police.personnel;
  SELECT count(*) INTO v_career_count FROM sw_police.career_episode;
  SELECT count(*) INTO v_event_count FROM sw_core.simulation_event
  WHERE idempotency_key LIKE 'BP07-CAREER-002:%';
  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.recruit_npc_officer(
      999999999,sup_person,'simulation:npc-recruitment','simulation:npc-personnel-authority',
      'Reject recruit without canonical BP03 identity','BP07-CAREER-002:REJECT',
      'bp07-career-002-missing-person-0001',v_admin
    );
    RAISE EXCEPTION 'CAREER-002 accepted recruit intake without a canonical person identity';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='CAREER-002 accepted recruit intake without a canonical person identity' THEN RAISE; END IF;
    IF SQLERRM<>'NPC recruit person identity does not exist' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR (SELECT count(*) FROM sw_police.personnel)<>v_personnel_count
     OR (SELECT count(*) FROM sw_police.career_episode)<>v_career_count
     OR (SELECT count(*) FROM sw_core.simulation_event
         WHERE idempotency_key LIKE 'BP07-CAREER-002:%')<>v_event_count
     OR EXISTS (SELECT 1 FROM sw_police.personnel WHERE person_id=999999999) THEN
    RAISE EXCEPTION 'CAREER-002 missing-identity rejection left a partial personnel, career or event record';
  END IF;

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSON_CREATED'),clock_timestamp(),t,'person','BP06-AT01:SUP2:PERSON','{"fixture":true}'::jsonb,'BP06-AT01:SUP2:PERSON')
  RETURNING event_id INTO ev;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('BP06','SupervisorTwo',t,'BP06-AT01:SUP2:PERSON',ev) RETURNING person_id INTO sup2_person;
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'),clock_timestamp(),t,'person',sup2_person,'BP06-AT01:SUP2:POP','{"life_status":1,"scope_status":1}'::jsonb,'BP06-AT01:SUP2:POP')
  RETURNING event_id INTO ev;
  INSERT INTO sw_people.population_state(person_id,life_status,scope_status,effective_tick,last_event_id,usual_resident,physically_present,active_police_service)
  VALUES (sup2_person,1,1,t,ev,true,false,false);
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'),clock_timestamp(),t,'person',sup2_person,'BP06-AT01:SUP2:APPOINT',jsonb_build_object('personnel_category','sworn_officer','service_standing','established','authorised_by_principal_id',v_admin),'BP06-AT01:SUP2:APPOINT')
  RETURNING event_id INTO ev;
  INSERT INTO sw_police.personnel(personnel_id,person_id,service_number,service_standing,service_status,personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id)
  VALUES (sup2_personnel,sup2_person,'SWP-BP06-AT01-S2','established','active','sworn_officer',NULL,t,'BP06 test second supervisor',ev);

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSON_CREATED'),clock_timestamp(),t,'person','BP06-AT01:RECRUIT:PERSON','{"fixture":true}'::jsonb,'BP06-AT01:RECRUIT:PERSON')
  RETURNING event_id INTO ev;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('BP06','Recruit',t,'BP06-AT01:RECRUIT:PERSON',ev) RETURNING person_id INTO recruit_person;
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'),clock_timestamp(),t,'person',recruit_person,'BP06-AT01:RECRUIT:POP','{"life_status":1,"scope_status":1}'::jsonb,'BP06-AT01:RECRUIT:POP')
  RETURNING event_id INTO ev;
  INSERT INTO sw_people.population_state(person_id,life_status,scope_status,effective_tick,last_event_id,usual_resident,physically_present,active_police_service)
  VALUES (recruit_person,1,1,t,ev,true,false,false);

  SELECT personnel_id,career_id,service_number INTO STRICT pid,cid,svc
  FROM sw_police.recruit_npc_officer(
    recruit_person,sup_person,'simulation:npc-recruitment','simulation:npc-personnel-authority',
    'Recruit eligible NPC into police service','BP06-AT01:NPC-RECRUIT','bp06-at01-npc-recruit-0001',
    v_admin
  );
  IF NOT EXISTS(SELECT 1 FROM sw_police.personnel_service_current WHERE personnel_id=pid AND service_standing='recruit' AND service_state='active')
     OR NOT EXISTS(SELECT 1 FROM sw_police.npc_career_episode WHERE career_id=cid AND career_stage='recruit')
     OR NOT EXISTS(SELECT 1 FROM sw_police.personnel_supervision_link WHERE supervisee_personnel_id=pid AND supervisor_personnel_id=sup_personnel AND relationship_type='recruit_supervisor') THEN
    RAISE EXCEPTION 'NPC recruit dossier, career or supervisor linkage failed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.personnel p
    JOIN sw_core.simulation_event e ON e.event_id=p.appointment_event_id
    WHERE p.personnel_id=pid
      AND e.attributes->>'authorised_by_principal_id'=v_admin::text
  ) THEN
    RAISE EXCEPTION 'NPC recruit appointment event did not preserve the authorising principal';
  END IF;

  -- CAREER-004: recruits are NPCs controlled by the NPC Director, not
  -- separately authenticated principals with direct BP42 powers.
  SELECT count(*) INTO v_access_grants
  FROM sw_auth.matching_permission_grants(
    v_access_session,'read_case','case/BP07-RECRUIT','career',clock_timestamp()
  );
  IF EXISTS (
       SELECT 1 FROM sw_auth.principal
       WHERE subject='npc:person:'||recruit_person::text
     )
     OR EXISTS (
       SELECT 1 FROM sw_auth.session s
       JOIN sw_auth.principal p ON p.principal_id=s.principal_id
       WHERE p.subject='npc:person:'||recruit_person::text AND s.status='active'
     )
     OR EXISTS (
       SELECT 1 FROM sw_auth.permission_grant g
       JOIN sw_auth.principal p ON p.principal_id=g.principal_id
       WHERE p.subject='npc:person:'||recruit_person::text AND g.effect='allow'
     )
     OR v_access_grants<>0 THEN
    RAISE EXCEPTION 'CAREER-004 recruit unexpectedly has an individual principal, session or BP42 permission grant';
  END IF;

  stage_event:=sw_police.advance_npc_career_stage(cid,'recruit','probationary','simulation:npc-career','simulation:npc-career-authority','Entered probation','BP06-AT01:PROBATION','bp06-at01-probation-0001');
  stage_replay:=sw_police.advance_npc_career_stage(cid,'recruit','probationary','simulation:npc-career','simulation:npc-career-authority','Entered probation','BP06-AT01:PROBATION','bp06-at01-probation-0001');
  IF stage_event<>stage_replay
     OR NOT EXISTS(SELECT 1 FROM sw_police.personnel_service_current WHERE personnel_id=pid AND service_state='probationary' AND service_standing='recruit')
     OR NOT EXISTS(SELECT 1 FROM sw_police.npc_career_episode WHERE career_id=cid AND career_stage='probationary') THEN
    RAISE EXCEPTION 'NPC probation progression or exact replay failed';
  END IF;

  -- CAREER-005: probation elapsed time is derived from BP37 world ticks.
  -- Pausing the simulation freezes that elapsed time and blocks progression.
  SELECT max(effective_tick) INTO STRICT v_probation_start_tick
  FROM sw_police.career_event
  WHERE career_id=cid AND event_kind='probation_reviewed';
  SELECT world_tick INTO STRICT v_pause_tick FROM sw_runtime.state WHERE singleton=1;
  v_probation_elapsed_before:=v_pause_tick-v_probation_start_tick;
  UPDATE sw_runtime.state SET state=3 WHERE singleton=1 AND state=2;
  v_pause_rejected:=false;
  BEGIN
    PERFORM sw_police.advance_npc_career_stage(
      cid,'probationary','established','simulation:npc-career',
      'simulation:npc-career-authority','Attempt confirmation while simulation paused',
      'BP06-AT01:PAUSED-CONFIRM','bp06-at01-paused-confirm-0001'
    );
    RAISE EXCEPTION 'CAREER-005 advanced probation while the simulation was paused';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='CAREER-005 advanced probation while the simulation was paused' THEN RAISE; END IF;
    IF SQLERRM<>'NPC career progression requires a running, player-present simulation' THEN RAISE; END IF;
    v_pause_rejected:=true;
  END;
  SELECT world_tick-v_probation_start_tick INTO STRICT v_probation_elapsed_after
  FROM sw_runtime.state WHERE singleton=1;
  IF NOT v_pause_rejected
     OR (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>v_pause_tick
     OR v_probation_elapsed_after<>v_probation_elapsed_before
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.npc_career_episode
       WHERE career_id=cid AND career_stage='probationary'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.career_event
       WHERE career_id=cid AND source_ref='BP06-AT01:PAUSED-CONFIRM'
     ) THEN
    RAISE EXCEPTION 'CAREER-005 probation elapsed ticks or stage advanced while paused';
  END IF;
  UPDATE sw_runtime.state SET state=2 WHERE singleton=1 AND state=3;
  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1 AND state=2;
  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1 AND state=2;
  SELECT world_tick INTO STRICT t FROM sw_runtime.state WHERE singleton=1;
  IF t-v_probation_start_tick<>v_probation_elapsed_before+2 THEN
    RAISE EXCEPTION 'CAREER-005 probation elapsed ticks did not resume with the running BP37 clock';
  END IF;

  -- CAREER-006/007: elapsed simulation time alone cannot confirm probation.
  -- A current, evidence-referenced NPC Director review is mandatory.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.advance_npc_career_stage(
      cid,'probationary','established','simulation:npc-career',
      'simulation:npc-career-authority','Attempt confirmation without required review',
      'BP06-AT01:CONFIRM-WITHOUT-REVIEW','bp06-at01-confirm-no-review-0001'
    );
    RAISE EXCEPTION 'CAREER-006 confirmed probation without a required review';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='CAREER-006 confirmed probation without a required review' THEN RAISE; END IF;
    IF SQLERRM<>'NPC probation confirmation requires an authorised, evidence-referenced probation review' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.npc_career_episode
       WHERE career_id=cid AND career_stage='probationary'
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.career_event
       WHERE career_id=cid AND event_kind='probation_confirmed'
     ) THEN
    RAISE EXCEPTION 'CAREER-007 elapsed time alone automatically confirmed probation';
  END IF;

  PERFORM sw_police.record_npc_probation_review(
    cid,t,'BP07:AT01:PROBATION:ASSESSMENT',
    'NPC Director reviewed the required probation evidence and approved confirmation.',
    'BP07:PROBATION-REVIEW:AT01:CONFIRM',
    'bp07-at01-probation-review-0001'
  );
  PERFORM sw_police.advance_npc_career_stage(
    cid,'probationary','established','simulation:npc-career',
    'simulation:npc-career-authority','Passed probation after required NPC Director review',
    'BP06-AT01:CONFIRM','bp06-at01-confirm-0001'
  );
  IF NOT EXISTS(SELECT 1 FROM sw_police.personnel_service_current WHERE personnel_id=pid AND service_state='active' AND service_standing='established')
     OR NOT EXISTS(SELECT 1 FROM sw_police.npc_career_episode WHERE career_id=cid AND career_stage='established') THEN
    RAISE EXCEPTION 'probation confirmation did not synchronise personnel and career stage';
  END IF;

  supervisor_link_id:=sw_police.change_personnel_supervisor(
    pid,sup2_personnel,'recruit_supervisor',t+1,
    'simulation:npc-personnel-authority',v_admin,'BP06-AT01:SUPERVISOR-CHANGE'
  );
  supervisor_link_replay:=sw_police.change_personnel_supervisor(
    pid,sup2_personnel,'recruit_supervisor',t+1,
    'simulation:npc-personnel-authority',v_admin,'BP06-AT01:SUPERVISOR-CHANGE'
  );
  IF supervisor_link_replay<>supervisor_link_id
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.personnel_supervision_link
       WHERE supervisee_personnel_id=pid AND supervisor_personnel_id=sup_personnel
         AND relationship_type='recruit_supervisor'
         AND effective_from_tick<=t AND (effective_to_tick IS NULL OR effective_to_tick>=t)
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.personnel_supervision_link
       WHERE supervisee_personnel_id=pid AND supervisor_personnel_id=sup2_personnel
         AND relationship_type='recruit_supervisor'
         AND effective_from_tick<=t+1 AND (effective_to_tick IS NULL OR effective_to_tick>=t+1)
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.personnel_supervision_link
       WHERE supervisee_personnel_id=pid AND supervisor_personnel_id=sup_personnel
         AND relationship_type='recruit_supervisor' AND effective_to_tick=t
     ) THEN
    RAISE EXCEPTION 'BP06 supervisor change did not preserve old link, create new effective link or replay exactly';
  END IF;

  acting_link_id:=sw_police.appoint_temporary_acting_supervisor(
    pid,sup_personnel,t+2,t+4,
    'simulation:npc-personnel-authority',v_admin,'BP06-AT01:ACTING-SUPERVISOR'
  );
  acting_link_replay:=sw_police.appoint_temporary_acting_supervisor(
    pid,sup_personnel,t+2,t+4,
    'simulation:npc-personnel-authority',v_admin,'BP06-AT01:ACTING-SUPERVISOR'
  );
  IF acting_link_replay<>acting_link_id
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.personnel_supervision_link
       WHERE supervision_link_id=acting_link_id
         AND supervisee_personnel_id=pid
         AND supervisor_personnel_id=sup_personnel
         AND relationship_type='acting_supervisor'
         AND effective_from_tick=t+2 AND effective_to_tick=t+3
     )
     OR EXISTS (
       SELECT 1 FROM sw_police.personnel_supervision_link
       WHERE supervisee_personnel_id=pid
         AND relationship_type='acting_supervisor'
         AND effective_from_tick<=t+4
         AND (effective_to_tick IS NULL OR effective_to_tick>=t+4)
     ) THEN
    RAISE EXCEPTION 'BP06 acting supervisor appointment, exact replay or automatic expiry failed';
  END IF;

  BEGIN
    PERFORM sw_police.appoint_temporary_acting_supervisor(
      pid,sup2_personnel,t+3,t+5,
      'simulation:npc-personnel-authority',v_admin,'BP06-AT01:ACTING-SUPERVISOR-OVERLAP'
    );
    RAISE EXCEPTION 'BP06 accepted overlapping acting supervisor appointments';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 accepted overlapping acting supervisor appointments' THEN RAISE; END IF;
  END;

  SELECT personnel_id,career_id,service_number INTO STRICT replay_pid,replay_cid,replay_svc
  FROM sw_police.recruit_npc_officer(
    recruit_person,sup_person,'simulation:npc-recruitment','simulation:npc-personnel-authority',
    'Recruit eligible NPC into police service','BP06-AT01:NPC-RECRUIT','bp06-at01-npc-recruit-0001',
    v_admin
  );
  IF replay_pid<>pid OR replay_cid<>cid OR replay_svc<>svc THEN
    RAISE EXCEPTION 'NPC recruitment exact replay did not return the original personnel and career identities';
  END IF;

  rank_id:=sw_police.assign_npc_initial_constable_rank(pid,'CONSTABLE',t,'simulation:npc-career','simulation:npc-rank-authority','Initial Constable rank after probation','Assign initial rank','BP06-AT01:RANK','bp06-at01-rank-0001');
  rank_replay:=sw_police.assign_npc_initial_constable_rank(
    pid,'CONSTABLE',t,'simulation:npc-career','simulation:npc-rank-authority',
    'Initial Constable rank after probation','Assign initial rank',
    'BP06-AT01:RANK','bp06-at01-rank-0001'
  );
  IF rank_replay<>rank_id THEN
    RAISE EXCEPTION 'initial Constable rank exact replay returned a different assignment';
  END IF;
  BEGIN
    PERFORM sw_police.assign_npc_initial_constable_rank(pid,'SERGEANT',t,'simulation:npc-career','simulation:npc-rank-authority','Invalid senior entry rank','Must not bypass promotion','BP06-AT01:BAD-RANK','bp06-at01-bad-rank-0001');
    RAISE EXCEPTION 'BP06 accepted direct initial Sergeant rank';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 accepted direct initial Sergeant rank' THEN RAISE; END IF;
  END;

  SELECT ap.post_id,ap.position_id INTO STRICT v_post_id,v_position_id
  FROM sw_police.authorised_post ap
  WHERE ap.position_id='SWPS-POS-PATROL' AND ap.post_status='vacant'
    AND ap.authorised_tick<=t
    AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,t,NULL)='vacant'
  ORDER BY ap.post_id LIMIT 1;
  -- Patrol has an explicit opening Constable-entry policy in BP08-0247.
  -- Retain a disposable fallback only when this test is run against an older
  -- foundation without that policy.
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_policy
    WHERE position_id=v_position_id
      AND effective_from_tick<=t
      AND (effective_to_tick IS NULL OR effective_to_tick>=t)
  ) THEN
    INSERT INTO sw_police.position_qualification_policy(
      position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
    ) VALUES (
      v_position_id,'not_required',t,'BP06-AT01:TEST-ONLY',
      'BP06-AT01:TEST:PATROL-NO-EXTRA-QUALIFICATION',
      'Disposable recruit-to-post integration fixture only; no production policy decision.'
    );
  END IF;


  -- CAREER-003: a rank-qualified NPC still cannot be appointed to a post
  -- absent from BP05's authorised establishment.
  SELECT count(*) INTO v_post_count FROM sw_police.career_post_appointment
  WHERE career_id=cid;
  SELECT count(*) INTO v_membership_count FROM sw_police.unit_membership
  WHERE personnel_id=pid;
  SELECT count(*) INTO v_event_count FROM sw_core.simulation_event
  WHERE idempotency_key='bp07-career-003-no-establishment-0001';
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      pid,v_invalid_post_id,'substantive',t,'simulation:npc-career',
      'simulation:npc-post-authority','Reject appointment without authorised establishment',
      'BP07-CAREER-003:NO-ESTABLISHMENT','bp07-career-003-no-establishment-0001'
    );
    RAISE EXCEPTION 'CAREER-003 accepted appointment without an authorised establishment post';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='CAREER-003 accepted appointment without an authorised establishment post' THEN RAISE; END IF;
    IF SQLERRM<>'unknown authorised post' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR (SELECT count(*) FROM sw_police.career_post_appointment WHERE career_id=cid)<>v_post_count
     OR (SELECT count(*) FROM sw_police.unit_membership WHERE personnel_id=pid)<>v_membership_count
     OR EXISTS (SELECT 1 FROM sw_core.simulation_event
                WHERE idempotency_key='bp07-career-003-no-establishment-0001')
     OR EXISTS (SELECT 1 FROM sw_police.career_current_post WHERE career_id=cid) THEN
    RAISE EXCEPTION 'CAREER-003 unauthorised establishment rejection left a partial appointment, membership or event';
  END IF;
  post_appointment:=sw_police.appoint_npc_to_authorised_post(
    pid,v_post_id,'substantive',t,'simulation:npc-career','simulation:npc-post-authority',
    'Appoint established NPC Constable to Patrol','BP06-AT01:POST','bp06-at01-post-0001'
  );

  IF NOT EXISTS(SELECT 1 FROM sw_police.personnel_service_current WHERE personnel_id=pid AND service_state='active' AND service_standing='established')
     OR NOT EXISTS(SELECT 1 FROM sw_police.npc_career_episode WHERE career_id=cid AND career_stage='established')
     OR NOT EXISTS(SELECT 1 FROM sw_police.career_current_rank WHERE career_id=cid AND rank_code='CONSTABLE' AND assignment_type='substantive')
     OR NOT EXISTS(SELECT 1 FROM sw_police.career_current_post WHERE career_id=cid AND post_id=v_post_id AND position_id=v_position_id)
     OR NOT EXISTS(SELECT 1 FROM sw_police.career_post_appointment WHERE position_appointment_id=post_appointment AND career_id=cid AND post_id=v_post_id AND position_id=v_position_id) THEN
    RAISE EXCEPTION 'NPC personnel and career current views disagree after recruit-to-post progression';
  END IF;
  IF (SELECT count(*) FROM sw_police.personnel_service_event WHERE personnel_id=pid AND event_kind IN ('appointed','service_state_changed'))<>3
     OR (SELECT count(*) FROM sw_police.career_event WHERE career_id=cid AND event_kind IN ('career_opened','probation_reviewed','probation_confirmed','rank_assigned','post_appointed'))<>6
     OR (SELECT count(*) FROM sw_police.unit_membership WHERE position_appointment_id=post_appointment AND unit_id='SWPS-UNIT-PATROL')<>1 THEN
    RAISE EXCEPTION 'NPC service, career, rank, post or unit membership history is incomplete';
  END IF;
  IF has_function_privilege(
       'sw_game_readonly',
       'sw_police.assign_npc_initial_constable_rank(uuid,text,bigint,text,text,text,text,text,text)',
       'EXECUTE')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_police.assign_npc_initial_constable_rank(uuid,text,bigint,text,text,text,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'initial NPC rank writer privileges are not correctly scoped';
  END IF;
END
$bp06_at01$;
ROLLBACK;
SELECT 'BP06-AT-01 NPC recruit-to-established personnel, Constable rank and authorised post lifecycle acceptance passed' AS result;
