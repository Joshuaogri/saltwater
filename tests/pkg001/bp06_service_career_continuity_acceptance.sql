-- BP07 re-entry explicitly receives no automatic prior-service credit.
\set ON_ERROR_STOP on
BEGIN;
DO $bp06_at03$
DECLARE
  v_tick bigint;
  v_admin uuid:=gen_random_uuid();
  v_person_id integer;
  v_personnel_id uuid:=gen_random_uuid();
  v_career_id uuid:=gen_random_uuid();
  v_event_id bigint;
  v_service_appointment uuid;
  v_rank_assignment_id uuid;
  v_eligibility_snapshot_id uuid;
  v_eligibility_snapshot_replay uuid;
  v_eligibility_criteria jsonb:='[{"criterion_code":"BP07-POLICY-EVIDENCE-01","outcome":"not_assessed","evidence_refs":["fixture:evidence:01"],"reason":"Policy threshold intentionally not supplied by this fixture"}]'::jsonb;
  v_rank_before text;
  v_post_count_before integer;
  v_vacant_post_count_before integer;
  v_old_post text;
  v_new_post text;
  v_old_appointment uuid;
  v_new_appointment uuid;
  v_rank_replay uuid;
  v_transfer_replay uuid;
  v_acting_rank_assignment_id uuid;
  v_acting_rank_replay uuid;
  v_acting_end_event bigint;
  v_acting_end_replay bigint;
  v_old_service_number text;
  v_new_service_number text:='SWP-BP06-AT03-REPLACED';
  v_service_number_replay text;
  v_rejected boolean:=false;
  v_living_before integer;
  v_living_after integer;
  v_rehire_appointment uuid:=gen_random_uuid();
  v_rehire_replay uuid;
  v_service_number_before text;
  v_separation_event_id bigint;
  v_correction_id uuid;
  v_correction_replay uuid;
  v_career_close_event_id bigint;
  v_career_close_replay bigint;
  v_reentry_career_id uuid;
  v_permission_grant_snapshot_before text;
  v_principal_role_snapshot_before text;
