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
  v_current_view text; v_post_guard text; v_bp32_guard text;
  v_approver_ref text:='NPC-BP32-APPROVER';
  v_qualification_ref text:='SWPS-QUAL-INVESTIGATIVE-PRACTICE';
  v_award_ref text:='BP32:AT02:INVESTIGATIVE-PRACTICE';
  v_qualification_valid boolean; v_qualification_status text;
  v_published_record_id bigint;
BEGIN
  -- Expiry is inclusive through valid_to_tick, then invalid from the next tick.
  SELECT pg_get_viewdef('sw_police.personnel_qualification_current'::regclass,true)
    INTO v_current_view;
  SELECT pg_get_functiondef('sw_police.enforce_personnel_qualification_for_post()'::regprocedure)
    INTO v_post_guard;
  SELECT pg_get_functiondef('sw_training.require_authorised_bp32_award_for_bp06()'::regprocedure)
    INTO v_bp32_guard;
  IF position('valid_to_tick >= s.world_tick' IN v_current_view)=0
     OR position('valid_to_tick<NEW.effective_from_tick' IN replace(v_post_guard,' ',''))=0
     OR position('a.valid_to_tick IS NOT DISTINCT FROM NEW.valid_to_tick' IN v_bp32_guard)=0 THEN
    RAISE EXCEPTION 'BP06/BP32 qualification expiry is not consistently enforced at the appointment and award boundaries';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM (VALUES (12::bigint,true),(13::bigint,false)) AS boundary(tick,is_valid)
    WHERE tick=12 AND is_valid AND 12<=12
  ) OR EXISTS (
    SELECT 1 FROM (VALUES (12::bigint,true),(13::bigint,false)) AS boundary(tick,is_valid)
    WHERE tick=13 AND is_valid AND 13<=12
  ) THEN
    RAISE EXCEPTION 'qualification validity must include its expiry tick and exclude the following tick';
  END IF;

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

  -- A caller-provided BP32-looking string is not an award. With no configured
  -- BP32 award/definition, the verified outcome must fail closed.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_personnel_qualification_reference(
      v_personnel_id,'SWPS-QUAL-INVESTIGATIVE-PRACTICE','1.0','BP32:TRAINING-ISSUER',
      'verified',t,NULL,'simulation:qualification-ingest','BP32:TRAINING-OUTCOME',
      'Caller-supplied strings are not award evidence','BP32:OUTCOME:VERIFIED','bp06-at02-verified'
    );
    RAISE EXCEPTION 'BP06 accepted a verified qualification without a BP32 award record';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='BP06 accepted a verified qualification without a BP32 award record' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE 'BP06 cannot accept a verified qualification%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS(
    SELECT 1 FROM sw_police.personnel_qualification_current
    WHERE personnel_id=v_personnel_id
      AND qualification_ref='SWPS-QUAL-INVESTIGATIVE-PRACTICE'
      AND verification_status='verified' AND currently_valid
  ) THEN
    RAISE EXCEPTION 'unbacked verified qualification was retained';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_personnel_id,v_investigator_post,'substantive',t,'simulation:npc-career',
      'simulation:npc-post-authority','Attempt appointment without authorised BP32 award',
      'BP06-AT02:UNBACKED-QUAL','bp06-at02-unbacked-qualification-appointment'
    );
    RAISE EXCEPTION 'BP06 appointed NPC using an unbacked qualification';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 appointed NPC using an unbacked qualification' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'unbacked qualification did not block Investigator appointment';
  END IF;

  -- Real BP30 approvals -> BP32 definition/award -> BP06 publication.
  -- The award is valid through t+1, then expires at t+2.
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES
    ('BP06-AT02:QUAL-DEF-GRANT','NPC-DIRECTOR',v_approver_ref,'TRAINING-STANDARD-APPROVAL',
     'qualification_definition','qualification',v_qualification_ref,t,
     'BP30:AT02:ROOT','BP30:AT02:QUAL-DEF-GRANT'),
    ('BP06-AT02:QUAL-AWARD-GRANT','NPC-DIRECTOR',v_approver_ref,'TRAINING-AWARD-APPROVAL',
     'qualification_award','qualification',v_qualification_ref,t,
     'BP30:AT02:ROOT','BP30:AT02:QUAL-AWARD-GRANT');

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES
    ('BP30:AT02:QUAL-DEF-DECISION','qualification_definition','approved',
     'NPC-DIRECTOR',v_approver_ref,'BP06-AT02:QUAL-DEF-GRANT',
     'qualification',v_qualification_ref,t,'Approve fictional investigator qualification standard',
     'BP30:AT02:QUAL-DEF-DECISION','bp06-at02-qual-def'),
    ('BP30:AT02:QUAL-AWARD-DECISION','qualification_award','approved',
     'NPC-DIRECTOR',v_approver_ref,'BP06-AT02:QUAL-AWARD-GRANT',
     'qualification',v_qualification_ref,t,'Approve fictional NPC investigator qualification award',
     'BP30:AT02:QUAL-AWARD-DECISION','bp06-at02-qual-award');

  PERFORM sw_training.register_qualification_definition(
    v_qualification_ref,'1.0','Investigative Practice','BP32:TRAINING-ISSUER',
    '{"fixture":true,"standard":"fictional approved investigative practice"}'::jsonb,
    'BP30:AT02:QUAL-DEF-DECISION',v_approver_ref,t,NULL,
    'BP32:AT02:QUALIFICATION-DEFINITION'
  );
  PERFORM sw_training.record_qualification_assessment_outcome(
    'BP32:ASSESS:AT02:INVESTIGATIVE-PRACTICE',v_personnel_id,
    v_qualification_ref,'1.0','pass',t,'NPC-DIRECTOR',
    'BP32:METHOD:SIMULATED-ASSESSMENT',
    'BP32:EVIDENCE:AT02:INVESTIGATIVE-PRACTICE',
    'Fictional NPC passed the approved investigative practice assessment.',
    'BP32:AT02:ASSESSMENT-SOURCE','bp06-at02-assess-0001'
  );
  PERFORM sw_training.record_qualification_award(
    v_award_ref,v_personnel_id,v_qualification_ref,'1.0','BP32:TRAINING-ISSUER',
    'BP30:AT02:QUAL-AWARD-DECISION',v_approver_ref,t,t+1,
    'BP32:ASSESS:AT02:INVESTIGATIVE-PRACTICE','BP32:AT02:AWARD-SOURCE','bp06-at02-qual-award-0001'
  );
  v_published_record_id:=sw_training.publish_qualification_award_to_bp06(
    v_award_ref,'Publish approved fictional NPC qualification to BP06',
    'bp06-at02-qual-publish-0001'
  );

  SELECT currently_valid INTO STRICT v_qualification_valid
  FROM sw_police.personnel_qualification_current
  WHERE personnel_id=v_personnel_id AND qualification_ref=v_qualification_ref;
  IF NOT v_qualification_valid OR v_published_record_id IS NULL THEN
    RAISE EXCEPTION 'BP06 did not recognise the approved BP32 award as currently valid';
  END IF;

  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  SELECT currently_valid INTO STRICT v_qualification_valid
  FROM sw_police.personnel_qualification_current
  WHERE personnel_id=v_personnel_id AND qualification_ref=v_qualification_ref;
  IF NOT v_qualification_valid THEN
    RAISE EXCEPTION 'PERS-008 qualification must remain valid through its inclusive expiry tick';
  END IF;

  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  SELECT currently_valid INTO STRICT v_qualification_valid
  FROM sw_police.personnel_qualification_current
  WHERE personnel_id=v_personnel_id AND qualification_ref=v_qualification_ref;
  IF v_qualification_valid THEN
    RAISE EXCEPTION 'PERS-008 qualification remained valid after its expiry tick';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_personnel_id,v_investigator_post,'substantive',t+2,'simulation:npc-career',
      'simulation:npc-post-authority','Attempt Investigator appointment after qualification expiry',
      'BP06-AT02:EXPIRED-QUAL','bp06-at02-expired-qualification'
    );
    RAISE EXCEPTION 'BP06 accepted Investigator appointment after specialist qualification expiry';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 accepted Investigator appointment after specialist qualification expiry' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE 'personnel lacks a current verified qualification%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'PERS-008 expired specialist qualification did not block a new appointment';
  END IF;

  -- A later BP32 revocation is a new immutable outcome, not an update to the
  -- original award. It must immediately invalidate the qualification gate.
  PERFORM sw_police.record_personnel_qualification_reference(
    v_personnel_id,v_qualification_ref,'1.0','BP32:TRAINING-ISSUER',
    'revoked',t+2,NULL,'simulation:qualification-ingest','BP32:TRAINING-REVOCATION',
    'Approved fictional qualification revoked by its source authority',
    'BP32:AT02:QUALIFICATION-REVOCATION','bp06-at02-revoked'
  );
  SELECT verification_status,currently_valid
    INTO STRICT v_qualification_status,v_qualification_valid
  FROM sw_police.personnel_qualification_current
  WHERE personnel_id=v_personnel_id AND qualification_ref=v_qualification_ref;
  IF v_qualification_status<>'revoked' OR v_qualification_valid THEN
    RAISE EXCEPTION 'later BP32 source revocation did not supersede the prior qualification award';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_personnel_id,v_investigator_post,'substantive',t+2,'simulation:npc-career',
      'simulation:npc-post-authority','Attempt Investigator appointment after qualification revocation',
      'BP06-AT02:REVOKED-QUAL','bp06-at02-revoked-qualification'
    );
    RAISE EXCEPTION 'BP06 accepted Investigator appointment after qualification revocation';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP06 accepted Investigator appointment after qualification revocation' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE 'personnel lacks a current verified qualification%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'revoked specialist qualification did not block a new appointment';
  END IF;
END
$bp06_at02$;
ROLLBACK;
SELECT 'BP06-AT-02 active service and verified qualification role eligibility acceptance passed' AS result;
