\set ON_ERROR_STOP on
BEGIN;
DO $bp06_at02$
DECLARE
  t bigint; v_admin uuid:=gen_random_uuid();
  v_person_id integer; v_personnel_id uuid:=gen_random_uuid();
  v_career_id uuid:=gen_random_uuid(); v_event_id bigint;
  v_rank_id uuid; v_investigator_post text; v_qualification_id bigint;
  v_replay_qualification_id bigint; v_post_appointment uuid;
  v_rejected boolean; v_service_appointment uuid;
BEGIN
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND state=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1 AND state=1;
  SELECT world_tick INTO STRICT t FROM sw_runtime.state WHERE singleton=1;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES (v_admin,'saltwater-test','bp06-at02-fixture-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES (v_admin,'recruitment_approver',v_admin);

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSON_CREATED'),clock_timestamp(),t,'person','BP06-AT02:PERSON','{"fixture":true}'::jsonb,'BP06-AT02:PERSON')
  RETURNING event_id INTO v_event_id;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('BP06','Eligibility-NPC',t,'BP06-AT02:PERSON',v_event_id) RETURNING person_id INTO v_person_id;
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'),clock_timestamp(),t,'person',v_person_id,'BP06-AT02:POP','{"life_status":1,"scope_status":1}'::jsonb,'BP06-AT02:POP')
  RETURNING event_id INTO v_event_id;
  INSERT INTO sw_people.population_state(person_id,life_status,scope_status,effective_tick,last_event_id,usual_resident,physically_present,active_police_service)
  VALUES (v_person_id,1,1,t,v_event_id,true,false,false);

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'),clock_timestamp(),t,'person',v_person_id,'BP06-AT02:APPOINT',jsonb_build_object('personnel_category','sworn_officer','service_standing','established','authorised_by_principal_id',v_admin),'BP06-AT02:APPOINT')
  RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.personnel(personnel_id,person_id,service_number,service_standing,service_status,personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id)
  VALUES (v_personnel_id,v_person_id,'SWP-BP06-AT02','established','active','sworn_officer',NULL,t,'BP06-AT02:FIXTURE',v_event_id);

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED'),clock_timestamp(),t,'person',v_person_id,'BP06-AT02:CAREER','{"career_stage":"established"}'::jsonb,'BP06-AT02:CAREER')
  RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_episode(career_id,player_id,personnel_id,episode_no,career_stage,career_status,started_tick,start_event_id)
  VALUES (v_career_id,NULL,v_personnel_id,1,'established','active',t,v_event_id);

  v_rank_id:=sw_police.assign_npc_initial_constable_rank(
    v_personnel_id,'CONSTABLE',t,'simulation:npc-career','simulation:npc-rank-authority',
    'Initial Constable rank for eligibility acceptance','Set initial rank',
    'BP06-AT02:RANK','bp06-at02-rank-0001'
  );
  SELECT appointment_id INTO STRICT v_service_appointment
  FROM sw_police.personnel_service_current WHERE personnel_id=v_personnel_id;

  SELECT post_id INTO STRICT v_investigator_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-INVESTIGATOR' AND post_status='vacant'
    AND authorised_tick<=t
    AND sw_police.authorised_post_occupancy_at_tick(post_id,t,NULL)='vacant'
  ORDER BY post_id LIMIT 1;

  -- A serving officer on leave is not eligible for a new operational appointment.
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'leave','BP06-AT02:LEAVE','simulation:personnel-availability','Place NPC on leave for eligibility test'
  );
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_personnel_id,v_investigator_post,'substantive',t,'simulation:npc-career',
      'simulation:npc-post-authority','Attempt appointment while on leave',
      'BP06-AT02:LEAVE-ATTEMPT','bp06-at02-leave-attempt'
    );
    RAISE EXCEPTION 'BP06 accepted appointment while personnel was on leave';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 accepted appointment while personnel was on leave' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'leave status did not block appointment'; END IF;
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'active','BP06-AT02:RETURN','simulation:personnel-availability','Return NPC from leave'
  );

  -- Active service alone is insufficient where the post requires a verified qualification.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_personnel_id,v_investigator_post,'substantive',t,'simulation:npc-career',
      'simulation:npc-post-authority','Attempt unqualified investigator appointment',
      'BP06-AT02:NO-QUAL','bp06-at02-no-qualification'
    );
    RAISE EXCEPTION 'BP06 accepted investigator appointment without qualification';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 accepted investigator appointment without qualification' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'missing qualification did not block appointment'; END IF;

  PERFORM sw_police.record_personnel_qualification_reference(
    v_personnel_id,'SWPS-QUAL-INVESTIGATIVE-PRACTICE','1.0','BP32:TRAINING-ISSUER',
    'unverified',t,NULL,'simulation:qualification-ingest','BP32:TRAINING-OUTCOME',
    'Qualification outcome is not yet verified','BP32:OUTCOME:UNVERIFIED','bp06-at02-unverified'
  );
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_personnel_id,v_investigator_post,'substantive',t,'simulation:npc-career',
      'simulation:npc-post-authority','Attempt appointment with unverified qualification',
      'BP06-AT02:UNVERIFIED','bp06-at02-unverified-appointment'
    );
    RAISE EXCEPTION 'BP06 accepted investigator appointment with unverified qualification';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 accepted investigator appointment with unverified qualification' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'unverified qualification did not block appointment'; END IF;

  v_qualification_id:=sw_police.record_personnel_qualification_reference(
    v_personnel_id,'SWPS-QUAL-INVESTIGATIVE-PRACTICE','1.0','BP32:TRAINING-ISSUER',
    'verified',t,NULL,'simulation:qualification-ingest','BP32:TRAINING-OUTCOME',
    'BP32 verified the required investigative practice outcome','BP32:OUTCOME:VERIFIED','bp06-at02-verified'
  );
  v_replay_qualification_id:=sw_police.record_personnel_qualification_reference(
    v_personnel_id,'SWPS-QUAL-INVESTIGATIVE-PRACTICE','1.0','BP32:TRAINING-ISSUER',
    'verified',t,NULL,'simulation:qualification-ingest','BP32:TRAINING-OUTCOME',
    'BP32 verified the required investigative practice outcome','BP32:OUTCOME:VERIFIED','bp06-at02-verified'
  );
  IF v_qualification_id<>v_replay_qualification_id
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.personnel_qualification_current
       WHERE personnel_id=v_personnel_id
         AND qualification_ref='SWPS-QUAL-INVESTIGATIVE-PRACTICE'
         AND verification_status='verified' AND currently_valid
     ) THEN
    RAISE EXCEPTION 'verified qualification reference or exact replay failed';
  END IF;

  v_post_appointment:=sw_police.appoint_npc_to_authorised_post(
    v_personnel_id,v_investigator_post,'substantive',t,'simulation:npc-career',
    'simulation:npc-post-authority','Appoint qualified active NPC to Investigator post',
    'BP06-AT02:QUALIFIED-APPOINT','bp06-at02-qualified-appointment'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.career_current_post
    WHERE career_id=v_career_id AND post_id=v_investigator_post
      AND position_id='SWPS-POS-INVESTIGATOR'
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE position_appointment_id=v_post_appointment
      AND personnel_id=v_personnel_id
  ) THEN
    RAISE EXCEPTION 'qualified NPC was not appointed to the required role';
  END IF;
END
$bp06_at02$;
ROLLBACK;
SELECT 'BP06-AT-02 active service and verified qualification role eligibility acceptance passed' AS result;