BEGIN
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND state=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1 AND state=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES (v_admin,'saltwater-test','bp06-at03-fixture-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES (v_admin,'recruitment_approver',v_admin);

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSON_CREATED'),clock_timestamp(),v_tick,'person','BP06-AT03:PERSON','{"fixture":true}'::jsonb,'BP06-AT03:PERSON')
  RETURNING event_id INTO v_event_id;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('BP06','Continuity-NPC',v_tick,'BP06-AT03:PERSON',v_event_id)
  RETURNING person_id INTO v_person_id;

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'),clock_timestamp(),v_tick,'person',v_person_id,'BP06-AT03:POP','{"life_status":1,"scope_status":1}'::jsonb,'BP06-AT03:POP')
  RETURNING event_id INTO v_event_id;
  INSERT INTO sw_people.population_state(person_id,life_status,scope_status,effective_tick,last_event_id,usual_resident,physically_present,active_police_service)
  VALUES (v_person_id,1,1,v_tick,v_event_id,true,false,false);

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'),clock_timestamp(),v_tick,'person',v_person_id,'BP06-AT03:APPOINT',jsonb_build_object('personnel_category','sworn_officer','service_standing','established','authorised_by_principal_id',v_admin),'BP06-AT03:APPOINT')
  RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.personnel(personnel_id,person_id,service_number,service_standing,service_status,personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id)
  VALUES (v_personnel_id,v_person_id,'SWP-BP06-AT03','established','active','sworn_officer',NULL,v_tick,'BP06-AT03:FIXTURE',v_event_id);

  SELECT appointment_id INTO STRICT v_service_appointment
  FROM sw_police.personnel_service_current
  WHERE personnel_id=v_personnel_id;
  SELECT service_number INTO STRICT v_old_service_number
  FROM sw_police.personnel WHERE personnel_id=v_personnel_id;

  IF sw_police.replace_personnel_service_number(
    v_personnel_id,v_new_service_number,v_tick,
    'simulation:personnel-admin','simulation:personnel-number-authority',
    'Replace NPC service number while preserving its historical identity',
    'BP06-AT03:SERVICE-NUMBER-CHANGE','bp06-at03-service-number-change-0001'
  )<>v_new_service_number THEN
    RAISE EXCEPTION 'service-number replacement returned an unexpected value';
  END IF;
  v_service_number_replay:=sw_police.replace_personnel_service_number(
    v_personnel_id,v_new_service_number,v_tick,
    'simulation:personnel-admin','simulation:personnel-number-authority',
    'Replace NPC service number while preserving its historical identity',
    'BP06-AT03:SERVICE-NUMBER-CHANGE','bp06-at03-service-number-change-0001'
  );
  IF v_service_number_replay<>v_new_service_number
     OR (SELECT service_number FROM sw_police.personnel WHERE personnel_id=v_personnel_id)<>v_new_service_number
     OR NOT EXISTS(SELECT 1 FROM sw_police.service_number_history
                   WHERE personnel_id=v_personnel_id AND service_number=v_old_service_number AND event_kind='issued')
     OR NOT EXISTS(SELECT 1 FROM sw_police.service_number_history
                   WHERE personnel_id=v_personnel_id AND service_number=v_new_service_number AND event_kind='changed')
     OR (SELECT count(*) FROM sw_police.personnel_service_event
         WHERE personnel_id=v_personnel_id AND event_kind='service_number_changed')<>1 THEN
    RAISE EXCEPTION 'service-number replacement did not preserve the old reserved number and one immutable change event';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.replace_personnel_service_number(
      v_personnel_id,v_old_service_number,v_tick,
      'simulation:personnel-admin','simulation:personnel-number-authority',
      'Attempt to reuse a previously issued service number',
      'BP06-AT03:SERVICE-NUMBER-REUSE','bp06-at03-service-number-reuse-0001'
    );
    RAISE EXCEPTION 'previously issued service number was reused';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='previously issued service number was reused' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'previous service number reuse was not rejected'; END IF;

  IF has_function_privilege('sw_game_readonly',
       'sw_police.replace_personnel_service_number(uuid,text,bigint,text,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.replace_personnel_service_number(uuid,text,bigint,text,text,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'service-number replacement writer privileges are not correctly scoped';
  END IF;

  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES ((SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED'),clock_timestamp(),v_tick,'person',v_person_id,'BP06-AT03:CAREER','{"career_stage":"established"}'::jsonb,'BP06-AT03:CAREER')
  RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_episode(career_id,player_id,personnel_id,episode_no,career_stage,career_status,started_tick,start_event_id)
  VALUES (v_career_id,NULL,v_personnel_id,1,'established','active',v_tick,v_event_id);

  v_rank_assignment_id:=sw_police.assign_npc_initial_constable_rank(
    v_personnel_id,'CONSTABLE',v_tick,'simulation:npc-career','simulation:npc-rank-authority',
    'Initial Constable rank for continuity acceptance','Set initial rank',
    'BP06-AT03:RANK','bp06-at03-rank-0001'
  );

  -- CAREER-009: an eligibility evidence snapshot is not a promotion decision.
  SELECT rank_code INTO STRICT v_rank_before
  FROM sw_police.career_current_rank WHERE career_id=v_career_id;
  SELECT count(*) INTO v_post_count_before
  FROM sw_police.career_post_appointment WHERE career_id=v_career_id;
  SELECT count(*) INTO v_vacant_post_count_before
  FROM sw_police.authorised_post
  WHERE post_status='vacant'
    AND sw_police.authorised_post_occupancy_at_tick(post_id,v_tick,NULL)='vacant';

  v_eligibility_snapshot_id:=sw_police.record_npc_eligibility_snapshot(
    v_personnel_id,'SERGEANT',NULL,v_tick,'BP07-POLICY-REF:FIXTURE-V1',
    v_eligibility_criteria,'simulation:eligibility-assessor',
    'simulation:eligibility-authority',
    'Evidence-only acceptance; no eligibility conclusion inferred',
    'BP07:CAREER-009:SNAPSHOT','bp07-career-009-snapshot-0001'
  );
  v_eligibility_snapshot_replay:=sw_police.record_npc_eligibility_snapshot(
    v_personnel_id,'SERGEANT',NULL,v_tick,'BP07-POLICY-REF:FIXTURE-V1',
    v_eligibility_criteria,'simulation:eligibility-assessor',
    'simulation:eligibility-authority',
    'Evidence-only acceptance; no eligibility conclusion inferred',
    'BP07:CAREER-009:SNAPSHOT','bp07-career-009-snapshot-0001'
  );
  IF v_eligibility_snapshot_id<>v_eligibility_snapshot_replay
     OR (SELECT count(*) FROM sw_police.career_eligibility_snapshot
         WHERE eligibility_snapshot_id=v_eligibility_snapshot_id)<>1
     OR (SELECT rank_code FROM sw_police.career_current_rank
         WHERE career_id=v_career_id)<>v_rank_before
     OR (SELECT count(*) FROM sw_police.career_post_appointment
         WHERE career_id=v_career_id)<>v_post_count_before
     OR (SELECT count(*) FROM sw_police.authorised_post
         WHERE post_status='vacant'
           AND sw_police.authorised_post_occupancy_at_tick(post_id,v_tick,NULL)='vacant')
        <>v_vacant_post_count_before
     OR EXISTS(SELECT 1 FROM sw_core.simulation_event
               WHERE idempotency_key='bp07-career-009-snapshot-0001'
                 AND event_type_id=(SELECT event_type_id FROM sw_core.event_type
                                    WHERE event_code='CAREER_PROMOTION_DECIDED')) THEN
    RAISE EXCEPTION 'eligibility snapshot replay changed career/post/vacancy state or emitted a promotion decision';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_npc_eligibility_snapshot(
      v_personnel_id,'SERGEANT',NULL,v_tick,'BP07-POLICY-REF:FIXTURE-V1',
      '[{"criterion_code":"different","outcome":"met","evidence_refs":[],"reason":"Conflicting replay"}]'::jsonb,
      'simulation:eligibility-assessor','simulation:eligibility-authority',
      'Conflicting assessment','BP07:CAREER-009:CONFLICT',
      'bp07-career-009-snapshot-0001'
    );
    RAISE EXCEPTION 'eligibility snapshot accepted a conflicting idempotency replay';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='eligibility snapshot accepted a conflicting idempotency replay' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'eligibility snapshot conflicting replay was not rejected'; END IF;

  IF has_function_privilege('sw_game_readonly',
       'sw_police.record_npc_eligibility_snapshot(uuid,text,text,bigint,text,jsonb,text,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.record_npc_eligibility_snapshot(uuid,text,text,bigint,text,jsonb,text,text,text,text,text)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.career_eligibility_snapshot','SELECT') THEN
    RAISE EXCEPTION 'eligibility snapshot writer or table privacy boundary is incorrectly scoped';
  END IF;


  SELECT post_id INTO STRICT v_old_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-PATROL' AND post_status='vacant'
    AND authorised_tick<=v_tick
    AND sw_police.authorised_post_occupancy_at_tick(post_id,v_tick,NULL)='vacant'
  ORDER BY post_id LIMIT 1;
  -- Disposable BP06 career-history fixture policy only. Production Patrol
  -- remains not_configured until its qualification policy is approved.
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_policy
    WHERE position_id='SWPS-POS-PATROL'
      AND effective_from_tick<=v_tick
      AND (effective_to_tick IS NULL OR effective_to_tick>=v_tick)
  ) THEN
    INSERT INTO sw_police.position_qualification_policy(
      position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
    ) VALUES (
      'SWPS-POS-PATROL','not_required',v_tick,'BP06-AT03:TEST-ONLY',
      'BP06-AT03:TEST:PATROL-NO-EXTRA-QUALIFICATION',
      'Disposable service/career continuity fixture only; not an opening staffing policy.'
    );
  END IF;
  v_old_appointment:=sw_police.appoint_npc_to_authorised_post(
    v_personnel_id,v_old_post,'substantive',v_tick,
    'simulation:npc-career','simulation:npc-post-authority',
    'Initial Patrol appointment for continuity acceptance',
    'BP06-AT03:INITIAL-POST','bp06-at03-initial-post-0001'
  );

  SELECT post_id INTO STRICT v_new_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-PATROL' AND post_id<>v_old_post
    AND post_status='vacant' AND authorised_tick<=v_tick+1
    AND sw_police.authorised_post_occupancy_at_tick(post_id,v_tick+1,NULL)='vacant'
  ORDER BY post_id LIMIT 1;

  -- Service availability changes current personnel state without erasing service events.
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'leave','BP06-AT03:LEAVE',
    'simulation:personnel-availability','Place NPC on leave'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel_id AND service_state='leave'
  ) THEN RAISE EXCEPTION 'current personnel projection did not show leave'; END IF;
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'active','BP06-AT03:RETURN',
    'simulation:personnel-availability','Return NPC from leave'
  );

  -- Suspension blocks operational appointment; reinstatement restores eligibility
  -- without creating a new personnel dossier or erasing the suspension event.
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'suspended','BP06-AT03:SUSPEND',
    'simulation:personnel-authority','Suspend NPC for service continuity acceptance'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel_id AND service_state='suspended'
  ) THEN RAISE EXCEPTION 'current personnel projection did not show suspension'; END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_personnel_id,v_new_post,'substantive',v_tick+1,'simulation:npc-career',
      'simulation:npc-post-authority','Attempt appointment while suspended',
      'BP06-AT03:SUSPENDED-APPOINTMENT','bp06-at03-suspended-appointment'
    );
    RAISE EXCEPTION 'BP06 accepted operational appointment while personnel was suspended';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 accepted operational appointment while personnel was suspended' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'suspension did not block operational appointment'; END IF;

  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'active','BP06-AT03:REINSTATE',
    'simulation:personnel-authority','Reinstate NPC after suspension'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel_id AND service_state='active'
  ) OR (SELECT count(*) FROM sw_police.personnel_service_event
        WHERE personnel_id=v_personnel_id
          AND new_state IN ('suspended','active'))<>4 THEN
    RAISE EXCEPTION 'reinstatement did not restore active state while preserving suspension history';
  END IF;

  -- Secondment out preserves the one canonical personnel identity and service link.
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'secondment_out','BP06-AT03:SECONDMENT-OUT',
    'simulation:personnel-authority','Send NPC on external secondment'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel_id AND service_state='secondment_out'
  ) OR (SELECT count(*) FROM sw_police.personnel_headcount_by_state
        WHERE service_state='secondment_out')<>1
    OR (SELECT count(DISTINCT person_id) FROM sw_police.personnel_service_current
        WHERE personnel_id=v_personnel_id)<>1 THEN
    RAISE EXCEPTION 'secondment out lost the active service link or counted the NPC as more than one person';
  END IF;
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'active','BP06-AT03:SECONDMENT-RETURN',
    'simulation:personnel-authority','Return NPC from external secondment'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel_id AND service_state='active'
  ) THEN RAISE EXCEPTION 'secondment return did not restore the existing service engagement'; END IF;

  -- Secondment in uses the same canonical NPC/personnel identity and service link.
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'secondment_in','BP06-AT03:SECONDMENT-IN',
    'simulation:personnel-authority','Admit existing canonical NPC on inward secondment'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel_id AND service_state='secondment_in'
  ) OR (SELECT count(*) FROM sw_police.personnel_headcount_by_state
        WHERE service_state='secondment_in')<>1
    OR (SELECT count(DISTINCT person_id) FROM sw_police.personnel_service_current
        WHERE personnel_id=v_personnel_id)<>1
    OR (SELECT count(*) FROM sw_police.personnel
        WHERE person_id=(SELECT person_id FROM sw_police.personnel WHERE personnel_id=v_personnel_id))<>1 THEN
    RAISE EXCEPTION 'secondment in duplicated or lost the canonical NPC/personnel identity';
  END IF;
  PERFORM sw_police.transition_personnel_service_engagement(
    v_service_appointment,'active','BP06-AT03:SECONDMENT-IN-CLOSE',
    'simulation:personnel-authority','Complete inward secondment and restore active service'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel_id AND service_state='active'
  ) THEN RAISE EXCEPTION 'secondment-in completion did not restore the existing service engagement'; END IF;

  v_new_appointment:=sw_police.transfer_npc_between_authorised_posts(
    v_old_appointment,v_new_post,v_tick+1,
    'simulation:npc-career','simulation:npc-post-authority',
    'Transfer NPC between authorised Patrol posts',
    'BP06-AT03:POST-TRANSFER','bp06-at03-transfer-0001'
  );
  v_transfer_replay:=sw_police.transfer_npc_between_authorised_posts(
    v_old_appointment,v_new_post,v_tick+1,
    'simulation:npc-career','simulation:npc-post-authority',
    'Transfer NPC between authorised Patrol posts',
    'BP06-AT03:POST-TRANSFER','bp06-at03-transfer-0001'
  );
  IF v_new_appointment<>v_transfer_replay THEN
    RAISE EXCEPTION 'post transfer exact replay returned a different destination appointment';
  END IF;

  UPDATE sw_runtime.state SET world_tick=v_tick+1
  WHERE singleton=1 AND world_tick=v_tick;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not advance to post transfer effective tick'; END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.career_current_post
    WHERE career_id=v_career_id AND post_id=v_new_post
      AND position_appointment_id=v_new_appointment
  ) OR EXISTS(
    SELECT 1 FROM sw_police.career_current_post
    WHERE career_id=v_career_id AND post_id=v_old_post
  ) THEN
    RAISE EXCEPTION 'career current-post projection did not switch to the transfer destination';
  END IF;

  -- CAREER-037: acting rank must not create BP42 permissions or clearance grants.
  SELECT md5(coalesce(string_agg(row_json,E'\\n' ORDER BY row_json),'')) INTO v_permission_grant_snapshot_before
  FROM (SELECT to_jsonb(g)::text AS row_json FROM sw_auth.permission_grant g) grants_before;
  SELECT md5(coalesce(string_agg(row_json,E'\\n' ORDER BY row_json),'')) INTO v_principal_role_snapshot_before
  FROM (SELECT to_jsonb(r)::text AS row_json FROM sw_auth.principal_role r) roles_before;

  -- A temporary acting rank overlays, but never rewrites, the substantive rank.
  v_acting_rank_assignment_id:=sw_police.appoint_npc_acting_rank(
    v_personnel_id,'SERGEANT',v_tick+1,v_tick+2,
    'simulation:npc-career','simulation:acting-rank-authority',
    'BP07:ACTING:AT03','Temporary acting supervisory duties only',
    'BP05 delegated acting authority reference',
    'Disposable acting-rank interval for continuity acceptance',
    'BP06-AT03:ACTING-RANK','bp06-at03-acting-rank-0001'
  );
  v_acting_rank_replay:=sw_police.appoint_npc_acting_rank(
    v_personnel_id,'SERGEANT',v_tick+1,v_tick+2,
    'simulation:npc-career','simulation:acting-rank-authority',
    'BP07:ACTING:AT03','Temporary acting supervisory duties only',
    'BP05 delegated acting authority reference',
    'Disposable acting-rank interval for continuity acceptance',
    'BP06-AT03:ACTING-RANK','bp06-at03-acting-rank-0001'
  );
  IF (SELECT md5(coalesce(string_agg(row_json,E'\\n' ORDER BY row_json),'')) 
      FROM (SELECT to_jsonb(g)::text AS row_json FROM sw_auth.permission_grant g) grants_after)
       <>v_permission_grant_snapshot_before
     OR (SELECT md5(coalesce(string_agg(row_json,E'\\n' ORDER BY row_json),'')) 
         FROM (SELECT to_jsonb(r)::text AS row_json FROM sw_auth.principal_role r) roles_after)
       <>v_principal_role_snapshot_before THEN
    RAISE EXCEPTION 'acting-rank appointment created or changed BP42 permission grants or principal roles';
  END IF;
  IF v_acting_rank_assignment_id<>v_acting_rank_replay
     OR NOT EXISTS(SELECT 1 FROM sw_police.career_current_acting_rank
                   WHERE career_id=v_career_id AND rank_code='SERGEANT')
     OR NOT EXISTS(SELECT 1 FROM sw_police.career_current_substantive_rank
                   WHERE career_id=v_career_id AND rank_code='CONSTABLE') THEN
    RAISE EXCEPTION 'acting rank appointment/replay failed or changed substantive rank';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_acting_rank(
      v_personnel_id,'SERGEANT',v_tick+2,v_tick+3,
      'simulation:npc-career','simulation:acting-rank-authority',
      'BP07:ACTING:AT03','Temporary acting supervisory duties only',
      'BP05 delegated acting authority reference',
      'Attempted unapproved acting extension',
      'BP06-AT03:ACTING-EXTENSION','bp06-at03-acting-extension-0001'
    );
    RAISE EXCEPTION 'acting appointment accepted an extension without fresh authority';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='acting appointment accepted a conflicting unapproved extension replay' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'acting extension without fresh authority was not rejected'; END IF;

  UPDATE sw_runtime.state SET world_tick=v_tick+2
  WHERE singleton=1 AND world_tick=v_tick+1;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not advance to acting appointment expiry boundary'; END IF;

  v_acting_end_event:=sw_police.expire_npc_acting_rank(
    v_acting_rank_assignment_id,'system:bp07-acting-expiry',
    'BP07:acting-expiry-scheduler',
    'Acting appointment expired at its authorised end tick',
    'BP06-AT03:ACTING-EXPIRY','bp06-at03-acting-expiry-0001'
  );
  v_acting_end_replay:=sw_police.expire_npc_acting_rank(
    v_acting_rank_assignment_id,'system:bp07-acting-expiry',
    'BP07:acting-expiry-scheduler',
    'Acting appointment expired at its authorised end tick',
    'BP06-AT03:ACTING-EXPIRY','bp06-at03-acting-expiry-0001'
  );
  IF v_acting_end_event<>v_acting_end_replay
     OR EXISTS(SELECT 1 FROM sw_police.career_current_acting_rank
               WHERE career_id=v_career_id)
     OR NOT EXISTS(SELECT 1 FROM sw_police.career_current_substantive_rank
                   WHERE career_id=v_career_id AND rank_code='CONSTABLE')
     OR NOT EXISTS(SELECT 1 FROM sw_police.career_current_rank
                   WHERE career_id=v_career_id AND rank_code='CONSTABLE')
     OR (SELECT count(*) FROM sw_police.career_event
         WHERE career_id=v_career_id AND event_kind='acting_ended')<>1 THEN
    RAISE EXCEPTION 'acting expiry did not end the temporary rank and restore the substantive projection exactly once';
  END IF;

  IF has_function_privilege('sw_game_readonly',
       'sw_police.appoint_npc_acting_rank(uuid,text,bigint,bigint,text,text,text,text,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.appoint_npc_acting_rank(uuid,text,bigint,bigint,text,text,text,text,text,text,text,text)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.career_rank_assignment','INSERT') THEN
    RAISE EXCEPTION 'acting-rank writer or immutable ledger privileges are incorrectly scoped';
  END IF;

  PERFORM sw_police.close_npc_substantive_rank(
    v_rank_assignment_id,v_tick+3,
    'simulation:npc-career','simulation:npc-rank-authority',
    'Close initial Constable rank after continuity test',
    'BP06-AT03:RANK-CLOSE','Close substantive rank at next tick',
    'bp06-at03-rank-close-0001'
  );
  v_rank_replay:=sw_police.close_npc_substantive_rank(
    v_rank_assignment_id,v_tick+3,
    'simulation:npc-career','simulation:npc-rank-authority',
    'Close initial Constable rank after continuity test',
    'BP06-AT03:RANK-CLOSE','Close substantive rank at next tick',
    'bp06-at03-rank-close-0001'
  );
  IF v_rank_replay<>v_rank_assignment_id THEN
    RAISE EXCEPTION 'rank closure exact replay failed';
  END IF;

  UPDATE sw_runtime.state SET world_tick=v_tick+3
  WHERE singleton=1 AND world_tick=v_tick+2;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not advance to rank closure effective tick'; END IF;

  IF EXISTS(
    SELECT 1 FROM sw_police.career_current_rank
    WHERE career_id=v_career_id AND rank_code='CONSTABLE'
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_police.career_rank_assignment
    WHERE rank_assignment_id=v_rank_assignment_id AND effective_to_tick IS NULL
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_police.career_rank_assignment_closure
    WHERE rank_assignment_id=v_rank_assignment_id AND effective_to_tick=v_tick+3
  ) THEN
    RAISE EXCEPTION 'rank current projection/history did not preserve immutable assignment and closure ledger';
  END IF;

  -- CAREER-040: a late-arriving historical career event must not rewrite
  -- effective-dated rank or post projections.
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED'),
    clock_timestamp(),v_tick+3,'person',v_person_id,
    'BP07-CAREER-040:OUT-OF-ORDER',
    jsonb_build_object('career_id',v_career_id,'late_historical_event',true),
    'bp07-career-040-out-of-order-0001'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,prior_stage,resulting_stage,
    prior_status,resulting_status,effective_tick,actor_ref,authority_ref,
    source_ref,reason
  ) VALUES (
    v_event_id,v_career_id,v_personnel_id,'rank_changed',
    'established','established','active','active',v_tick,
    'simulation:late-career-event','simulation:career-history-authority',
    'BP07-CAREER-040:OUT-OF-ORDER',
    'Late historical event retained for audit without changing effective-dated assignments'
  );
  IF EXISTS(
    SELECT 1 FROM sw_police.career_current_rank WHERE career_id=v_career_id
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_police.career_current_post
    WHERE career_id=v_career_id AND post_id=v_new_post
      AND position_appointment_id=v_new_appointment
  ) OR NOT EXISTS(
    SELECT 1 FROM sw_police.career_event
    WHERE event_id=v_event_id AND effective_tick=v_tick
      AND source_ref='BP07-CAREER-040:OUT-OF-ORDER'
  ) THEN
    RAISE EXCEPTION 'late historical career event altered the current rank/post projection or was not retained in history';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_current
    WHERE personnel_id=v_personnel_id AND service_state='active'
  ) OR (SELECT count(*) FROM sw_police.personnel_service_event
        WHERE personnel_id=v_personnel_id
          AND event_kind IN ('appointed','service_state_changed'))<>9
     OR (SELECT count(*) FROM sw_police.career_post_appointment
         WHERE career_id=v_career_id)<>2
     OR (SELECT count(*) FROM sw_police.career_event
         WHERE career_id=v_career_id
           AND event_kind IN ('career_opened','rank_assigned','rank_changed','post_appointed','post_vacated','acting_appointed','acting_ended'))<>9
     OR NOT EXISTS(
       SELECT 1 FROM sw_core.simulation_event
       WHERE idempotency_key='bp06-at03-transfer-0001'
         AND event_type_id=(SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_POST_TRANSFERRED')
     ) THEN
    RAISE EXCEPTION 'service/career historical ledgers did not retain all lifecycle transitions';
  END IF;
-- PERS-019: rehire reuses the same canonical person and personnel dossier.
   SELECT service_number INTO STRICT v_service_number_before
   FROM sw_police.personnel WHERE personnel_id=v_personnel_id;
   PERFORM sw_police.transition_personnel_service_engagement(
     v_service_appointment,'separated','BP06-AT03:SEPARATION',
     'simulation:personnel-authority','Complete prior service separation before rehire'
   );

   SELECT service_event_id INTO STRICT v_separation_event_id
   FROM sw_police.personnel_service_event
   WHERE source_ref='BP06-AT03:SEPARATION';
   v_correction_id:=sw_police.correct_personnel_service_event_effective_tick(
     v_separation_event_id,v_tick+2,
     'BP05:AUTHORITY:PERSONNEL-RECORD-CORRECTION','simulation:personnel-authority',
     'Correct the separation effective date to the earlier approved service end tick.',
     'BP06-AT03:SEPARATION-CORRECTION'
   );
   v_correction_replay:=sw_police.correct_personnel_service_event_effective_tick(
     v_separation_event_id,v_tick+2,
     'BP05:AUTHORITY:PERSONNEL-RECORD-CORRECTION','simulation:personnel-authority',
     'Correct the separation effective date to the earlier approved service end tick.',
     'BP06-AT03:SEPARATION-CORRECTION'
   );
   IF v_correction_replay<>v_correction_id
      OR NOT EXISTS(
        SELECT 1 FROM sw_police.personnel_service_event original
        JOIN sw_police.personnel_service_event_correction correction
          ON correction.target_service_event_id=original.service_event_id
        JOIN sw_police.personnel_service_event_current current_event
          ON current_event.service_event_id=original.service_event_id
        JOIN sw_police.personnel_service_engagement engagement
          ON engagement.appointment_id=original.appointment_id
        WHERE original.service_event_id=v_separation_event_id
          AND original.effective_tick=v_tick+3
          AND original.created_at IS NOT NULL
          AND correction.prior_effective_tick=v_tick+3
          AND correction.corrected_effective_tick=v_tick+2
          AND correction.recorded_tick=v_tick+3
          AND current_event.effective_tick=v_tick+2
          AND current_event.correction_recorded_tick=v_tick+3
          AND engagement.effective_to_tick=v_tick+2
          AND engagement.service_state='separated'
      )
      OR (SELECT count(*) FROM sw_police.personnel_service_event
          WHERE appointment_id=v_service_appointment AND event_kind='record_corrected')<>1 THEN
     RAISE EXCEPTION 'backdated correction did not preserve original recorded time and reconcile the effective-time projection';
   END IF;
   v_rejected:=false;
   BEGIN
     PERFORM sw_police.correct_personnel_service_event_effective_tick(
       v_separation_event_id,v_tick+1,
       'BP05:AUTHORITY:PERSONNEL-RECORD-CORRECTION','simulation:personnel-authority',
       'Conflicting second correction must not replace the approved correction.',
       'BP06-AT03:SEPARATION-CORRECTION-CONFLICT'
     );
     RAISE EXCEPTION 'conflicting second backdated correction was accepted';
   EXCEPTION WHEN raise_exception THEN
     IF SQLERRM='conflicting second backdated correction was accepted' THEN RAISE; END IF;
     v_rejected:=true;
   END;
   IF NOT v_rejected THEN RAISE EXCEPTION 'conflicting second backdated correction was accepted'; END IF;

   -- CAREER-029: authoritative BP06 separation closes the current BP07 career.
   v_career_close_event_id:=sw_police.close_npc_career_on_terminal_service(
     v_service_appointment,'simulation:npc-director','BP05:AUTHORITY:PERSONNEL-SEPARATION',
     'Close the NPC career on the corrected authoritative BP06 separation event',
     'BP06-AT03:CAREER-RESIGNATION-CLOSE'
   );
   v_career_close_replay:=sw_police.close_npc_career_on_terminal_service(
     v_service_appointment,'simulation:npc-director','BP05:AUTHORITY:PERSONNEL-SEPARATION',
     'Close the NPC career on the corrected authoritative BP06 separation event',
     'BP06-AT03:CAREER-RESIGNATION-CLOSE'
   );
   IF v_career_close_event_id<>v_career_close_replay
      OR (SELECT career_status FROM sw_police.career_episode WHERE career_id=v_career_id)<>'ended'
      OR NOT EXISTS(
        SELECT 1 FROM sw_police.career_event
        WHERE event_id=v_career_close_event_id AND career_id=v_career_id
          AND event_kind='career_ended' AND effective_tick=v_tick+2
          AND prior_status='active' AND resulting_status='ended'
      )
      OR EXISTS(SELECT 1 FROM sw_police.career_current_post WHERE career_id=v_career_id)
      OR EXISTS(
        SELECT 1 FROM sw_police.unit_membership
        WHERE position_appointment_id=v_new_appointment AND actual_end_tick IS NULL
      )
      OR (SELECT post_status FROM sw_police.authorised_post WHERE post_id=v_new_post)<>'vacant' THEN
     RAISE EXCEPTION 'CAREER-029 separation did not close the career and release its active post/membership';
   END IF;

   UPDATE sw_runtime.state SET world_tick=v_tick+4
   WHERE singleton=1 AND world_tick=v_tick+3;
   IF NOT FOUND THEN RAISE EXCEPTION 'could not advance to the rehire effective tick'; END IF;
   v_rehire_replay:=sw_police.rehire_personnel_service(
     v_rehire_appointment,v_personnel_id,v_tick+4,
     'BP05:AUTHORITY:PERSONNEL-REHIRE','simulation:npc-director',
     'NPC Director approves rehire after completed separation',
     'BP06-AT03:REHIRE'
   );
   IF v_rehire_replay<>v_rehire_appointment
      OR sw_police.rehire_personnel_service(
        v_rehire_appointment,v_personnel_id,v_tick+4,
        'BP05:AUTHORITY:PERSONNEL-REHIRE','simulation:npc-director',
        'NPC Director approves rehire after completed separation',
        'BP06-AT03:REHIRE'
      )<>v_rehire_appointment
      OR NOT EXISTS(
        SELECT 1 FROM sw_police.personnel_service_current
        WHERE personnel_id=v_personnel_id
          AND appointment_id=v_rehire_appointment
          AND appointment_type='rehire' AND service_state='active'
      )
      OR (SELECT count(*) FROM sw_police.personnel WHERE person_id=v_person_id)<>1
      OR (SELECT count(*) FROM sw_police.personnel
          WHERE personnel_id=v_personnel_id AND service_number=v_service_number_before)<>1
      OR NOT EXISTS(
        SELECT 1 FROM sw_police.personnel_service_engagement
        WHERE appointment_id=v_service_appointment AND service_state='separated'
      )
      OR NOT EXISTS(
        SELECT 1 FROM sw_people.population_state
        WHERE person_id=v_person_id AND life_status=1 AND active_police_service
      )
      OR (SELECT count(*) FROM sw_police.personnel_service_current
          WHERE personnel_id=v_personnel_id)<>1 THEN
     RAISE EXCEPTION 'rehire did not create one new active service appointment on the existing canonical person and personnel dossier';
   END IF;

   -- CAREER-030/043: authorised re-entry opens a new linked episode without
   -- restoring the former rank, post or unadjudicated service credit.
   v_reentry_career_id:=sw_police.open_npc_reentry_career(
     v_rehire_appointment,'simulation:npc-director','BP05:AUTHORITY:PERSONNEL-REHIRE',
     'Open a new recruit-stage career episode after authorised re-entry',
     'BP06-AT03:CAREER-REENTRY'
   );
   IF (SELECT count(*) FROM sw_police.career_episode
       WHERE personnel_id=v_personnel_id AND player_id IS NULL)<>2
      OR NOT EXISTS(
        SELECT 1 FROM sw_police.career_episode
        WHERE career_id=v_reentry_career_id AND episode_no=2
          AND career_stage='recruit' AND career_status='active'
          AND started_tick=v_tick+4
      )
      OR EXISTS(SELECT 1 FROM sw_police.career_rank_assignment
                WHERE career_id=v_reentry_career_id)
      OR EXISTS(SELECT 1 FROM sw_police.career_post_appointment
                WHERE career_id=v_reentry_career_id)
      OR EXISTS(SELECT 1 FROM sw_police.service_credit_decision
                WHERE career_id=v_reentry_career_id)
      OR EXISTS(SELECT 1 FROM sw_police.service_credit_decision_current
                WHERE career_id=v_reentry_career_id) THEN
     RAISE EXCEPTION 'CAREER-030 re-entry restored prior rank/post or failed to open a new linked episode';
   END IF;

   -- BP07-AC-006: a second active career episode cannot overlap the re-entry
   -- episode, even when a caller supplies a fresh career ID and event reference.
   v_rejected:=false;
   BEGIN
     INSERT INTO sw_police.career_episode(
       career_id,player_id,personnel_id,episode_no,career_stage,career_status,
       started_tick,start_event_id
     )
     SELECT gen_random_uuid(),NULL,personnel_id,episode_no+1,'recruit','active',
            v_tick+4,start_event_id
     FROM sw_police.career_episode
     WHERE career_id=v_reentry_career_id;
     RAISE EXCEPTION 'a second overlapping active NPC career episode was accepted';
   EXCEPTION WHEN unique_violation THEN
     v_rejected:=true;
   END;
   IF NOT v_rejected
      OR (SELECT count(*) FROM sw_police.career_episode
          WHERE personnel_id=v_personnel_id AND player_id IS NULL
            AND career_status IN ('active','suspended'))<>1 THEN
     RAISE EXCEPTION 'BP07-AC-006 failed to reject a second active career episode';
   END IF;

   -- Exact re-entry replay remains idempotent; a new reference cannot open a
   -- parallel episode against the same active rehire appointment.
   v_rejected:=false;
   BEGIN
     PERFORM sw_police.open_npc_reentry_career(
       v_rehire_appointment,'simulation:npc-director','BP05:AUTHORITY:PERSONNEL-REHIRE',
       'Attempt a second active re-entry episode for the same NPC',
       'BP06-AT03:REENTRY-OVERLAP-ATTEMPT'
     );
     RAISE EXCEPTION 'a second active re-entry episode was accepted';
   EXCEPTION WHEN raise_exception THEN
     IF SQLERRM='a second active re-entry episode was accepted' THEN RAISE; END IF;
     v_rejected:=true;
   END;
   IF NOT v_rejected
      OR (SELECT count(*) FROM sw_police.career_episode
          WHERE personnel_id=v_personnel_id AND player_id IS NULL
            AND career_status IN ('active','suspended'))<>1 THEN
     RAISE EXCEPTION 'BP07-AC-006 failed to reject parallel re-entry';
   END IF;

   v_rejected:=false;
   BEGIN
     PERFORM sw_police.rehire_personnel_service(
       gen_random_uuid(),v_personnel_id,v_tick+4,
       'BP05:AUTHORITY:PERSONNEL-REHIRE','simulation:npc-director',
       'A second concurrent rehire must be rejected',
       'BP06-AT03:REHIRE-DUPLICATE'
     );
     RAISE EXCEPTION 'rehire created a second overlapping primary appointment';
   EXCEPTION WHEN raise_exception THEN
     IF SQLERRM='rehire created a second overlapping primary appointment' THEN RAISE; END IF;
     v_rejected:=true;
   END;
   IF NOT v_rejected THEN RAISE EXCEPTION 'overlapping rehire appointment was accepted'; END IF;

   -- PERS-018: BP06 closes the NPC's service engagement; BP03 owns canonical death.
   SELECT living_included INTO STRICT v_living_before
   FROM sw_people.population_counter WHERE singleton=1;
   PERFORM sw_police.transition_personnel_service_engagement(
     v_rehire_appointment,'deceased','BP06-AT03:DECEASED-SERVICE',
     'simulation:personnel-authority','Close police service following canonical NPC death'
   );
   PERFORM sw_people.record_person_death(
     v_person_id,'BP06-AT03:DEATH','simulation:population-authority',
     'Record canonical NPC death while preserving person and personnel history'
   );
   -- CAREER-031: canonical BP03 death and BP06 terminal service close BP07.
   v_career_close_event_id:=sw_police.close_npc_career_on_terminal_service(
     v_rehire_appointment,'simulation:npc-director','BP05:AUTHORITY:PERSONNEL-DEATH',
     'Close the NPC career on the authoritative BP06 death service event',
     'BP06-AT03:CAREER-DEATH-CLOSE'
   );
   IF (SELECT career_status FROM sw_police.career_episode
       WHERE career_id=v_reentry_career_id)<>'ended'
      OR NOT EXISTS(
        SELECT 1 FROM sw_police.career_event
        WHERE event_id=v_career_close_event_id
          AND career_id=v_reentry_career_id AND event_kind='career_ended'
          AND effective_tick=v_tick+4
      )
      OR EXISTS(SELECT 1 FROM sw_police.career_current_post
                WHERE career_id=v_reentry_career_id) THEN
     RAISE EXCEPTION 'CAREER-031 death did not close the active BP07 career episode';
   END IF;
   SELECT living_included INTO STRICT v_living_after
   FROM sw_people.population_counter WHERE singleton=1;
   IF v_living_after<>v_living_before-1
      OR NOT EXISTS(
        SELECT 1 FROM sw_people.person p
        JOIN sw_people.population_state s USING(person_id)
        WHERE p.person_id=v_person_id AND s.life_status=2 AND s.scope_status=0
          AND NOT s.usual_resident AND NOT s.physically_present
          AND NOT s.active_police_service
      )
      OR NOT EXISTS(
        SELECT 1 FROM sw_police.personnel_service_engagement
        WHERE appointment_id=v_rehire_appointment
          AND personnel_id=v_personnel_id AND service_state='deceased'
      )
      OR (SELECT count(*) FROM sw_police.personnel WHERE personnel_id=v_personnel_id AND person_id=v_person_id)<>1
      OR (SELECT count(*) FROM sw_police.personnel_service_engagement
          WHERE appointment_id=v_rehire_appointment AND personnel_id=v_personnel_id)<>1
      OR (SELECT count(*) FROM sw_police.personnel_service_event
          WHERE personnel_id=v_personnel_id AND new_state='deceased')<>1 THEN
     RAISE EXCEPTION 'death did not preserve the canonical NPC/personnel identity while ending service and living population qualification';
   END IF;
   PERFORM sw_people.record_person_death(
     v_person_id,'BP06-AT03:DEATH','simulation:population-authority',
     'Exact death replay must not duplicate the death event'
   );
   IF (SELECT count(*) FROM sw_core.simulation_event
       WHERE idempotency_key='SW-BP03:PERSON_DEATH:'||v_person_id::text||':BP06-AT03:DEATH')<>1 THEN
     RAISE EXCEPTION 'death replay duplicated the canonical BP03 death event';
   END IF;
   v_rejected:=false;
   BEGIN
     PERFORM sw_police.transition_personnel_service_engagement(
       v_rehire_appointment,'active','BP06-AT03:DEATH-REACTIVATION',
       'simulation:personnel-authority','Attempt to reactivate deceased NPC police service'
     );
     RAISE EXCEPTION 'deceased NPC police service was reactivated';
   EXCEPTION WHEN raise_exception THEN
     IF SQLERRM='deceased NPC police service was reactivated' THEN RAISE; END IF;
     v_rejected:=true;
   END;
   IF NOT v_rejected THEN RAISE EXCEPTION 'terminal deceased service engagement was reactivated'; END IF;
END
$bp06_at03$;
ROLLBACK;
SELECT 'BP06-AT-03 service, service-number, rank and post continuity/history acceptance passed' AS result;
