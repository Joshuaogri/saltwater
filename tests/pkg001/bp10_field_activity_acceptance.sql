\set ON_ERROR_STOP on
BEGIN;
-- Test-only post qualification policies for the synthetic Patrol field-activity
-- crew. The production opening Patrol/Unit Supervisor policies remain
-- not_configured and fail closed until separately approved.
INSERT INTO sw_police.position_qualification_policy(
  position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
) VALUES
 ('SWPS-POS-UNITSUP','not_required',0,'BP10:DISPOSABLE-FIELD-ACTIVITY',
  'BP10:TEST:QUALPOLICY:UNITSUP','Disposable BP10 field-activity fixture only.');
DO $bp10$
DECLARE
  v_admin_principal_id uuid:=gen_random_uuid();
  v_incident_id integer;
  v_unit_id text;
  v_actor_person_id integer;
  v_actor_ref text;
  v_report_reviewer_actor_ref text;
  v_report_1_id uuid:=gen_random_uuid();
  v_report_2_id uuid:=gen_random_uuid();
  v_report_review_1_id uuid:=gen_random_uuid();
  v_report_review_2_id uuid:=gen_random_uuid();
  v_report_event_id bigint;
  v_report_replay_event_id bigint;
  v_report_review_event_id bigint;
  v_report_review_replay_event_id bigint;
  v_report_history_count integer;
  v_report_state text;
  v_actor_membership_id uuid;
  v_other_membership_id uuid;
  v_attendance_event_id bigint;
  v_attendance_replay_id bigint;
  v_movement_event_id bigint;
  v_movement_replay_id bigint;
  v_second_movement_event_id bigint;
  v_movement_count integer;
  v_observation_id uuid:=gen_random_uuid();
  v_observation_event_id bigint;
  v_observation_replay_id bigint;
  v_observation_history_count integer;
  v_person_created_type smallint;
  v_population_changed_type smallint;
  v_personnel_appointed_type smallint;
  v_career_opened_type smallint;
  v_rank_assigned_type smallint;
  v_career_post_type smallint;
  v_person_ids integer[]:=ARRAY[]::integer[];
  v_personnel_ids uuid[]:=ARRAY[]::uuid[];
  v_person_id integer;
  v_personnel_id uuid;
  v_career_id uuid;
  v_rank_assignment_id uuid;
  v_position_appointment_id uuid;
  v_post_id text;
  v_position_id text;
  v_tick bigint;
  v_minimum_crew smallint;
  v_i integer;
  v_deployment_id uuid:=gen_random_uuid();
  v_activity_id uuid:=gen_random_uuid();
  v_source_event_id bigint;
  v_start_event_id bigint;
  v_start_replay_id bigint;
  v_arrival_event_id bigint;
  v_arrival_replay_id bigint;
  v_incident_event_id bigint;
  v_incident_replay_id bigint;
  v_completion_event_id bigint;
  v_completion_replay_id bigint;
  v_error text;
  v_status text;
  v_second_deployment_id uuid;
  v_membership_ids uuid[];
  v_created_status text;
  v_creation_event_id bigint;
  v_creation_replay_event_id bigint;
  v_creation_replay_deployment_id uuid;
  v_created_members integer;
  v_replay_members integer;
  v_transition_event_id bigint;
  v_transition_replay_id bigint;
  v_unit_status text;
  v_released_count integer;
  v_capability_code text;
  v_qualification_ref text;
  v_definition_decision_ref text;
  v_definition_grant_id text;
  v_award_decision_ref text;
  v_award_grant_id text;
  v_assessment_ref text;
  v_award_ref text;
  v_handover_incident_id integer;
  v_handover_source_deployment_id uuid;
  v_handover_receiver_deployment_id uuid:=gen_random_uuid();
  v_handover_receiver_actor_ref text;
  v_handover_receiver_event_id bigint;
  v_handover_receiver_appointment_event_id bigint;
  v_handover_receiver_membership_id uuid;
  v_handover_receiver_membership_ids uuid[]:=ARRAY[]::uuid[];
  v_handover_receiver_post_id text:='BP10-HANDOVER-TRAFFIC-POST';
  v_handover_receiver_post_slot smallint;
  v_handover_receiver_position_id text;
  v_handover_receiver_career_id uuid;
  v_handover_receiver_appointment_id uuid:=gen_random_uuid();
  v_handover_activity_id uuid:=gen_random_uuid();
  v_handover_start_event_id bigint;
  v_handover_arrival_event_id bigint;
  v_handover_event_id bigint;
  v_handover_state text;
  v_handover_task_ref text;
  v_handover_deployment_type text;
  v_handover_location_ref text;
  v_handover_authority_ref text;
  v_handover_priority smallint;
  v_handoff_target text;
  v_handoff_kind text;
  v_handoff_id uuid;
  v_handoff_state text;
  v_handoff_event_id bigint;
  v_handoff_replay_event_id bigint;
  v_handoff_source_ref text;
  v_handoff_count integer;
  v_rejected_activity_id uuid:=gen_random_uuid();
  v_rejected_start_event_id bigint;
  v_rejected_arrival_event_id bigint;
  v_rejected_handover_id uuid:=gen_random_uuid();
  v_rejected_handover_event_id bigint;
  v_rejected_handover_replay_event_id bigint;
  v_rejected_handover_state text;
  v_rejected_activity_state text;
  v_coverage_beat_id uuid:='00000000-0000-4000-8000-000000000101';
  v_coverage_plan_id uuid:='00000000-0000-4000-8000-000000000102';
  v_checkpoint_missed_id uuid:='00000000-0000-4000-8000-000000000103';
  v_checkpoint_reached_id uuid:='00000000-0000-4000-8000-000000000104';
  v_checkpoint_second_missed_id uuid:='00000000-0000-4000-8000-000000000105';
  v_checkpoint_event_id uuid;
  v_checkpoint_replay_id uuid;
  v_coverage_reached integer;
  v_coverage_missed integer;
  v_coverage_unverified integer;
  v_coverage_gap integer;
  v_coverage_distinct_activities integer;
  v_coverage_percent numeric;
  v_coverage_gap_percent numeric;
  v_coverage_state text;
  v_coverage_target_minutes integer;
  v_coverage_plan_2_id uuid:='00000000-0000-4000-8000-000000000106';
  v_coverage_lifecycle_state text;
  v_coverage_lifecycle_event_id bigint;
  v_coverage_lifecycle_replay_id bigint;
  v_beat_retire_state text;
  v_beat_retire_event_id bigint;
  v_beat_retire_replay_id bigint;
  v_public_contact_id uuid:=gen_random_uuid();
  v_traffic_activity_id uuid:=gen_random_uuid();
  v_traffic_contact_id uuid:=gen_random_uuid();
  v_traffic_event_id uuid:=gen_random_uuid();
  v_assistance_id uuid:=gen_random_uuid();
  v_contact_state text;
  v_traffic_state text;
  v_assistance_state text;
  v_assistance_event_id bigint;
  v_assistance_replay_id bigint;
  v_traffic_event_id_result bigint;
  v_traffic_replay_event_id bigint;
  v_traffic_completion_event_id bigint;
  v_refusal_incident_id integer;
  v_refusal_deployment_id uuid:=gen_random_uuid();
  v_refusal_event_id bigint;
BEGIN
  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES (v_admin_principal_id,'saltwater-test','bp10-fixture-recruitment-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES (v_admin_principal_id,'recruitment_approver',v_admin_principal_id);

  UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false
  WHERE singleton=1 AND state=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET state=2,player_present=true
  WHERE singleton=1 AND state=1;
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present) THEN
    RAISE EXCEPTION 'BP10 acceptance requires running player-present runtime';
  END IF;

  v_incident_id:=sw_incident.create_incident(
    'police_call','BP08-CALL-RESPONSE-001',
    'Fictional police call for BP08 call-to-response acceptance.',
    'test:bp08-call-taker','BP08-CALL-RESPONSE-CREATE-001',
    NULL,'anonymous','unclassified',3::smallint,'moderate',
    'Central General Hospital, Civic Core','bp02:bp02_node:SWN-01-02','raw','high',NULL
  );
  v_tick := (SELECT world_tick FROM sw_runtime.state WHERE singleton=1);
  IF NOT EXISTS(SELECT 1 FROM sw_geo.entity WHERE entity_code='bp02:bp02_node:SWN-01-01')
     OR NOT EXISTS(SELECT 1 FROM sw_geo.entity WHERE entity_code='bp02:bp02_node:SWN-01-02')
     OR NOT EXISTS(SELECT 1 FROM sw_geo.entity WHERE entity_code='SWR-H10')
     OR NOT EXISTS(SELECT 1 FROM sw_geo.entity WHERE entity_code='SWR-H15')
     OR NOT EXISTS(SELECT 1 FROM sw_incident.incident_source_link
                   WHERE incident_id=v_incident_id AND source_type='police_call'
                     AND source_record_id='BP08-CALL-RESPONSE-001')
     OR NOT EXISTS(SELECT 1 FROM sw_incident.incident_location
                   WHERE incident_id=v_incident_id AND location_ref='bp02:bp02_node:SWN-01-02') THEN
    RAISE EXCEPTION 'BP08 call source or canonical geography linkage failed';
  END IF;
  -- The deployment writer accepts only an assessed incident. Advance the
  -- fictional test incident through the canonical BP12 state transitions.
  PERFORM sw_incident.transition_incident(
    v_incident_id,'AWAITING_TRIAGE','test:bp10','test-authority',
    'Queue incident for integrated Patrol dispatch','BP10-BP11-INCIDENT-TRIAGE-001'
  );
  PERFORM sw_incident.transition_incident(
    v_incident_id,'ASSESSED','test:bp10','test-authority',
    'Incident assessed for Patrol response','BP10-BP11-INCIDENT-ASSESS-001'
  );

  SELECT event_type_id INTO STRICT v_person_created_type
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  SELECT event_type_id INTO STRICT v_population_changed_type
  FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED';
  SELECT event_type_id INTO STRICT v_personnel_appointed_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  SELECT event_type_id INTO STRICT v_career_opened_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  SELECT event_type_id INTO STRICT v_rank_assigned_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  SELECT event_type_id INTO STRICT v_career_post_type
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';

  -- Build four disposable identities: a two-officer outgoing Patrol crew
  -- and a separate two-officer incoming Traffic crew. All fixture records roll back.
  FOR v_i IN 1..4 LOOP
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
    ) VALUES (
      v_person_created_type,clock_timestamp(),v_tick,'person',
      'BP10-ACCEPTANCE:PERSON:'||v_i,
      jsonb_build_object('fixture','bp10-field-activity'),
      'BP10-ACCEPTANCE:PERSON:'||v_i
    ) RETURNING event_id INTO v_source_event_id;
    INSERT INTO sw_people.person(
      given_name,family_name,created_tick,source_ref,last_event_id
    ) VALUES (
      'BP10','Crew-'||v_i,v_tick,'BP10-ACCEPTANCE:PERSON:'||v_i,v_source_event_id
    ) RETURNING person_id INTO v_person_id;
    v_person_ids:=array_append(v_person_ids,v_person_id);

    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_population_changed_type,clock_timestamp(),v_tick,'person',v_person_id,
      'BP10-ACCEPTANCE:POPULATION:'||v_i,
      jsonb_build_object('life_status',1,'scope_status',1),
      'BP10-ACCEPTANCE:POPULATION:'||v_i
    ) RETURNING event_id INTO v_source_event_id;
    INSERT INTO sw_people.population_state(
      person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service
    ) VALUES (v_person_id,1,1,v_tick,v_source_event_id,true);
  END LOOP;

  FOR v_i IN 1..4 LOOP
    v_personnel_id:=gen_random_uuid();
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_personnel_appointed_type,clock_timestamp(),v_tick,'person',v_person_ids[v_i],
      'BP10-ACCEPTANCE:APPOINTMENT:'||v_i,
      jsonb_build_object('personnel_category','sworn_officer','service_standing','established',
                         'authorised_by_principal_id',v_admin_principal_id),
      'BP10-ACCEPTANCE:APPOINTMENT:'||v_i
    ) RETURNING event_id INTO v_source_event_id;
    INSERT INTO sw_police.personnel(
      personnel_id,person_id,service_number,service_standing,service_status,
      personnel_category,supervisor_person_id,appointment_tick,
      appointment_source,appointment_event_id
    ) VALUES (
      v_personnel_id,v_person_ids[v_i],'SWP-BP10-'||lpad(v_i::text,3,'0'),
      'established','active','sworn_officer',
      CASE WHEN v_i=1 THEN v_person_ids[2] ELSE NULL END,
      v_tick,'BP10-ACCEPTANCE',v_source_event_id
    );
    v_personnel_ids:=array_append(v_personnel_ids,v_personnel_id);
  END LOOP;

  SELECT u.unit_id,u.minimum_crew_size INTO STRICT v_unit_id,v_minimum_crew
  FROM sw_police.unit_profile u
  WHERE u.unit_id='SWPS-UNIT-PATROL' AND u.dispatchable AND u.minimum_crew_size=2;
  IF (SELECT count(*) FROM sw_police.authorised_post ap
      JOIN sw_police.position_definition pd USING(position_id)
      WHERE ap.component_id=v_unit_id AND ap.post_status='vacant'
        AND pd.position_type IN ('sworn','mixed')
        AND ((pd.position_id<>'SWPS-POS-UNITSUP'
              AND pd.minimum_rank_order<=1 AND pd.maximum_rank_order>=1)
          OR pd.position_id='SWPS-POS-UNITSUP'))<2 THEN
    RAISE EXCEPTION 'BP10 Patrol acceptance requires one vacant Constable post and one vacant Unit Supervisor post';
  END IF;

  FOR v_i IN 1..4 LOOP
    v_career_id:=gen_random_uuid();
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_career_opened_type,clock_timestamp(),v_tick,'person',v_person_ids[v_i],
      'BP10-ACCEPTANCE:CAREER:'||v_i,
      jsonb_build_object('career_id',v_career_id,'career_stage','established'),
      'BP10-ACCEPTANCE:CAREER:'||v_i
    ) RETURNING event_id INTO v_source_event_id;
    INSERT INTO sw_police.career_episode(
      career_id,player_id,personnel_id,episode_no,career_stage,career_status,
      started_tick,start_event_id
    ) VALUES (
      v_career_id,NULL,v_personnel_ids[v_i],1,'established','active',v_tick,v_source_event_id
    );

    -- The BP07 rank/post guard requires an actual effective substantive rank;
    -- the disposable field-activity crew receives Constable rank explicitly.
    v_rank_assignment_id:=gen_random_uuid();
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_rank_assigned_type,clock_timestamp(),v_tick,'person',v_person_ids[v_i],
      'BP10-ACCEPTANCE:RANK:'||v_i,
      jsonb_build_object('rank_code',CASE WHEN v_i=2 THEN 'SERGEANT' ELSE 'CONSTABLE' END,
        'assignment_type','substantive'),
      'BP10-ACCEPTANCE:RANK:'||v_i
    ) RETURNING event_id INTO v_source_event_id;
    INSERT INTO sw_police.career_rank_assignment(
      rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
      effective_from_tick,source_event_id,decision_ref,authorised_by_principal_id,idempotency_key
    ) VALUES (
      v_rank_assignment_id,v_career_id,v_personnel_ids[v_i],
      CASE WHEN v_i=2 THEN 'SERGEANT' ELSE 'CONSTABLE' END,'substantive',
      v_tick,v_source_event_id,'BP10-ACCEPTANCE-RANK-DECISION',NULL,
      'BP10-ACCEPTANCE:RANK:'||v_i
    );

    IF v_i<=v_minimum_crew THEN
    SELECT ap.post_id,ap.position_id INTO STRICT v_post_id,v_position_id
    FROM sw_police.authorised_post ap
    JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
    WHERE ap.component_id=v_unit_id AND ap.post_status='vacant'
      AND pd.position_type IN ('sworn','mixed')
      AND pd.minimum_rank_order<=CASE WHEN v_i=2 THEN 2 ELSE 1 END
      AND pd.maximum_rank_order>=CASE WHEN v_i=2 THEN 2 ELSE 1 END
      AND (v_i<>2 OR pd.position_id='SWPS-POS-UNITSUP')
    ORDER BY ap.post_id LIMIT 1 FOR UPDATE OF ap;
    v_position_appointment_id:=gen_random_uuid();
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_career_post_type,clock_timestamp(),v_tick,'person',v_person_ids[v_i],
      'BP10-ACCEPTANCE:POST:'||v_i,
      jsonb_build_object('career_id',v_career_id,'post_id',v_post_id),
      'BP10-ACCEPTANCE:POST:'||v_i
    ) RETURNING event_id INTO v_source_event_id;
    INSERT INTO sw_police.career_post_appointment(
      position_appointment_id,career_id,personnel_id,post_id,position_id,
      appointment_type,effective_from_tick,source_event_id,authority_ref,idempotency_key
    ) VALUES (
      v_position_appointment_id,v_career_id,v_personnel_ids[v_i],v_post_id,v_position_id,
      'substantive',v_tick,v_source_event_id,'BP10-ACCEPTANCE-AUTHORITY',
      'BP10-ACCEPTANCE:POST:'||v_i
    );
    END IF;
  END LOOP;

  SELECT p.person_id INTO STRICT v_actor_person_id
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  WHERE m.unit_id=v_unit_id AND p.person_id=v_person_ids[1]
    AND m.effective_from_tick<=v_tick
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=v_tick)
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=v_tick)
    AND p.service_state IN ('active','probationary')
  ORDER BY m.membership_id LIMIT 1;
  v_actor_ref:='officer-person:'||v_actor_person_id::text;
  SELECT 'officer-person:'||p.person_id::text INTO STRICT v_report_reviewer_actor_ref
  FROM sw_police.personnel_service_current p
  WHERE p.person_id<>v_actor_person_id
    AND p.service_state IN ('active','probationary')
  ORDER BY p.person_id LIMIT 1;


  -- Disposable BP30-authorised BP32 definitions, NPC assessment outcomes and
  -- awards. Publish each exact award through the BP32-to-BP06 boundary; never
  -- manufacture a verified BP06 qualification directly in this fixture.
  FOR v_capability_code IN
    SELECT unnest(capability_codes)
    FROM sw_police.unit_profile
    WHERE unit_id=v_unit_id
  LOOP
    v_qualification_ref:='SWPS-QUAL-BP10-TEST-'||
      replace(upper(v_capability_code),'_','-');
    v_definition_decision_ref:='BP32:BP30:TEST:BP10:DEF:'||upper(v_capability_code);
    v_definition_grant_id:='BP30-GRANT-BP10-DEF-'||upper(v_capability_code);

    INSERT INTO sw_governance.authority_grant(
      authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
      scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
    ) VALUES (
      v_definition_grant_id,'BP30:TEST-ROOT','BP32-acceptance-assessor',
      'BP30-TEST-QUALIFICATION','qualification_definition','qualification',
      v_qualification_ref,v_tick,'BP30:TEST-ROOT:BP10',
      'BP10:TEST:DEFINITION-GRANT:'||upper(v_capability_code)
    );
    INSERT INTO sw_governance.governance_decision(
      decision_id,decision_class,decision_status,proposer_ref,approver_ref,
      authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
    ) VALUES (
      v_definition_decision_ref,'qualification_definition','approved',
      'BP10:TEST-DIRECTOR','BP32-acceptance-assessor',v_definition_grant_id,
      'qualification',v_qualification_ref,v_tick,
      'Disposable BP10 acceptance approval for the exact BP32 qualification definition',
      'BP10:TEST:DEFINITION-DECISION:'||upper(v_capability_code),
      'BP10-TEST-DEF-DECISION:'||upper(v_capability_code)
    );

    PERFORM sw_training.register_qualification_definition(
      v_qualification_ref,'acceptance-fixture-v1',
      'BP10 acceptance qualification '||v_capability_code,
      'BP32-acceptance-assessor',
      jsonb_build_object('capability_code',v_capability_code,'fixture','bp10-acceptance'),
      v_definition_decision_ref,'BP32-acceptance-assessor',v_tick,NULL,
      'BP10:TEST:QUALIFICATION-DEFINITION:'||upper(v_capability_code)
    );

    INSERT INTO sw_police.unit_capability_qualification_requirement(
      unit_id,capability_code,qualification_ref,minimum_qualified_members,
      effective_from_tick,approval_ref,source_ref
    ) VALUES (
      v_unit_id,v_capability_code,v_qualification_ref,2,v_tick,
      'BP05:TEST-APPROVAL:BP10','BP32:TEST-STANDARD:BP10'
    );

    FOR v_i IN 1..v_minimum_crew LOOP
      v_assessment_ref:='BP32:ASSESS:BP10:'||upper(v_capability_code)||':'||v_i;
      PERFORM sw_training.record_qualification_assessment_outcome(
        v_assessment_ref,v_personnel_ids[v_i],v_qualification_ref,
        'acceptance-fixture-v1','pass',v_tick,
        'BP32-acceptance-assessor','BP32:METHOD:BP10-PRACTICAL',
        'BP10:TEST:EVIDENCE:'||upper(v_capability_code)||':'||v_i,
        'Disposable BP10 acceptance assessment: all configured capability criteria passed',
        'BP10:TEST:ASSESSMENT-SOURCE:'||upper(v_capability_code)||':'||v_i,
        'BP10-TEST-ASSESSMENT:'||upper(v_capability_code)||':'||v_i
      );

      v_award_decision_ref:='BP32:BP30:TEST:BP10:AWARD:'||upper(v_capability_code)||':'||v_i;
      v_award_grant_id:='BP30-GRANT-BP10-AWARD-'||upper(v_capability_code)||'-'||v_i;
      INSERT INTO sw_governance.authority_grant(
        authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
        scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
      ) VALUES (
        v_award_grant_id,'BP30:TEST-ROOT','BP32-acceptance-assessor',
        'BP30-TEST-QUALIFICATION','qualification_award','qualification',
        v_qualification_ref,v_tick,'BP30:TEST-ROOT:BP10',
        'BP10:TEST:AWARD-GRANT:'||upper(v_capability_code)||':'||v_i
      );
      INSERT INTO sw_governance.governance_decision(
        decision_id,decision_class,decision_status,proposer_ref,approver_ref,
        authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
      ) VALUES (
        v_award_decision_ref,'qualification_award','approved',
        'BP10:TEST-DIRECTOR','BP32-acceptance-assessor',v_award_grant_id,
        'qualification',v_qualification_ref,v_tick,
        'Disposable BP10 acceptance approval for the exact assessed BP32 qualification award',
        'BP10:TEST:AWARD-DECISION:'||upper(v_capability_code)||':'||v_i,
        'BP10-TEST-AWARD-DECISION:'||upper(v_capability_code)||':'||v_i
      );

      v_award_ref:='BP32:AWARD:BP10:'||upper(v_capability_code)||':'||v_i;
      PERFORM sw_training.record_qualification_award(
        v_award_ref,v_personnel_ids[v_i],v_qualification_ref,
        'acceptance-fixture-v1','BP32-acceptance-assessor',
        v_award_decision_ref,'BP32-acceptance-assessor',v_tick,NULL,
        v_assessment_ref,
        'BP10:TEST:AWARD-SOURCE:'||upper(v_capability_code)||':'||v_i,
        'BP10-TEST-AWARD:'||upper(v_capability_code)||':'||v_i
      );
      PERFORM sw_training.publish_qualification_award_to_bp06(
        v_award_ref,
        'Disposable BP10 acceptance fixture published from its exact authorised BP32 award',
        'BP10-TEST-PUBLISH:'||upper(v_capability_code)||':'||v_i
      );
    END LOOP;
  END LOOP;

  -- Establish verified Patrol availability only after its Constable and
  -- Sergeant Unit Supervisor memberships are effective at this world tick.
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='UNIT_STATUS_CHANGED'),
    clock_timestamp(),v_tick,'unit',NULL,'BP10:POSITIVE-PATROL:AVAILABLE',
    jsonb_build_object('unit_id',v_unit_id,'status','available','fixture',true,
      'reason','BP10 integrated authorised-deployment acceptance'),
    'BP10-PATROL-AVAILABLE-001'
  ) RETURNING event_id INTO v_source_event_id;
  INSERT INTO sw_police.unit_status_event(
    unit_id,status,effective_tick,source_event_id,actor_ref,reason,location_ref,source_ref
  ) VALUES (
    v_unit_id,'available',v_tick,v_source_event_id,'test:bp10-patrol-readiness',
    'Disposable integrated Patrol readiness fixture','bp02:bp02_node:SWN-01-01',
    'BP10:POSITIVE-PATROL:AVAILABLE'
  );
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_readiness
    WHERE unit_id=v_unit_id AND operational_status='available'
      AND active_members=2 AND supervisory_members=1
      AND staffing_eligible AND supervision_eligible AND resources_ready
      AND dispatch_eligible AND readiness_reason='ready'
  ) THEN
    RAISE EXCEPTION 'BP10 integration requires positively staffed, supervised and resourced Patrol readiness';
  END IF;

  v_source_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),0,
    'BP10-ACCEPTANCE-DEPLOYMENT-SOURCE-001',v_actor_ref,'bp08',
    'test:bp10:deployment-source',NULL,v_deployment_id,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,objective,authority_ref,
    start_tick,status,priority,source_event_id,idempotency_key,source_ref
  ) VALUES (
    v_deployment_id,v_unit_id,'incident',
    (SELECT incident_ref FROM sw_incident.incident WHERE incident_id=v_incident_id),
    'bp02:bp02_node:SWN-01-02','Fictional BP10 field response','bp10-test-authority',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),
    'active',3,v_source_event_id,'BP10-ACCEPTANCE-DEPLOYMENT-001',
    'test:bp10:deployment'
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT v_deployment_id,m.membership_id,
         (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),
         'incident_response','test:bp10:crew'
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  WHERE m.unit_id=v_unit_id
    AND m.effective_from_tick<=(SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick >= (SELECT world_tick FROM sw_runtime.state WHERE singleton=1))
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick >= (SELECT world_tick FROM sw_runtime.state WHERE singleton=1))
    AND p.service_state IN ('active','probationary')
  ORDER BY m.membership_id
  LIMIT (SELECT minimum_crew_size FROM sw_police.unit_profile WHERE unit_id=v_unit_id);

  SELECT m.membership_id INTO STRICT v_actor_membership_id
  FROM sw_police.unit_deployment_member dm
  JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  WHERE dm.deployment_id=v_deployment_id AND p.person_id=v_actor_person_id
  ORDER BY m.membership_id LIMIT 1;
  SELECT membership_id INTO STRICT v_other_membership_id
  FROM sw_police.unit_deployment_member
  WHERE deployment_id=v_deployment_id AND membership_id<>v_actor_membership_id
  ORDER BY membership_id LIMIT 1;

  BEGIN
    PERFORM * FROM sw_police.start_field_activity(
      gen_random_uuid(),v_deployment_id,'incident_response','officer-person:999999',
      'bp02:bp02_node:SWN-01-01','Unauthorised crew member departure',
      'test:bp10:non-crew','BP10-ACCEPTANCE-NON-CREW-001',
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    );
    RAISE EXCEPTION 'BP10 accepted a field-activity actor outside the assigned deployment crew';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'field activity actor is not assigned to deployment crew' THEN RAISE; END IF;
  END;
  IF EXISTS(SELECT 1 FROM sw_police.field_activity
            WHERE idempotency_key='BP10-ACCEPTANCE-NON-CREW-001') THEN
    RAISE EXCEPTION 'BP10 non-crew rejection persisted a field activity';
  END IF;

  SELECT event_id INTO v_start_event_id
  FROM sw_police.start_field_activity(
    v_activity_id,v_deployment_id,'incident_response',v_actor_ref,
    'bp02:bp02_node:SWN-01-01','Begin response movement',
    'test:bp10:departure','BP10-ACCEPTANCE-START-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_start_replay_id
  FROM sw_police.start_field_activity(
    v_activity_id,v_deployment_id,'incident_response',v_actor_ref,
    'bp02:bp02_node:SWN-01-01','Begin response movement',
    'test:bp10:departure','BP10-ACCEPTANCE-START-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_start_event_id<>v_start_replay_id
     OR (SELECT status FROM sw_police.field_activity WHERE field_activity_id=v_activity_id)<>'en_route' THEN
    RAISE EXCEPTION 'BP10 departure persistence/idempotency failed';
  END IF;

  SELECT event_id INTO v_attendance_event_id
  FROM sw_police.record_field_activity_attendance(
    v_activity_id,v_actor_membership_id,'present',v_actor_ref,
    'Crew leader confirmed own attendance','test:bp10:attendance:actor',
    'BP10-ACCEPTANCE-ATTENDANCE-ACTOR-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_attendance_replay_id
  FROM sw_police.record_field_activity_attendance(
    v_activity_id,v_actor_membership_id,'present',v_actor_ref,
    'Crew leader confirmed own attendance','test:bp10:attendance:actor',
    'BP10-ACCEPTANCE-ATTENDANCE-ACTOR-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_attendance_event_id<>v_attendance_replay_id THEN
    RAISE EXCEPTION 'BP10 attendance idempotent replay failed';
  END IF;

  PERFORM * FROM sw_police.record_field_activity_attendance(
    v_activity_id,v_other_membership_id,'absent',v_actor_ref,
    'Assigned crew member not present at muster','test:bp10:attendance:other',
    'BP10-ACCEPTANCE-ATTENDANCE-OTHER-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  BEGIN
    PERFORM * FROM sw_police.record_field_activity_arrival(
      v_activity_id,v_actor_ref,'bp02:bp02_node:SWN-01-02',
      'Arrival before minimum crew attendance','test:bp10:arrival:early',
      'BP10-ACCEPTANCE-ARRIVAL-LOW-ATTENDANCE-001',
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    );
    RAISE EXCEPTION 'BP10 accepted arrival below minimum crew attendance';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'field activity crew attendance is below minimum' THEN RAISE; END IF;
  END;

  PERFORM * FROM sw_police.record_field_activity_attendance(
    v_activity_id,v_other_membership_id,'present',v_actor_ref,
    'Assigned crew member checked in','test:bp10:attendance:other',
    'BP10-ACCEPTANCE-ATTENDANCE-OTHER-002',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF (SELECT count(*) FROM sw_police.field_activity_attendance
      WHERE field_activity_id=v_activity_id AND attendance_status='present')<>2
     OR (SELECT count(*) FROM sw_police.field_activity_attendance_event
         WHERE field_activity_id=v_activity_id)<>3 THEN
    RAISE EXCEPTION 'BP10 current attendance or immutable attendance history is inconsistent';
  END IF;

  SELECT movement_event_id INTO v_movement_event_id
  FROM sw_police.record_field_activity_movement(
    v_activity_id,'bp02:bp02_node:SWN-01-01','SWR-H10',v_actor_ref,
    'First recorded movement checkpoint','test:bp10:movement:one',
    'BP10-ACCEPTANCE-MOVEMENT-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT movement_event_id INTO v_movement_replay_id
  FROM sw_police.record_field_activity_movement(
    v_activity_id,'bp02:bp02_node:SWN-01-01','SWR-H10',v_actor_ref,
    'First recorded movement checkpoint','test:bp10:movement:one',
    'BP10-ACCEPTANCE-MOVEMENT-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_movement_event_id<>v_movement_replay_id THEN
    RAISE EXCEPTION 'BP10 movement idempotent replay failed';
  END IF;

  BEGIN
    PERFORM * FROM sw_police.record_field_activity_movement(
      v_activity_id,'bp02:bp02_node:SWN-01-01','SWR-H15',v_actor_ref,
      'Invalid movement origin','test:bp10:movement:bad-origin',
      'BP10-ACCEPTANCE-MOVEMENT-BAD-ORIGIN-001',
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    );
    RAISE EXCEPTION 'BP10 accepted a movement checkpoint with a discontinuous origin';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'movement checkpoint does not continue from the recorded current location' THEN RAISE; END IF;
  END;

  SELECT movement_event_id INTO v_second_movement_event_id
  FROM sw_police.record_field_activity_movement(
    v_activity_id,'SWR-H10','bp02:bp02_node:SWN-01-02',v_actor_ref,
    'Final recorded movement checkpoint','test:bp10:movement:two',
    'BP10-ACCEPTANCE-MOVEMENT-002',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT count(*) INTO v_movement_count
  FROM sw_police.field_activity_movement_event
  WHERE field_activity_id=v_activity_id;
  IF v_movement_count<>2 OR v_second_movement_event_id<=v_movement_event_id THEN
    RAISE EXCEPTION 'BP10 movement checkpoint sequence/history is inconsistent';
  END IF;

  SELECT event_id,incident_event_id INTO v_arrival_event_id,v_incident_event_id
  FROM sw_police.record_field_activity_arrival(
    v_activity_id,v_actor_ref,'bp02:bp02_node:SWN-01-02',
    'Arrived at the recorded incident access point',
    'test:bp10:arrival','BP10-ACCEPTANCE-ARRIVAL-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id,incident_event_id INTO v_arrival_replay_id,v_incident_replay_id
  FROM sw_police.record_field_activity_arrival(
    v_activity_id,v_actor_ref,'bp02:bp02_node:SWN-01-02',
    'Arrived at the recorded incident access point',
    'test:bp10:arrival','BP10-ACCEPTANCE-ARRIVAL-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_arrival_event_id<>v_arrival_replay_id
     OR v_incident_event_id<>v_incident_replay_id
     OR v_incident_event_id IS NULL
     OR (SELECT status FROM sw_police.field_activity WHERE field_activity_id=v_activity_id)<>'on_scene'
     OR (SELECT count(*) FROM sw_incident.operational_timeline(v_incident_id)
         WHERE event_code='UNIT_ARRIVED')<>1
     OR NOT EXISTS (
       SELECT 1 FROM sw_incident.operational_timeline(v_incident_id)
       WHERE event_id=v_incident_event_id
         AND attributes->>'field_activity_ref'=v_activity_id::text
         AND attributes->>'assignment_ref'=v_deployment_id::text
         AND attributes->>'unit_ref'=v_unit_id
         AND attributes->>'actor_ref'=v_actor_ref
         AND attributes->>'source_ref'='test:bp10:arrival'
     ) THEN
    RAISE EXCEPTION 'BP10 arrival did not atomically mirror correct provenance into BP12';
  END IF;

   -- Exercise the live coverage-plan/checkpoint writer and evidence projection.
   SELECT beat_state INTO v_status
   FROM sw_police.register_patrol_beat(
     v_coverage_beat_id,'BP10-ACCEPTANCE-BEAT','BP10 Acceptance Beat',
     'bp02:bp02_neighbourhood:SW-D01-N1','SW-GEO-V1',
     'Validate patrol presence from recorded movement checkpoints',
     'routine',v_tick,'BP10-COVERAGE-TEST-V1','BP10:COVERAGE:BEAT',
     v_actor_ref,'BP10-COVERAGE-BEAT-001'
   );
   IF v_status<>'active' THEN
     RAISE EXCEPTION 'BP10 acceptance beat did not become active';
   END IF;
   PERFORM * FROM sw_police.create_patrol_coverage_plan(
     v_coverage_plan_id,1,v_deployment_id,v_tick,NULL,
     'Integrated checkpoint evidence acceptance',
     'Two canonical checkpoints; one confirmed and one missed',
     'One checkpoint remains uncovered',
     'No presence is inferred from planned minutes',
     v_actor_ref,'BP10:COVERAGE:PLAN','BP10-COVERAGE-PLAN-001',
     jsonb_build_array(jsonb_build_object(
       'beat_id',v_coverage_beat_id,'target_order',1,
       'target_presence_minutes',60,
       'coverage_objective','Verify patrol coverage against two checkpoints',
       'checkpoint_refs',jsonb_build_array(
         'bp02:bp02_node:SWN-01-02','bp02:bp02_node:SWN-01-03'
       )
     )),v_tick
   );
   PERFORM * FROM sw_police.activate_patrol_coverage_plan(
     v_coverage_plan_id,v_actor_ref,'Activate the integrated coverage plan',
     'BP10:COVERAGE:ACTIVATE','BP10-COVERAGE-ACTIVATE-001',v_tick
   );
   SELECT reached_checkpoint_count,missed_checkpoint_count,
          unverified_checkpoint_count,checkpoint_gap_count,
          distinct_activities_with_presence,checkpoint_coverage_percent,
          checkpoint_gap_percent,evidence_state,target_presence_minutes
   INTO v_coverage_reached,v_coverage_missed,v_coverage_unverified,
        v_coverage_gap,v_coverage_distinct_activities,v_coverage_percent,
        v_coverage_gap_percent,v_coverage_state,v_coverage_target_minutes
   FROM sw_police.patrol_coverage_evidence(v_coverage_plan_id)
   WHERE beat_id=v_coverage_beat_id;
   IF v_coverage_reached<>0 OR v_coverage_missed<>0
      OR v_coverage_unverified<>2 OR v_coverage_gap<>2
      OR v_coverage_state<>'no_verified_presence'
      OR v_coverage_target_minutes<>60 THEN
     RAISE EXCEPTION 'BP10 planned coverage was incorrectly reported as verified presence';
   END IF;

   SELECT checkpoint_result INTO v_status
   FROM sw_police.record_patrol_checkpoint(
     v_checkpoint_missed_id,v_coverage_plan_id,v_coverage_beat_id,v_activity_id,
     'bp02:bp02_node:SWN-01-02','missed',v_actor_ref,
     'First checkpoint observation was missed before correction',
     'BP10:COVERAGE:POI-005:MISSED','BP10-COVERAGE-POI-005-MISSED-001',v_tick
   );
   SELECT checkpoint_event_id INTO v_checkpoint_event_id
   FROM sw_police.record_patrol_checkpoint(
     v_checkpoint_reached_id,v_coverage_plan_id,v_coverage_beat_id,v_activity_id,
     'bp02:bp02_node:SWN-01-02','reached',v_actor_ref,
     'Recorded movement confirms the checkpoint was reached',
     'BP10:COVERAGE:POI-005:REACHED','BP10-COVERAGE-POI-005-REACHED-001',v_tick
   );
   SELECT checkpoint_event_id INTO v_checkpoint_replay_id
   FROM sw_police.record_patrol_checkpoint(
     v_checkpoint_reached_id,v_coverage_plan_id,v_coverage_beat_id,v_activity_id,
     'bp02:bp02_node:SWN-01-02','reached',v_actor_ref,
     'Recorded movement confirms the checkpoint was reached',
     'BP10:COVERAGE:POI-005:REACHED','BP10-COVERAGE-POI-005-REACHED-001',v_tick
   );
   PERFORM * FROM sw_police.record_patrol_checkpoint(
     v_checkpoint_second_missed_id,v_coverage_plan_id,v_coverage_beat_id,v_activity_id,
     'bp02:bp02_node:SWN-01-03','missed',v_actor_ref,
     'Second checkpoint was not reached during this patrol',
     'BP10:COVERAGE:SWN-01-03:MISSED','BP10-COVERAGE-SWN-01-03-MISSED-001',v_tick
   );
   SELECT reached_checkpoint_count,missed_checkpoint_count,
          unverified_checkpoint_count,checkpoint_gap_count,
          distinct_activities_with_presence,checkpoint_coverage_percent,
          checkpoint_gap_percent,evidence_state,target_presence_minutes
   INTO v_coverage_reached,v_coverage_missed,v_coverage_unverified,
        v_coverage_gap,v_coverage_distinct_activities,v_coverage_percent,
        v_coverage_gap_percent,v_coverage_state,v_coverage_target_minutes
   FROM sw_police.patrol_coverage_evidence(v_coverage_plan_id)
   WHERE beat_id=v_coverage_beat_id;
   IF v_status<>'missed'
      OR v_checkpoint_event_id<>v_checkpoint_replay_id
      OR v_coverage_reached<>1 OR v_coverage_missed<>1
      OR v_coverage_unverified<>0 OR v_coverage_gap<>1
      OR v_coverage_distinct_activities<>1
      OR v_coverage_percent<>50.0 OR v_coverage_gap_percent<>50.0
      OR v_coverage_state<>'verified_checkpoint_presence'
      OR v_coverage_target_minutes<>60 THEN
     RAISE EXCEPTION 'BP10 latest-outcome coverage variance did not reconcile actual checkpoint evidence';
   END IF;

   SELECT plan_state,event_id INTO v_coverage_lifecycle_state,v_coverage_lifecycle_event_id
   FROM sw_police.supersede_patrol_coverage_plan(
     v_coverage_plan_id,v_actor_ref,'Replace the measured plan with a new version',
     'BP10:COVERAGE:SUPERSEDE','BP10-COVERAGE-SUPERSEDE-001',v_tick
   );
   SELECT event_id INTO v_coverage_lifecycle_replay_id
   FROM sw_police.supersede_patrol_coverage_plan(
     v_coverage_plan_id,v_actor_ref,'Replace the measured plan with a new version',
     'BP10:COVERAGE:SUPERSEDE','BP10-COVERAGE-SUPERSEDE-001',v_tick
   );
   IF v_coverage_lifecycle_state<>'superseded'
      OR v_coverage_lifecycle_event_id<>v_coverage_lifecycle_replay_id THEN
     RAISE EXCEPTION 'BP10 coverage-plan supersession failed idempotency or lifecycle state';
   END IF;
   PERFORM * FROM sw_police.create_patrol_coverage_plan(
     v_coverage_plan_2_id,2,v_deployment_id,v_tick,NULL,
     'Version two cancellation acceptance',
     'New version supersedes the measured plan',
     'Coverage not yet executed',
     'No presence inferred from planning',
     v_actor_ref,'BP10:COVERAGE:PLAN:V2','BP10-COVERAGE-PLAN-V2-001',
     jsonb_build_array(jsonb_build_object(
       'beat_id',v_coverage_beat_id,'target_order',1,
       'target_presence_minutes',30,
       'coverage_objective','Validate second plan version lifecycle',
       'checkpoint_refs',jsonb_build_array('bp02:bp02_node:SWN-01-02')
     )),v_tick
   );
   SELECT plan_state,event_id INTO v_coverage_lifecycle_state,v_coverage_lifecycle_event_id
   FROM sw_police.cancel_patrol_coverage_plan(
     v_coverage_plan_2_id,v_actor_ref,'Plan version two is cancelled before execution',
     'BP10:COVERAGE:CANCEL','BP10-COVERAGE-CANCEL-001',v_tick
   );
   SELECT event_id INTO v_coverage_lifecycle_replay_id
   FROM sw_police.cancel_patrol_coverage_plan(
     v_coverage_plan_2_id,v_actor_ref,'Plan version two is cancelled before execution',
     'BP10:COVERAGE:CANCEL','BP10-COVERAGE-CANCEL-001',v_tick
   );
   IF v_coverage_lifecycle_state<>'cancelled'
      OR v_coverage_lifecycle_event_id<>v_coverage_lifecycle_replay_id THEN
     RAISE EXCEPTION 'BP10 coverage-plan cancellation failed idempotency or lifecycle state';
   END IF;
   SELECT beat_state,event_id INTO v_beat_retire_state,v_beat_retire_event_id
   FROM sw_police.retire_patrol_beat(
     v_coverage_beat_id,v_actor_ref,'Coverage acceptance beat retired after both plans closed',
     'BP10:COVERAGE:BEAT:RETIRE','BP10-COVERAGE-BEAT-RETIRE-001',v_tick
   );
   SELECT event_id INTO v_beat_retire_replay_id
   FROM sw_police.retire_patrol_beat(
     v_coverage_beat_id,v_actor_ref,'Coverage acceptance beat retired after both plans closed',
     'BP10:COVERAGE:BEAT:RETIRE','BP10-COVERAGE-BEAT-RETIRE-001',v_tick
   );
   IF v_beat_retire_state<>'retired'
      OR v_beat_retire_event_id<>v_beat_retire_replay_id THEN
     RAISE EXCEPTION 'BP10 patrol beat retirement failed idempotency or lifecycle state';
   END IF;

  -- Anonymous voluntary contact and assistance request remain distinct
  -- from identity verification, detention and confirmed dispatch.
  SELECT contact_state INTO v_contact_state
  FROM sw_police.start_field_activity_contact(
    v_public_contact_id,v_activity_id,'public_assistance',NULL,'unknown',
    'A member of the public asked for directions and declined further assistance',
    'declined','not_detained',NULL,'bp02:bp02_node:SWN-01-02',
    v_actor_ref,'BP10:CONTACT:PUBLIC','BP10-CONTACT-PUBLIC-001',v_tick
  );
  PERFORM * FROM sw_police.end_field_activity_contact(
    v_public_contact_id,'voluntary_contact_concluded',
    'bp02:bp02_node:SWN-01-02',v_actor_ref,
    'BP10:CONTACT:PUBLIC:END','BP10-CONTACT-PUBLIC-END-001',v_tick
  );
  IF v_contact_state<>'open'
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.field_activity_contact
       WHERE contact_id=v_public_contact_id
         AND contact_state='ended' AND person_ref IS NULL
         AND identity_status='unknown' AND consent_state='declined'
         AND detention_state='not_detained'
     ) THEN
    RAISE EXCEPTION 'BP10 anonymous voluntary contact incorrectly inferred identity or detention';
  END IF;
  SELECT request_state,event_id INTO v_assistance_state,v_assistance_event_id
  FROM sw_police.request_field_activity_assistance(
    v_assistance_id,v_activity_id,'backup','urgent',
    'Request assistance for an evolving roadside safety concern',
    'bp02:bp02_node:SWN-01-02',v_actor_ref,
    'BP10:ASSISTANCE:BACKUP','BP10-ASSISTANCE-BACKUP-001',v_tick
  );
  SELECT event_id INTO v_assistance_replay_id
  FROM sw_police.request_field_activity_assistance(
    v_assistance_id,v_activity_id,'backup','urgent',
    'Request assistance for an evolving roadside safety concern',
    'bp02:bp02_node:SWN-01-02',v_actor_ref,
    'BP10:ASSISTANCE:BACKUP','BP10-ASSISTANCE-BACKUP-001',v_tick
  );
  IF v_assistance_state<>'requested'
     OR v_assistance_event_id<>v_assistance_replay_id
     OR (SELECT count(*) FROM sw_police.field_activity_assistance_history(v_activity_id,10))<>1 THEN
    RAISE EXCEPTION 'BP10 assistance request must remain distinct from acknowledgement or arrival';
  END IF;

  SELECT event_id INTO v_observation_event_id
  FROM sw_police.record_field_activity_observation(
    v_observation_id,v_activity_id,'road_hazard',
    'A damaged traffic signal is causing conflicting movements at the junction.',
    'asset:SW-TEST-SIGNAL-01',NULL,v_actor_ref,
    'Record a road safety hazard during field attendance',
    'test:bp10:observation:road-hazard','BP10-ACCEPTANCE-OBSERVATION-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_observation_replay_id
  FROM sw_police.record_field_activity_observation(
    v_observation_id,v_activity_id,'road_hazard',
    'A damaged traffic signal is causing conflicting movements at the junction.',
    'asset:SW-TEST-SIGNAL-01',NULL,v_actor_ref,
    'Record a road safety hazard during field attendance',
    'test:bp10:observation:road-hazard','BP10-ACCEPTANCE-OBSERVATION-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_observation_event_id<>v_observation_replay_id
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.field_activity_observation
       WHERE observation_id=v_observation_id
         AND field_activity_id=v_activity_id
         AND observation_type='road_hazard'
         AND location_ref='bp02:bp02_node:SWN-01-02'
         AND actor_ref=v_actor_ref
         AND subject_ref='asset:SW-TEST-SIGNAL-01'
     ) THEN
    RAISE EXCEPTION 'BP10 field observation persistence or idempotent replay failed';
  END IF;

  SELECT count(*) INTO v_observation_history_count
  FROM sw_police.field_activity_observation_history(v_activity_id,10)
  WHERE observation_id=v_observation_id
    AND field_activity_id=v_activity_id
    AND observation_type='road_hazard'
    AND actor_ref=v_actor_ref
    AND location_ref='bp02:bp02_node:SWN-01-02';
  IF v_observation_history_count<>1 THEN
    RAISE EXCEPTION 'BP10 bounded observation history projection failed';
  END IF;

  BEGIN
    PERFORM * FROM sw_police.record_field_activity_observation(
      gen_random_uuid(),v_activity_id,'road_hazard',
      'Conflicting duplicate observation payload',NULL,NULL,v_actor_ref,
      'Conflicting replay','test:bp10:observation:road-hazard',
      'BP10-ACCEPTANCE-OBSERVATION-001',
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    );
    RAISE EXCEPTION 'BP10 accepted a conflicting field observation replay';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'field activity observation idempotency key conflicts with prior record' THEN RAISE; END IF;
  END;

  SELECT event_id INTO v_completion_event_id
  FROM sw_police.complete_field_activity(
    v_activity_id,v_actor_ref,'Incident attendance task completed',
    'test:bp10:completion','BP10-ACCEPTANCE-COMPLETE-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_completion_replay_id
  FROM sw_police.complete_field_activity(
    v_activity_id,v_actor_ref,'Incident attendance task completed',
    'test:bp10:completion','BP10-ACCEPTANCE-COMPLETE-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT status INTO v_status FROM sw_police.field_activity WHERE field_activity_id=v_activity_id;
  IF v_completion_event_id<>v_completion_replay_id OR v_status<>'completed'
     OR (SELECT count(*) FROM sw_police.field_activity_event
         WHERE field_activity_id=v_activity_id)<>3 THEN
    RAISE EXCEPTION 'BP10 field activity completion/history/idempotency failed';
  END IF;

  -- Exercise every BP10-owned cross-division handoff boundary using evidence
  -- already recorded on this completed activity. Target divisions retain
  -- ownership of their own records and acknowledgements.
  FOR v_handoff_target,v_handoff_kind IN
    SELECT * FROM (VALUES
      ('BP15','case_referral'),
      ('BP16','investigation_referral'),
      ('BP19','interview_referral'),
      ('BP20','surveillance_referral'),
      ('BP21','intelligence_referral'),
      ('BP22','scene_protection'),
      ('BP23','exhibit_referral'),
      ('BP25','arrest_referral'),
      ('BP26','custody_referral'),
      ('BP30','interagency_authority_request'),
      ('BP31','professional_standards_referral'),
      ('BP35','environment_disruption_report'),
      ('BP41','performance_metric_source'),
      ('BP42','access_control_request')
    ) AS target_contract(target_division,handoff_kind)
  LOOP
    v_handoff_id:=gen_random_uuid();
    v_handoff_source_ref:='BP10:EXTERNAL-HANDOFF:'||v_handoff_target;
    SELECT handoff_state,event_id INTO STRICT v_handoff_state,v_handoff_event_id
    FROM sw_police.request_field_activity_external_handoff(
      v_handoff_id,v_activity_id,v_handoff_target,v_handoff_kind,
      jsonb_build_array('test:bp10:observation:road-hazard'),
      (SELECT authority_ref FROM sw_police.field_activity
       WHERE field_activity_id=v_activity_id),
      v_actor_ref,
      'Transfer a source-bounded field observation to its owning division',
      v_handoff_source_ref,
      'BP10-ACCEPTANCE-EXTERNAL-HANDOFF:'||v_handoff_target,
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    );
    SELECT event_id INTO STRICT v_handoff_replay_event_id
    FROM sw_police.request_field_activity_external_handoff(
      v_handoff_id,v_activity_id,v_handoff_target,v_handoff_kind,
      jsonb_build_array('test:bp10:observation:road-hazard'),
      (SELECT authority_ref FROM sw_police.field_activity
       WHERE field_activity_id=v_activity_id),
      v_actor_ref,
      'Transfer a source-bounded field observation to its owning division',
      v_handoff_source_ref,
      'BP10-ACCEPTANCE-EXTERNAL-HANDOFF:'||v_handoff_target,
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    );
    IF v_handoff_state<>'queued'
       OR v_handoff_event_id IS NULL
       OR v_handoff_event_id<>v_handoff_replay_event_id
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.field_activity_external_handoff_queue(v_handoff_target,10) q
         WHERE q.handoff_id=v_handoff_id
           AND q.field_activity_id=v_activity_id
           AND q.handoff_kind=v_handoff_kind
           AND q.source_refs=jsonb_build_array('test:bp10:observation:road-hazard')
       ) THEN
      RAISE EXCEPTION 'BP10 external handoff boundary failed for target %',v_handoff_target;
    END IF;
  END LOOP;
  SELECT count(*) INTO v_handoff_count
  FROM sw_police.field_activity_external_handoff
  WHERE field_activity_id=v_activity_id;
  IF v_handoff_count<>14
     OR (SELECT count(*) FROM sw_police.field_activity_external_handoff_history(v_activity_id,20))<>14 THEN
    RAISE EXCEPTION 'BP10 did not persist and expose all 14 typed cross-division handoff requests';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.field_activity_review(v_activity_id)
    WHERE field_activity_id=v_activity_id AND status='completed'
      AND completed_tick=(SELECT completed_tick FROM sw_police.field_activity
                          WHERE field_activity_id=v_activity_id)
      AND unit_id=v_unit_id AND deployment_id=v_deployment_id
  ) THEN
    RAISE EXCEPTION 'BP10 single-activity review projection did not return the completed activity';
  END IF;

  -- Submit an attributable field report, return it for correction, then
  -- append a second version and independently accept it. The original remains.
  SELECT event_id INTO v_report_event_id
  FROM sw_police.submit_field_activity_report(
    v_report_1_id,v_activity_id,1,NULL,
    'Officer attended the reported location, recorded the observed circumstances and completed the assigned response.',
    v_actor_ref,'Initial operational report for the completed activity.',
    'test:bp10:field-report:v1','BP10-ACCEPTANCE-FIELD-REPORT-V1',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_report_replay_event_id
  FROM sw_police.submit_field_activity_report(
    v_report_1_id,v_activity_id,1,NULL,
    'Officer attended the reported location, recorded the observed circumstances and completed the assigned response.',
    v_actor_ref,'Initial operational report for the completed activity.',
    'test:bp10:field-report:v1','BP10-ACCEPTANCE-FIELD-REPORT-V1',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_report_event_id<>v_report_replay_event_id THEN
    RAISE EXCEPTION 'BP10 field report idempotent replay created a duplicate event';
  END IF;

  SELECT event_id INTO v_report_review_event_id
  FROM sw_police.review_field_activity_report(
    v_report_review_1_id,v_report_1_id,'returned',v_report_reviewer_actor_ref,
    'Clarify the chronology and separate direct observation from the reported allegation.',
    'test:bp10:field-report-review:v1','BP10-ACCEPTANCE-FIELD-REPORT-REVIEW-V1',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_report_review_replay_event_id
  FROM sw_police.review_field_activity_report(
    v_report_review_1_id,v_report_1_id,'returned',v_report_reviewer_actor_ref,
    'Clarify the chronology and separate direct observation from the reported allegation.',
    'test:bp10:field-report-review:v1','BP10-ACCEPTANCE-FIELD-REPORT-REVIEW-V1',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_report_review_event_id<>v_report_review_replay_event_id THEN
    RAISE EXCEPTION 'BP10 report review idempotent replay created a duplicate event';
  END IF;

  SELECT event_id INTO v_report_event_id
  FROM sw_police.submit_field_activity_report(
    v_report_2_id,v_activity_id,2,v_report_1_id,
    'Revised report: the officer attended the reported location, recorded only directly observed circumstances, attributed the original allegation to its source and completed the assigned response.',
    v_actor_ref,'Correction following independent report review.',
    'test:bp10:field-report:v2','BP10-ACCEPTANCE-FIELD-REPORT-V2',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_report_review_event_id
  FROM sw_police.review_field_activity_report(
    v_report_review_2_id,v_report_2_id,'accepted',v_report_reviewer_actor_ref,
    'Revised report now distinguishes observation, attribution and outcome.',
    'test:bp10:field-report-review:v2','BP10-ACCEPTANCE-FIELD-REPORT-REVIEW-V2',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT count(*) INTO v_report_history_count
  FROM sw_police.field_activity_report_history(v_activity_id,20);
  SELECT review_state INTO v_report_state
  FROM sw_police.field_activity_report_history(v_activity_id,20)
  WHERE report_version=2;
  IF v_report_history_count<>2 OR v_report_state<>'accepted'
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.field_activity_report_history(v_activity_id,20)
       WHERE report_version=1 AND review_state='returned'
         AND activity_end_tick=(SELECT completed_tick FROM sw_police.field_activity
                                WHERE field_activity_id=v_activity_id)
     ) THEN
    RAISE EXCEPTION 'BP10 report amendment/review history failed';
  END IF;
  BEGIN
    UPDATE sw_police.field_activity_report
    SET narrative='attempted mutation'
    WHERE report_id=v_report_1_id;
    RAISE EXCEPTION 'BP10 append-only report ledger accepted an update';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='BP10 append-only report ledger accepted an update' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_police.record_field_activity_arrival(
      v_activity_id,v_actor_ref,'SWGEO-DIFFERENT',
      'Conflicting arrival replay','test:bp10:arrival',
      'BP10-ACCEPTANCE-ARRIVAL-CONFLICT-001',
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    );
    RAISE EXCEPTION 'BP10 conflicting arrival replay was accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'field activity arrival already recorded with different details' THEN RAISE; END IF;
  END;

  -- BP11 deployment lifecycle E2E: complete the field-response deployment,
  -- then run a second deployment through issue, acknowledgement, mobilisation,
  -- operational start and return. The same crew is reusable only after release.
  PERFORM * FROM sw_police.transition_unit_deployment(
    v_deployment_id,'active','completed','completed',v_actor_ref,
    'Complete the initial field-response deployment',
    'test:bp11:first-return','BP10-BP11-FIRST-RETURN-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT count(*) INTO v_released_count
  FROM sw_police.unit_deployment_member
  WHERE deployment_id=v_deployment_id AND released_tick IS NOT NULL;
  IF v_released_count<>v_minimum_crew THEN
    RAISE EXCEPTION 'BP11 first return did not release every assigned crew member';
  END IF;

  v_tick:=(SELECT world_tick FROM sw_runtime.state WHERE singleton=1);
  SELECT array_agg(m.membership_id ORDER BY m.membership_id)
  INTO STRICT v_membership_ids
  FROM sw_police.unit_deployment_member dm
  JOIN sw_police.unit_membership m USING(membership_id)
  WHERE dm.deployment_id=v_deployment_id;
  -- Negative deployment gates: Traffic remains unavailable, and a Patrol crew
  -- below the required minimum must both be rejected before any deployment write.
  BEGIN
    PERFORM * FROM sw_police.create_authorised_unit_deployment(
      'SWPS-UNIT-TRAFFIC','traffic',v_incident_id,v_membership_ids,
      'Invalid unavailable Traffic dispatch',3::smallint,
      v_actor_ref,'bp11-test-authority','test:bp11:traffic-negative',
      'BP10-BP11-TRAFFIC-NEGATIVE-001',v_tick
    );
    RAISE EXCEPTION 'BP11 accepted deployment to unavailable Traffic';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'unit is not dispatch eligible: unit_not_verified_available' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM * FROM sw_police.create_authorised_unit_deployment(
      v_unit_id,'patrol',v_incident_id,ARRAY[v_membership_ids[1]],
      'Invalid understrength Patrol dispatch',3::smallint,
      v_actor_ref,'bp11-test-authority','test:bp11:understrength-negative',
      'BP10-BP11-UNDERSTRENGTH-NEGATIVE-001',v_tick
    );
    RAISE EXCEPTION 'BP11 accepted Patrol crew below minimum strength';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'crew membership is invalid or below minimum staffing' THEN RAISE; END IF;
  END;

  SELECT d.deployment_id,d.status,d.event_id,d.assigned_members
  INTO STRICT v_second_deployment_id,v_created_status,v_creation_event_id,v_created_members
  FROM sw_police.create_authorised_unit_deployment(
    v_unit_id,'patrol',v_incident_id,v_membership_ids,
    'BP11 full lifecycle acceptance deployment',3::smallint,
    v_actor_ref,'bp11-test-authority','test:bp11:second-deployment',
    'BP10-BP11-SECOND-DEPLOYMENT-001',v_tick
  ) d;
  SELECT d.deployment_id,d.event_id,d.assigned_members
  INTO STRICT v_creation_replay_deployment_id,v_creation_replay_event_id,v_replay_members
  FROM sw_police.create_authorised_unit_deployment(
    v_unit_id,'patrol',v_incident_id,v_membership_ids,
    'BP11 full lifecycle acceptance deployment',3::smallint,
    v_actor_ref,'bp11-test-authority','test:bp11:second-deployment',
    'BP10-BP11-SECOND-DEPLOYMENT-001',v_tick
  ) d;
  IF v_created_status<>'authorised'
     OR v_creation_replay_deployment_id<>v_second_deployment_id
     OR v_creation_replay_event_id<>v_creation_event_id
     OR v_created_members<>v_minimum_crew OR v_replay_members<>v_minimum_crew
     OR (SELECT source_event_id FROM sw_police.unit_deployment
         WHERE deployment_id=v_second_deployment_id)<>v_creation_event_id
     OR (SELECT count(*) FROM sw_police.unit_deployment_member
         WHERE deployment_id=v_second_deployment_id AND released_tick IS NULL)<>v_minimum_crew
     OR (SELECT count(*) FROM sw_police.unit_deployment_event
         WHERE deployment_id=v_second_deployment_id AND event_kind='authorised')<>1 THEN
    RAISE EXCEPTION 'BP11 authorised creation writer, exact replay or complete crew provenance failed';
  END IF;

  -- A second active deployment cannot reserve the same crew again.
  BEGIN
    PERFORM * FROM sw_police.create_authorised_unit_deployment(
      v_unit_id,'patrol',v_incident_id,v_membership_ids,
      'Conflicting duplicate Patrol crew deployment',3::smallint,
      v_actor_ref,'bp11-test-authority','test:bp11:double-booking',
      'BP10-BP11-DOUBLE-BOOKING-001',v_tick
    );
    RAISE EXCEPTION 'BP11 accepted a second active deployment for the same crew';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'unit already has an active deployment' THEN RAISE; END IF;
  END;

  PERFORM sw_incident.transition_incident(
    v_incident_id,'ALLOCATED','test:bp08','test-authority',
    'Suitable Patrol unit allocated to the police call','BP10-BP08-ALLOCATED-001'
  );
  SELECT event_id INTO v_transition_event_id
  FROM sw_police.transition_unit_deployment(
    v_second_deployment_id,'authorised','issued','issued',v_actor_ref,
    'Dispatch order issued','test:bp11:issued','BP10-BP11-ISSUED-001',v_tick
  );
  SELECT event_id INTO v_transition_replay_id
  FROM sw_police.transition_unit_deployment(
    v_second_deployment_id,'authorised','issued','issued',v_actor_ref,
    'Dispatch order issued','test:bp11:issued','BP10-BP11-ISSUED-001',v_tick
  );
  PERFORM sw_incident.transition_incident(
    v_incident_id,'DISPATCHED','test:bp08','test-authority',
    'Dispatch order issued to Patrol unit','BP10-BP08-DISPATCHED-001'
  );
  IF v_transition_event_id<>v_transition_replay_id
     OR (SELECT operational_status FROM sw_police.unit_current_status
         WHERE unit_id=v_unit_id)<>'committed' THEN
    RAISE EXCEPTION 'BP11 issue transition or exact replay did not commit the unit';
  END IF;

  PERFORM * FROM sw_police.transition_unit_deployment(
    v_second_deployment_id,'issued','acknowledged','acknowledged',v_actor_ref,
    'Crew acknowledged dispatch','test:bp11:acknowledged',
    'BP10-BP11-ACKNOWLEDGED-001',v_tick
  );
  PERFORM * FROM sw_police.transition_unit_deployment(
    v_second_deployment_id,'acknowledged','mobilising','mobilising',v_actor_ref,
    'Crew mobilising','test:bp11:mobilising','BP10-BP11-MOBILISING-001',v_tick
  );
  PERFORM sw_incident.transition_incident(
    v_incident_id,'RESPONDING','test:bp08','test-authority',
    'Patrol unit mobilised and is responding','BP10-BP08-RESPONDING-001'
  );
  IF (SELECT operational_status FROM sw_police.unit_current_status
      WHERE unit_id=v_unit_id)<>'deployed' THEN
    RAISE EXCEPTION 'BP11 mobilisation did not mark the unit deployed';
  END IF;

  PERFORM * FROM sw_police.transition_unit_deployment(
    v_second_deployment_id,'mobilising','active','started',v_actor_ref,
    'Crew commenced operational response','test:bp11:started',
    'BP10-BP11-STARTED-001',v_tick
  );
  PERFORM sw_incident.transition_incident(
    v_incident_id,'ATTENDED','test:bp08','test-authority',
    'Unit attendance confirmed at canonical incident location','BP10-BP08-ATTENDED-001'
  );
  PERFORM * FROM sw_police.transition_unit_deployment(
    v_second_deployment_id,'active','completed','completed',v_actor_ref,
    'Crew returned and deployment completed','test:bp11:completed',
    'BP10-BP11-COMPLETED-001',v_tick
  );
  PERFORM sw_incident.transition_incident(
    v_incident_id,'RESOLVED','test:bp08','test-authority',
    'Call response completed after attendance and unit return',
    'BP10-BP08-RESOLVED-001',NULL,'resolved'
  );

  SELECT operational_status INTO v_unit_status
  FROM sw_police.unit_current_status WHERE unit_id=v_unit_id;
  SELECT count(*) INTO v_released_count
  FROM sw_police.unit_deployment_member
  WHERE deployment_id=v_second_deployment_id AND released_tick=v_tick;
  IF (SELECT status FROM sw_incident.incident WHERE incident_id=v_incident_id)<>'RESOLVED'
     OR (SELECT count(*) FROM sw_incident.incident_event
         WHERE incident_id=v_incident_id AND event_kind='state_changed')<7
     OR (SELECT location_ref FROM sw_incident.incident_location WHERE incident_id=v_incident_id AND location_role='primary')<>'bp02:bp02_node:SWN-01-02'
     OR (SELECT location_ref FROM sw_police.unit_deployment
         WHERE deployment_id=v_second_deployment_id)<>'bp02:bp02_node:SWN-01-02'
     OR (SELECT location_ref FROM sw_police.unit_status_event
         WHERE unit_id=v_unit_id AND source_ref='BP10:POSITIVE-PATROL:AVAILABLE')<>'bp02:bp02_node:SWN-01-01'
     OR (SELECT status FROM sw_police.unit_deployment
      WHERE deployment_id=v_second_deployment_id)<>'completed'
     OR v_unit_status<>'available'
     OR v_released_count<>v_minimum_crew
     OR (SELECT count(*) FROM sw_police.unit_deployment_event
         WHERE deployment_id=v_second_deployment_id)<>6
     OR (SELECT count(*) FROM sw_incident.operational_timeline(v_incident_id)
         WHERE event_code='DISPATCH_ACKNOWLEDGED'
           AND attributes->>'dispatch_ref'='deployment:'||v_second_deployment_id::text)<>1 THEN
    RAISE EXCEPTION 'BP11 complete deployment/acknowledgement/return lifecycle failed: status %, unit %, released %',
      (SELECT status FROM sw_police.unit_deployment
       WHERE deployment_id=v_second_deployment_id),v_unit_status,v_released_count;
  END IF;

  -- Real database refusal path: a dispatched unit rejects the task, the
  -- deployment is closed as rejected, and the incident remains queued for a
  -- later NPC Director replacement attempt.
  v_refusal_incident_id:=sw_incident.create_incident(
    'police_call','BP11-REFUSAL-RETRY-INCIDENT-001',
    'Fictional call for BP11 refusal and replacement acceptance.',
    'test:bp11:refusal-call-taker','BP11-REFUSAL-INCIDENT-CREATE-001',
    NULL,'anonymous','unclassified',2::smallint,'moderate',
    'Central General Hospital, Civic Core','bp02:bp02_node:SWN-01-02','raw','high',NULL
  );
  PERFORM sw_incident.transition_incident(
    v_refusal_incident_id,'AWAITING_TRIAGE','test:bp11','test-authority',
    'Queue the refusal-retry test call','BP11-REFUSAL-INCIDENT-TRIAGE-001'
  );
  PERFORM sw_incident.transition_incident(
    v_refusal_incident_id,'ASSESSED','test:bp11','test-authority',
    'Assess the refusal-retry test call','BP11-REFUSAL-INCIDENT-ASSESS-001'
  );
  SELECT deployment_id INTO STRICT v_refusal_deployment_id
  FROM sw_police.create_authorised_unit_deployment(
    v_unit_id,'patrol',v_refusal_incident_id,v_membership_ids,
    'Patrol deployment reserved for refusal/retry acceptance',2::smallint,
    v_actor_ref,'bp11-test-authority','test:bp11:refusal:source',
    'BP11-REFUSAL-SOURCE-DEPLOYMENT-001',v_tick
  );
  PERFORM sw_incident.transition_incident(
    v_refusal_incident_id,'ALLOCATED','test:bp11','test-authority',
    'Allocate the refusal-retry test call to Patrol','BP11-REFUSAL-INCIDENT-ALLOCATED-001'
  );
  PERFORM * FROM sw_police.transition_unit_deployment(
    v_refusal_deployment_id,'authorised','issued','issued',v_actor_ref,
    'Issue the refusal-retry test dispatch','test:bp11:refusal:issued',
    'BP11-REFUSAL-ISSUED-001',v_tick
  );
  SELECT event_id INTO STRICT v_refusal_event_id
  FROM sw_police.transition_unit_deployment(
    v_refusal_deployment_id,'issued','rejected','rejected',v_actor_ref,
    'Crew explicitly refuses the assigned incident','test:bp11:refusal:rejected',
    'BP11-REFUSAL-REJECTED-001',v_tick
  );
  IF (SELECT status FROM sw_police.unit_deployment
      WHERE deployment_id=v_refusal_deployment_id)<>'rejected'
     OR (SELECT actual_end_tick FROM sw_police.unit_deployment
         WHERE deployment_id=v_refusal_deployment_id)<>v_tick
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.unit_deployment_event
       WHERE deployment_id=v_refusal_deployment_id
         AND event_kind='rejected' AND prior_status='issued'
         AND resulting_status='rejected' AND effective_tick=v_tick
         AND source_ref='test:bp11:refusal:rejected'
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_core.simulation_event
       WHERE event_id=v_refusal_event_id
         AND idempotency_key='BP11-REFUSAL-REJECTED-001'
     )
     OR (SELECT status FROM sw_incident.incident
         WHERE incident_id=v_refusal_incident_id)<>'ALLOCATED' THEN
    RAISE EXCEPTION 'BP11 refusal was not durably recorded or incident was not left available for retry';
  END IF;

  -- End-to-end two-sided Director handover: active Patrol source, distinct
  -- Traffic receiving deployment, separate officers, and an explicit accept.
  v_handover_incident_id:=sw_incident.create_incident(
    'police_call','BP10-HANDOVER-INCIDENT-001',
    'Fictional call for two-sided BP10 shift handover acceptance.',
    'test:bp10:handover-call-taker','BP10-HANDOVER-INCIDENT-CREATE-001',
    NULL,'anonymous','unclassified',3::smallint,'moderate',
    'Central General Hospital, Civic Core','bp02:bp02_node:SWN-01-02','raw','high',NULL
  );
  PERFORM sw_incident.transition_incident(
    v_handover_incident_id,'AWAITING_TRIAGE','test:bp10','test-authority',
    'Queue the shift-handover test call','BP10-HANDOVER-INCIDENT-TRIAGE-001'
  );
  PERFORM sw_incident.transition_incident(
    v_handover_incident_id,'ASSESSED','test:bp10','test-authority',
    'Assess the shift-handover test call','BP10-HANDOVER-INCIDENT-ASSESS-001'
  );
  v_tick:=(SELECT world_tick FROM sw_runtime.state WHERE singleton=1);
  SELECT d.deployment_id INTO STRICT v_handover_source_deployment_id
  FROM sw_police.create_authorised_unit_deployment(
    v_unit_id,'patrol',v_handover_incident_id,v_membership_ids,
    'Source Patrol deployment for shift handover acceptance',3::smallint,
    v_actor_ref,'test-authority','BP10-HANDOVER-SOURCE-DEPLOYMENT',
    'BP10-HANDOVER-SOURCE-DEPLOYMENT-001',v_tick
  ) d;
  PERFORM * FROM sw_police.transition_unit_deployment(
    v_handover_source_deployment_id,'authorised','issued','issued',
    v_actor_ref,'Source Patrol deployment order issued','BP10-HANDOVER-SOURCE-ISSUED',
    'BP10-HANDOVER-SOURCE-ISSUED-001',v_tick
  );
  PERFORM * FROM sw_police.transition_unit_deployment(
    v_handover_source_deployment_id,'issued','acknowledged','acknowledged',
    v_actor_ref,'Source Patrol crew acknowledged','BP10-HANDOVER-SOURCE-ACK',
    'BP10-HANDOVER-SOURCE-ACK-001',v_tick
  );
  PERFORM * FROM sw_police.transition_unit_deployment(
    v_handover_source_deployment_id,'acknowledged','mobilising','mobilising',
    v_actor_ref,'Source Patrol crew mobilising','BP10-HANDOVER-SOURCE-MOBILISING',
    'BP10-HANDOVER-SOURCE-MOBILISING-001',v_tick
  );
  PERFORM sw_incident.transition_incident(
    v_handover_incident_id,'ALLOCATED','test:bp08','test-authority',
    'Allocate the assessed call to the source Patrol unit','BP10-HANDOVER-INCIDENT-ALLOCATED-001'
  );
  PERFORM sw_incident.transition_incident(
    v_handover_incident_id,'DISPATCHED','test:bp08','test-authority',
    'Dispatch the source Patrol unit','BP10-HANDOVER-INCIDENT-DISPATCHED-001'
  );
  PERFORM sw_incident.transition_incident(
    v_handover_incident_id,'RESPONDING','test:bp08','test-authority',
    'Patrol unit responding for handover acceptance','BP10-HANDOVER-INCIDENT-RESPONDING-001'
  );
  PERFORM * FROM sw_police.transition_unit_deployment(
    v_handover_source_deployment_id,'mobilising','active','started',
    v_actor_ref,'Source Patrol deployment active','BP10-HANDOVER-SOURCE-STARTED',
    'BP10-HANDOVER-SOURCE-STARTED-001',v_tick
  );
  PERFORM sw_incident.transition_incident(
    v_handover_incident_id,'ATTENDED','test:bp08','test-authority',
    'Patrol attended for handover acceptance','BP10-HANDOVER-INCIDENT-ATTENDED-001'
  );

  SELECT ap.position_id INTO STRICT v_handover_receiver_position_id
  FROM sw_police.unit_membership m
  JOIN sw_police.authorised_post ap USING(post_id)
  WHERE m.personnel_id=v_personnel_ids[1]
    AND m.unit_id=v_unit_id
    AND m.membership_type='primary'
  ORDER BY m.effective_from_tick DESC LIMIT 1;

  -- Traffic requires a two-officer minimum; create two distinct temporary
  -- attachments rather than under-strengthening the receiving deployment.
  FOR v_i IN 3..4 LOOP
    SELECT career_id INTO STRICT v_handover_receiver_career_id
    FROM sw_police.career_episode
    WHERE personnel_id=v_personnel_ids[v_i]
    ORDER BY started_tick DESC LIMIT 1;
    SELECT (coalesce(max(slot_no),0)+1)::smallint INTO STRICT v_handover_receiver_post_slot
    FROM sw_police.authorised_post
    WHERE component_id='SWPS-UNIT-TRAFFIC'
      AND position_id=v_handover_receiver_position_id;
    v_handover_receiver_post_id:=gen_random_uuid();
    INSERT INTO sw_police.authorised_post(
      post_id,post_code,position_id,component_id,slot_no,post_status,authorised_tick,source_ref
    ) VALUES (
      v_handover_receiver_post_id,'BP10-HANDOVER-TRAFFIC-POST-'||v_i,
      v_handover_receiver_position_id,'SWPS-UNIT-TRAFFIC',
      v_handover_receiver_post_slot,'vacant',v_tick,'BP10-HANDOVER:TRAFFIC-POST:'||v_i
    );
    INSERT INTO sw_police.authorised_post_event(
      post_id,event_code,prior_status,new_status,effective_tick,source_ref,actor_ref,reason
    ) VALUES (
      v_handover_receiver_post_id,'authorised',NULL,'vacant',v_tick,
      'BP10-HANDOVER:TRAFFIC-POST-EVENT:'||v_i,v_actor_ref,
      'Temporary attachment post for two-sided handover acceptance'
    );
    v_handover_receiver_appointment_id:=gen_random_uuid();
    v_handover_receiver_appointment_event_id:=sw_runtime.submit_event_work(
      'CAREER_POST_APPOINTED','police','bp07:career-post',1,1,
      v_tick,0,'BP10-HANDOVER-TRAFFIC-APPOINTMENT-'||v_i,
      'officer-person:'||v_person_ids[v_i]::text,'bp07',
      'BP10-HANDOVER:TRAFFIC:APPOINTMENT:'||v_i,NULL,
      v_handover_receiver_appointment_id,'police_operational',5
    );
    INSERT INTO sw_police.career_post_appointment(
      position_appointment_id,career_id,personnel_id,post_id,position_id,
      appointment_type,effective_from_tick,effective_to_tick,source_event_id,
      authority_ref,idempotency_key
    ) VALUES (
      v_handover_receiver_appointment_id,v_handover_receiver_career_id,
      v_personnel_ids[v_i],v_handover_receiver_post_id,v_handover_receiver_position_id,
      'temporary',v_tick,NULL,v_handover_receiver_appointment_event_id,
      'test-authority','BP10-HANDOVER-TRAFFIC-APPOINTMENT-'||v_i
    );
    SELECT membership_id INTO STRICT v_handover_receiver_membership_id
    FROM sw_police.unit_membership
    WHERE position_appointment_id=v_handover_receiver_appointment_id;
    v_handover_receiver_membership_ids:=array_append(
      v_handover_receiver_membership_ids,v_handover_receiver_membership_id
    );
  END LOOP;
  v_handover_receiver_membership_id:=v_handover_receiver_membership_ids[1];

  SELECT d.task_ref,d.deployment_type,d.location_ref,d.authority_ref,d.priority
  INTO STRICT v_handover_task_ref,v_handover_deployment_type,
              v_handover_location_ref,v_handover_authority_ref,v_handover_priority
  FROM sw_police.unit_deployment d
  WHERE d.deployment_id=v_handover_source_deployment_id;
  v_handover_receiver_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_STARTED','police','bp08:unit-deployment',1,1,
    v_tick,0,'BP10-HANDOVER-TRAFFIC-DEPLOYMENT-001',
    'officer-person:'||v_person_ids[3]::text,'bp08',
    'BP10-HANDOVER:TRAFFIC-DEPLOYMENT',NULL,
    v_handover_receiver_deployment_id,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,planned_end_tick,
    actual_end_tick,status,priority,source_event_id,idempotency_key,source_ref
  ) VALUES (
    v_handover_receiver_deployment_id,'SWPS-UNIT-TRAFFIC',
    v_handover_deployment_type,v_handover_task_ref,v_handover_location_ref,
    'SALTWATER_CITY_STATE','Receive the active Patrol field activity',
    v_personnel_ids[3],v_handover_authority_ref,v_tick,NULL,NULL,'active',
    v_handover_priority,v_handover_receiver_event_id,
    'BP10-HANDOVER-TRAFFIC-DEPLOYMENT-001','BP10-HANDOVER:TRAFFIC-DEPLOYMENT'
  );
  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_handover_receiver_deployment_id,v_handover_receiver_event_id,
    'started','issued','active',v_tick,
    'officer-person:'||v_person_ids[3]::text,v_handover_authority_ref,
    'Traffic receiving deployment active for handover acceptance',
    'BP10-HANDOVER:TRAFFIC-DEPLOYMENT'
  );
  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,released_tick,role_code,source_ref
  )
  SELECT v_handover_receiver_deployment_id,incoming_membership.membership_id,v_tick,NULL,
         'officer','BP10-HANDOVER:TRAFFIC-CREW'
  FROM unnest(v_handover_receiver_membership_ids) AS incoming_membership(membership_id);
  IF (SELECT count(*) FROM sw_police.unit_deployment_member
       WHERE deployment_id=v_handover_source_deployment_id)<>v_minimum_crew
     OR (SELECT count(*) FROM sw_police.unit_deployment_member
         WHERE deployment_id=v_handover_receiver_deployment_id)<>2
     OR EXISTS (
       SELECT 1
       FROM sw_police.unit_deployment_member outgoing
       JOIN sw_police.unit_deployment_member incoming
         ON incoming.membership_id=outgoing.membership_id
       WHERE outgoing.deployment_id=v_handover_source_deployment_id
         AND incoming.deployment_id=v_handover_receiver_deployment_id
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.unit_deployment_member dm
       JOIN sw_police.unit_membership m USING(membership_id)
       WHERE dm.deployment_id=v_handover_source_deployment_id
         AND m.personnel_id=v_personnel_ids[1]
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.unit_deployment_member dm
       JOIN sw_police.unit_membership m USING(membership_id)
       WHERE dm.deployment_id=v_handover_receiver_deployment_id
         AND m.personnel_id=v_personnel_ids[3]
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.unit_deployment_member dm
       JOIN sw_police.unit_membership m USING(membership_id)
       WHERE dm.deployment_id=v_handover_receiver_deployment_id
         AND m.personnel_id=v_personnel_ids[4]
     ) THEN
    RAISE EXCEPTION 'BP10 handover fixture must use distinct outgoing and incoming crews';
  END IF;

  v_handover_start_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_STARTED','police','bp10:field-activity:started',1,1,
    v_tick,0,'BP10-HANDOVER-ACTIVITY-START-001',v_actor_ref,'bp10',
    'BP10-HANDOVER:ACTIVITY-START',NULL,v_handover_activity_id,
    'police_operational',5
  );
  v_handover_arrival_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_ARRIVED','police','bp10:field-activity:arrived',1,1,
    v_tick,0,'BP10-HANDOVER-ACTIVITY-ARRIVAL-001',v_actor_ref,'bp10',
    'BP10-HANDOVER:ACTIVITY-ARRIVAL',v_handover_start_event_id,
    v_handover_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity(
    field_activity_id,deployment_id,activity_type,status,started_tick,arrived_tick,
    completed_tick,start_location_ref,arrival_location_ref,actor_ref,authority_ref,
    reason,source_ref,start_event_id,arrival_event_id,arrival_idempotency_key,
    arrival_source_ref,arrival_actor_ref,idempotency_key
  ) VALUES (
    v_handover_activity_id,v_handover_source_deployment_id,'incident_response',
    'on_scene',v_tick,v_tick,NULL,v_handover_location_ref,v_handover_location_ref,
    v_actor_ref,v_handover_authority_ref,
    'Active incident response requiring a two-sided shift handover',
    'BP10-HANDOVER:ACTIVITY',v_handover_start_event_id,v_handover_arrival_event_id,
    'BP10-HANDOVER-ACTIVITY-ARRIVAL-001','BP10-HANDOVER:ACTIVITY-ARRIVAL',
    v_actor_ref,'BP10-HANDOVER-ACTIVITY-START-001'
  );
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES
   (v_handover_activity_id,v_handover_start_event_id,'started',NULL,'en_route',
    v_tick,v_actor_ref,v_handover_location_ref,
    'Source Patrol activity started','BP10-HANDOVER:ACTIVITY-START'),
   (v_handover_activity_id,v_handover_arrival_event_id,'arrived','en_route','on_scene',
    v_tick,v_actor_ref,v_handover_location_ref,
    'Source Patrol activity arrived','BP10-HANDOVER:ACTIVITY-ARRIVAL');

  SELECT status,event_id INTO STRICT v_handover_state,v_handover_event_id
  FROM sw_police.handover_field_activity_automatically(
    v_handover_activity_id,v_handover_receiver_deployment_id,
    'Shift-end transfer of live field activity to the receiving Traffic deployment',
    'BP10-HANDOVER:DIRECTOR','BP10-HANDOVER:DIRECTOR-001',v_tick
  );
  IF v_handover_state<>'handed_over'
     OR (SELECT status FROM sw_police.field_activity
         WHERE field_activity_id=v_handover_activity_id)<>'handed_over'
     OR (SELECT handover_state FROM sw_police.field_activity_handover_offer
         WHERE field_activity_id=v_handover_activity_id)<>'accepted'
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.field_activity_handover h
       WHERE h.field_activity_id=v_handover_activity_id
         AND h.releasing_actor_ref='officer-person:'||v_person_ids[1]::text
         AND h.accepting_actor_ref='officer-person:'||v_person_ids[3]::text
         AND h.receiving_deployment_id=v_handover_receiver_deployment_id
     ) THEN
    RAISE EXCEPTION 'BP10 two-sided Director handover failed to transfer activity between distinct officers and deployments';
  END IF;

  -- A second active task is offered to the same separate incoming crew.
  -- Explicit rejection must leave its source owner and activity unchanged.
  v_rejected_start_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_STARTED','police','bp10:field-activity:started',1,1,
    v_tick,0,'BP10-HANDOVER-REJECTED-START-001',v_actor_ref,'bp10',
    'BP10-HANDOVER:REJECTED:START',NULL,v_rejected_activity_id,
    'police_operational',5
  );
  v_rejected_arrival_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_ARRIVED','police','bp10:field-activity:arrived',1,1,
    v_tick,0,'BP10-HANDOVER-REJECTED-ARRIVAL-001',v_actor_ref,'bp10',
    'BP10-HANDOVER:REJECTED:ARRIVAL',v_rejected_start_event_id,
    v_rejected_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity(
    field_activity_id,deployment_id,activity_type,status,started_tick,arrived_tick,
    completed_tick,start_location_ref,arrival_location_ref,actor_ref,authority_ref,
    reason,source_ref,start_event_id,arrival_event_id,arrival_idempotency_key,
    arrival_source_ref,arrival_actor_ref,idempotency_key
  ) VALUES (
    v_rejected_activity_id,v_handover_source_deployment_id,'incident_response',
    'on_scene',v_tick,v_tick,NULL,v_handover_location_ref,v_handover_location_ref,
    v_actor_ref,v_handover_authority_ref,
    'Second active task used to verify rejected handover preserves responsibility',
    'BP10-HANDOVER:REJECTED:ACTIVITY',v_rejected_start_event_id,v_rejected_arrival_event_id,
    'BP10-HANDOVER-REJECTED-ARRIVAL-001','BP10-HANDOVER:REJECTED:ARRIVAL',
    v_actor_ref,'BP10-HANDOVER-REJECTED-START-001'
  );
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES
   (v_rejected_activity_id,v_rejected_start_event_id,'started',NULL,'en_route',
    v_tick,v_actor_ref,v_handover_location_ref,
    'Second source activity started','BP10-HANDOVER:REJECTED:START'),
   (v_rejected_activity_id,v_rejected_arrival_event_id,'arrived','en_route','on_scene',
    v_tick,v_actor_ref,v_handover_location_ref,
    'Second source activity arrived','BP10-HANDOVER:REJECTED:ARRIVAL');

  SELECT handover_state,event_id INTO STRICT
    v_rejected_handover_state,v_rejected_handover_event_id
  FROM sw_police.offer_field_activity_handover(
    v_rejected_handover_id,v_rejected_activity_id,v_handover_receiver_deployment_id,
    v_actor_ref,'officer-person:'||v_person_ids[3]::text,
    'Offer the second active field task to the incoming shift',
    'BP10-HANDOVER:REJECTED:OFFER',
    'BP10-HANDOVER-REJECTED-OFFER-001',v_tick
  );
  IF v_rejected_handover_state<>'offered'
     OR (SELECT status FROM sw_police.field_activity
         WHERE field_activity_id=v_rejected_activity_id)<>'on_scene' THEN
    RAISE EXCEPTION 'BP10 pending handover must leave the outgoing owner responsible';
  END IF;
  SELECT handover_state,event_id,field_activity_status INTO STRICT
    v_rejected_handover_state,v_rejected_handover_event_id,v_rejected_activity_state
  FROM sw_police.resolve_field_activity_handover(
    v_rejected_handover_id,'declined','officer-person:'||v_person_ids[3]::text,
    'Incoming officer declines because the receiving crew is no longer available',
    'BP10-HANDOVER:REJECTED:DECLINE',
    'BP10-HANDOVER-REJECTED-DECLINE-001',v_tick
  );
  SELECT event_id INTO STRICT v_rejected_handover_replay_event_id
  FROM sw_police.resolve_field_activity_handover(
    v_rejected_handover_id,'declined','officer-person:'||v_person_ids[3]::text,
    'Incoming officer declines because the receiving crew is no longer available',
    'BP10-HANDOVER:REJECTED:DECLINE',
    'BP10-HANDOVER-REJECTED-DECLINE-001',v_tick
  );
  IF v_rejected_handover_state<>'declined'
     OR v_rejected_activity_state<>'on_scene'
     OR v_rejected_handover_event_id<>v_rejected_handover_replay_event_id
     OR (SELECT status FROM sw_police.field_activity
         WHERE field_activity_id=v_rejected_activity_id)<>'on_scene'
     OR (SELECT deployment_id FROM sw_police.field_activity
         WHERE field_activity_id=v_rejected_activity_id)<>v_handover_source_deployment_id
     OR EXISTS (SELECT 1 FROM sw_police.field_activity_handover
                WHERE field_activity_id=v_rejected_activity_id) THEN
    RAISE EXCEPTION 'BP10 declined handover did not preserve source responsibility and immutable history';
  END IF;
  -- Execute a separate traffic-capable patrol activity to verify stop,
  v_handover_receiver_actor_ref:='officer-person:'||v_person_ids[3]::text;
  -- safe-location and unknown-registration handling without identity invention.
  PERFORM * FROM sw_police.start_field_activity(
    v_traffic_activity_id,v_handover_receiver_deployment_id,'traffic_activity',v_handover_receiver_actor_ref,
    'bp02:bp02_node:SWN-01-02',
    'Separate traffic activity for BP10 traffic-event acceptance',
    'BP10:TRAFFIC:ACTIVITY','BP10-TRAFFIC-ACTIVITY-START-001',v_tick
  );
  PERFORM * FROM sw_police.record_field_activity_attendance(
    v_traffic_activity_id,v_handover_receiver_membership_ids[1],'present',
    v_handover_receiver_actor_ref,'Incoming shift officer checked in for traffic patrol',
    'BP10:TRAFFIC:ATTENDANCE:1','BP10-TRAFFIC-ATTENDANCE-001',v_tick
  );
  PERFORM * FROM sw_police.record_field_activity_attendance(
    v_traffic_activity_id,v_handover_receiver_membership_ids[2],'present',
    'officer-person:'||v_person_ids[4]::text,'Second incoming shift officer checked in for traffic patrol',
    'BP10:TRAFFIC:ATTENDANCE:2','BP10-TRAFFIC-ATTENDANCE-002',v_tick
  );
  PERFORM * FROM sw_police.record_field_activity_arrival(
    v_traffic_activity_id,v_handover_receiver_actor_ref,'bp02:bp02_node:SWN-01-02',
    'Traffic activity arrived at its verified canonical location',
    'BP10:TRAFFIC:ARRIVAL','BP10-TRAFFIC-ACTIVITY-ARRIVAL-001',v_tick
  );
  SELECT contact_state INTO v_contact_state
  FROM sw_police.start_field_activity_contact(
    v_traffic_contact_id,v_traffic_activity_id,'traffic_contact',NULL,'unknown',
    'Traffic stop initiated for an obstructed lane; vehicle identity not confirmed',
    'not_applicable','not_detained',NULL,'bp02:bp02_node:SWN-01-02',
    v_handover_receiver_actor_ref,'BP10:TRAFFIC:CONTACT','BP10-TRAFFIC-CONTACT-001',v_tick
  );
  SELECT traffic_state INTO v_traffic_state
  FROM sw_police.start_field_activity_traffic_event(
    v_traffic_event_id,v_traffic_contact_id,'vehicle:unidentified',NULL,NULL,
    'Obstructed lane presents a road safety concern',
    'bp02:bp02_node:SWN-01-02',
    (SELECT authority_ref FROM sw_police.field_activity WHERE field_activity_id=v_traffic_activity_id),
    v_handover_receiver_actor_ref,'BP10:TRAFFIC:STOP','BP10-TRAFFIC-STOP-001',v_tick
  );
  SELECT event_id INTO v_traffic_event_id_result
  FROM sw_police.end_field_activity_traffic_event(
    v_traffic_event_id,'abandoned',NULL,v_handover_receiver_actor_ref,
    'BP10:TRAFFIC:STOP:ABANDONED','BP10-TRAFFIC-STOP-END-001',v_tick
  );
  IF v_contact_state<>'open' OR v_traffic_state<>'active'
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.field_activity_traffic_event
       WHERE traffic_event_id=v_traffic_event_id
         AND traffic_state='abandoned'
         AND observed_registration IS NULL
         AND registration_check_ref IS NULL
         AND safe_location_ref='bp02:bp02_node:SWN-01-02'
     )
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.field_activity_contact
       WHERE contact_id=v_traffic_contact_id AND contact_state='ended'
     ) THEN
    RAISE EXCEPTION 'BP10 traffic stop failed to preserve unknown registration and closure chronology';
  END IF;
  SELECT event_id INTO v_traffic_completion_event_id
  FROM sw_police.complete_field_activity(
    v_traffic_activity_id,v_handover_receiver_actor_ref,'Traffic activity concluded safely',
    'BP10:TRAFFIC:ACTIVITY:COMPLETE','BP10-TRAFFIC-ACTIVITY-COMPLETE-001',v_tick
  );
  IF v_traffic_completion_event_id IS NULL THEN
    RAISE EXCEPTION 'BP10 traffic activity did not close after its contact ended';
  END IF;

END
$bp10$;
ROLLBACK;
SELECT 'BP10 field activity, BP11 deployment lifecycle and BP12 arrival bridge acceptance passed' AS result;
