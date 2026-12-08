\set ON_ERROR_STOP on
-- Positive-path BP05 command succession acceptance.
-- BP08 integrated geography and separation scenarios use the officer holding the effective command post at each simulation tick.
-- Run after 0023, 0041, 0024, 0025, 0033, 0044, 0042, 0045, 0046, 0047, 0048, 0049 and 0050 on disposable PostgreSQL.
-- All identities and career records are transaction-scoped NPC fixtures.
BEGIN;
UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND state=1 AND world_tick=0;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1 AND state=1 AND bootstrap_open=false;

-- Test-only qualification policy declarations for synthetic command fixtures.
-- The canonical Chief policy is supplied after this synthetic command fixture; this fixture must not create or mutate it.
INSERT INTO sw_police.position_qualification_policy(
  position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
) VALUES
 ('SWPS-POS-DIVDIRECTOR','not_required',0,'BP05:DISPOSABLE-POSITIVE-PATH',
  'BP05-POSITIVE:QUALPOLICY:DIVDIRECTOR','Disposable command succession fixture only.'),
 ('SWPS-POS-BRANCHHEAD','not_required',0,'BP05:DISPOSABLE-POSITIVE-PATH',
  'BP05-POSITIVE:QUALPOLICY:BRANCHHEAD','Disposable command succession fixture only.'),
 ('SWPS-POS-UNITSUP','not_required',0,'BP05:DISPOSABLE-POSITIVE-PATH',
  'BP05-POSITIVE:QUALPOLICY:UNITSUP','Disposable unit-supervisor attachment fixture only; Sergeant rank and command authority are separately enforced.');

DO $bp05$
DECLARE
  v_admin uuid:=gen_random_uuid();
  v_person_created smallint;
  v_population_changed smallint;
  v_personnel_appointed smallint;
  v_career_opened smallint;
  v_rank_assigned smallint;
  v_post_appointed smallint;
  v_event_id bigint;
  v_person_id integer;
  v_i integer;
  v_appointment_id text;
  v_director_person integer;
  v_director_personnel uuid;
  v_candidate1 uuid;
  v_candidate2 uuid;
  v_candidate3 uuid;
  v_candidate4 uuid;
  v_candidate5 uuid;
  v_candidate6 uuid;
  v_candidate7 uuid;
  v_candidate1_person_id integer;
  v_candidate6_person_id integer;
  v_candidate7_person_id integer;
  v_attachment_home_return uuid;
  v_attachment_expiry uuid;
  v_attachment_replay uuid;
  v_attachment_day_ticks bigint;
  v_attachment_due_tick bigint;
  v_expired_count integer;
  v_deployment_fixture uuid:='00000000-0000-4000-8000-000000000821';
  v_deployment_event bigint;
  v_patrol_membership uuid;
  v_patrol_memberships uuid[];
  v_unqualified_memberships uuid[];
  v_unavailable_appointment uuid;
  v_patrol_capabilities text[];
  v_minimum_crew_size integer;
  v_capability_code text;
  v_qualification_personnel_id uuid;
  v_qualification_evidence_ref text;
  v_qualification_award_ref text;
  v_qualification_source_ref text;
  v_bp12_incident_ref text;
  v_bp15_case_id text;
  v_transition_event bigint;
  v_transition_replay bigint;
  v_area_ref text;
  v_coverage_patrol uuid:='00000000-0000-4000-8000-000000000831';
  v_coverage_traffic uuid:='00000000-0000-4000-8000-000000000832';
  v_coverage_event bigint;
  v_coverage_replay_event bigint;
  v_coverage_owner text;
  v_coverage_conflict boolean;
  v_proposal_replay uuid;
  v_proposal_replay_status text;
  v_proposal_replay_members integer;
  v_proposal_replay_event bigint;
  v_substantive_handover_id bigint;
  v_substantive_handover_document jsonb;
  v_command_post text:='SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-UNITSUP-001';
  v_director_post text:='SWPS-POST-SWPS-DIV-UNIFORM-SWPS-POS-DIVDIRECTOR-001';
  v_appointment_event bigint;
  v_end_event bigint;
  v_handover_id bigint;
  v_handover_replay bigint;
  v_handover_document jsonb;
  v_bad_handover_document jsonb;
  v_rejected boolean;
  v_error text;
  v_bp12_incident_id integer;
  v_bp12_handover_id bigint;
  v_bp05_handover_count bigint;
  v_bp05_post_appointment_count bigint;
  v_bp05_structure_version_count bigint;
  v_bp12_handover_count bigint;
  v_bp12_handover_document jsonb;
  v_bp08_incident_deployment uuid:='00000000-0000-4000-8000-000000000851';
  v_bp08_incident_deployment_event bigint;
  v_bp08_incident_membership uuid;
  v_preference_result record;
  v_preference_replay record;
  v_emergency_incident_id integer;
  v_emergency_incident_ref text;
  v_displaced_deployment_id uuid:='00000000-0000-4000-8000-000000000861';
  v_emergency_deployment_id uuid:='00000000-0000-4000-8000-000000000862';
  v_emergency_event bigint;
  v_emergency_assessment record;
  v_emergency_displacement record;
  v_emergency_review record;
  v_emergency_gate_def text;
  v_emergency_rejected boolean;
  v_case_gate_rejected boolean;
  v_bp08_handover_rows integer;
  v_unit_membership_rows bigint;
  v_authorised_post_count_before bigint;
  v_unit_members_tick0 bigint;
  v_unit_members_tick10 bigint;
  v_unit_active_members integer;
  v_unit_staffing_eligible boolean;
  v_unit_operational_status text;
  v_controlled_appointment uuid;
  v_controlled_replay uuid;
  v_chief_post text;
BEGIN
  -- BP08 duration tests require the active BP37 tick scale. Keep this calendar
  -- fixture inside the disposable BP05 transaction and reuse it in the later
  -- Chief-term fixture; never rely on an unrelated or incomplete active config.
  IF NOT EXISTS(
    SELECT 1 FROM sw_runtime.get_active_temporal_configuration() a
    WHERE COALESCE((a.payload->>'ticks_per_day')::bigint,0)>0
  ) THEN
    PERFORM sw_runtime.register_temporal_configuration(
      'bp05-fixture-calendar',1,
      jsonb_build_object(
        'format','saltwater.temporal-configuration',
        'format_version',1,
        'configuration_id','bp05-fixture-calendar',
        'configuration_version',1,
        'epoch_tick',0,
        'ticks_per_day',1440,
        'calendar',jsonb_build_object('kind','disposable-bp05-fixture','days_per_year',360),
        'timezone',jsonb_build_object('name','UTC','offset_minutes',0)
      ),
      'system:bp05-fixture','BP05 disposable fixture approval','BP05:FIXTURE:TEMPORAL-CONFIG'
    );
    PERFORM sw_runtime.activate_temporal_configuration(
      'bp05-fixture-calendar',1,
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),
      'BP05:FIXTURE:TEMPORAL-CONFIG-ACTIVATE',
      'system:bp05-fixture','BP05 disposable fixture approval'
    );
  END IF;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES (v_admin,'saltwater-test','bp05-positive-fixture-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES (v_admin,'recruitment_approver',v_admin);

  IF to_regclass('sw_police.npc_career_episode') IS NULL THEN
    RAISE EXCEPTION 'BP07 NPC career episode projection is missing';
  END IF;
  IF to_regclass('sw_incident.command_handover') IS NULL
     OR to_regprocedure('sw_incident.record_command_handover(integer,text,text,text,text,text,text,bigint,jsonb,text)') IS NULL THEN
    RAISE EXCEPTION 'BP12 incident command handover owner interface is missing';
  END IF;
  IF (SELECT count(*) FROM sw_incident.command_handover)<>0 THEN
    RAISE EXCEPTION 'BP12 command handover fixture must start with an empty incident handover ledger';
  END IF;

  SELECT event_type_id INTO STRICT v_person_created
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  SELECT event_type_id INTO STRICT v_population_changed
  FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED';
  SELECT event_type_id INTO STRICT v_personnel_appointed
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  SELECT event_type_id INTO STRICT v_career_opened
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  SELECT event_type_id INTO STRICT v_rank_assigned
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  SELECT event_type_id INTO STRICT v_post_appointed
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';

  CREATE TEMP TABLE bp05_fixture_person(role_code text PRIMARY KEY,person_id integer NOT NULL) ON COMMIT DROP;
  CREATE TEMP TABLE bp05_fixture_officer(
    role_code text PRIMARY KEY,
    person_id integer NOT NULL,
    personnel_id uuid NOT NULL,
    career_id uuid NOT NULL,
    rank_code text NOT NULL,
    post_id text NOT NULL,
    position_id text NOT NULL,
    position_appointment_id uuid NOT NULL
  ) ON COMMIT DROP;

  -- One non-police canonical person supervises the director's personnel record.
  FOR v_i IN 1..9 LOOP
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
    ) VALUES (
      v_person_created,clock_timestamp(),0,'person',
      'BP05-POSITIVE:PERSON:'||v_i,
      jsonb_build_object('disposable_fixture',true),
      'BP05-POSITIVE:PERSON:'||v_i
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO sw_people.person(
      given_name,family_name,created_tick,source_ref,last_event_id
    ) VALUES (
      'Fixture', 'Command-'||v_i,0,
      'BP05-POSITIVE:PERSON:'||v_i,v_event_id
    ) RETURNING person_id INTO v_person_id;

    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_population_changed,clock_timestamp(),0,'person',v_person_id,
      'BP05-POSITIVE:POP:'||v_person_id,
      jsonb_build_object('life_status',1,'scope_status',1),
      'BP05-POSITIVE:POP:'||v_person_id
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO sw_people.population_state(
      person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service
    ) VALUES (v_person_id,1,0,0,v_event_id,false);

    INSERT INTO bp05_fixture_person(role_code,person_id)
    VALUES (
      CASE v_i
        WHEN 1 THEN 'director'
        WHEN 2 THEN 'candidate1'
        WHEN 3 THEN 'candidate2'
        WHEN 4 THEN 'candidate3'
        WHEN 5 THEN 'candidate4'
        WHEN 6 THEN 'candidate5'
        WHEN 7 THEN 'candidate6'
        WHEN 8 THEN 'director_supervisor'
        ELSE 'candidate7'
      END,
      v_person_id
    );
  END LOOP;

  SELECT person_id INTO STRICT v_director_person
  FROM bp05_fixture_person WHERE role_code='director';

  INSERT INTO bp05_fixture_officer(
    role_code,person_id,personnel_id,career_id,rank_code,post_id,position_id,position_appointment_id
  )
  SELECT x.role_code,p.person_id,gen_random_uuid(),gen_random_uuid(),
         x.rank_code,x.post_id,x.position_id,gen_random_uuid()
  FROM (VALUES
    ('director','CHIEF_SUPERINTENDENT','SWPS-POST-SWPS-DIV-UNIFORM-SWPS-POS-DIVDIRECTOR-001','SWPS-POS-DIVDIRECTOR'),
    ('candidate1','CHIEF_INSPECTOR','SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-PATROL-001','SWPS-POS-PATROL'),
    ('candidate2','INSPECTOR','SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-PATROL-002','SWPS-POS-PATROL'),
    ('candidate3','INSPECTOR','SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-PATROL-003','SWPS-POS-PATROL'),
    ('candidate4','CONSTABLE','SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-PATROL-004','SWPS-POS-PATROL'),
    ('candidate5','CHIEF_INSPECTOR','SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001','SWPS-POS-BRANCHHEAD'),
    ('candidate6','CHIEF_INSPECTOR','SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001','SWPS-POS-BRANCHHEAD'),
    ('candidate7','SERGEANT','SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001','SWPS-POS-UNITSUP')
  ) AS x(role_code,rank_code,post_id,position_id)
  JOIN bp05_fixture_person p ON p.role_code=x.role_code;

  -- Create valid direct-entry personnel dossiers. BP06 service triggers create
  -- the canonical active sworn-officer service projections.
  FOR v_person_id IN
    SELECT o.person_id
    FROM bp05_fixture_officer o
    ORDER BY o.role_code
  LOOP
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_personnel_appointed,clock_timestamp(),0,'person',v_person_id,
      'BP05-POSITIVE:APPOINTMENT:'||v_person_id,
      jsonb_build_object('standing','established','personnel_category','sworn_officer',
        'authorised_by_principal_id',v_admin),
      'BP05-POSITIVE:APPOINTMENT:'||v_person_id
    ) RETURNING event_id INTO v_appointment_event;

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,service_number,service_standing,service_status,
      personnel_category,supervisor_person_id,appointment_tick,
      appointment_source,appointment_event_id
    )
    SELECT o.personnel_id,o.person_id,
      'BP05-CI-'||o.role_code,'established','active','sworn_officer',
      CASE WHEN o.role_code='director'
        THEN (SELECT person_id FROM bp05_fixture_person WHERE role_code='director_supervisor')
        ELSE v_director_person END,
      0,'BP05 disposable positive-path acceptance',v_appointment_event
    FROM bp05_fixture_officer o WHERE o.person_id=v_person_id;
  END LOOP;

  SELECT personnel_id INTO STRICT v_director_personnel
  FROM bp05_fixture_officer WHERE role_code='director';
  SELECT personnel_id INTO STRICT v_candidate1
  FROM bp05_fixture_officer WHERE role_code='candidate1';
  SELECT personnel_id INTO STRICT v_candidate2
  FROM bp05_fixture_officer WHERE role_code='candidate2';
  SELECT personnel_id INTO STRICT v_candidate3
  FROM bp05_fixture_officer WHERE role_code='candidate3';
  SELECT personnel_id INTO STRICT v_candidate4
  FROM bp05_fixture_officer WHERE role_code='candidate4';
  SELECT personnel_id INTO STRICT v_candidate5
  FROM bp05_fixture_officer WHERE role_code='candidate5';
  SELECT personnel_id INTO STRICT v_candidate6
  FROM bp05_fixture_officer WHERE role_code='candidate6';
  SELECT personnel_id INTO STRICT v_candidate7
  FROM bp05_fixture_officer WHERE role_code='candidate7';
  SELECT person_id INTO STRICT v_candidate1_person_id
  FROM bp05_fixture_officer WHERE role_code='candidate1';
  SELECT person_id INTO STRICT v_candidate7_person_id
  FROM bp05_fixture_officer WHERE role_code='candidate7';
  SELECT person_id INTO STRICT v_director_person
  FROM bp05_fixture_person WHERE role_code='director';
  SELECT person_id INTO STRICT v_candidate7_person_id
  FROM bp05_fixture_officer WHERE role_code='candidate7';

  -- NPC career episodes are canonical BP07 records, not player-profile records.
  FOR v_person_id IN SELECT person_id FROM bp05_fixture_officer ORDER BY person_id LOOP
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_career_opened,clock_timestamp(),0,'person',v_person_id,
      'BP05-POSITIVE:CAREER:'||v_person_id,
      jsonb_build_object('npc_fixture',true),
      'BP05-POSITIVE:CAREER:'||v_person_id
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO sw_police.career_episode(
      career_id,player_id,personnel_id,episode_no,career_stage,
      career_status,started_tick,start_event_id
    )
    SELECT o.career_id,NULL,o.personnel_id,1,'established','active',0,v_event_id
    FROM bp05_fixture_officer o WHERE o.person_id=v_person_id;
  END LOOP;

  -- Assign one substantive rank and one substantive post per NPC officer.
  FOR v_person_id IN SELECT person_id FROM bp05_fixture_officer ORDER BY person_id LOOP
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_rank_assigned,clock_timestamp(),0,'person',v_person_id,
      'BP05-POSITIVE:RANK:'||v_person_id,
      jsonb_build_object('npc_fixture',true),
      'BP05-POSITIVE:RANK:'||v_person_id
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO sw_police.career_rank_assignment(
      rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
      effective_from_tick,effective_to_tick,source_event_id,decision_ref,idempotency_key
    )
    SELECT gen_random_uuid(),o.career_id,o.personnel_id,o.rank_code,'substantive',
      0,CASE WHEN o.role_code IN ('candidate1','candidate4') THEN 9 ELSE NULL END,
      v_event_id,'BP05 disposable fixture rank authority',
      'BP05-POSITIVE:RANK:'||v_person_id
    FROM bp05_fixture_officer o WHERE o.person_id=v_person_id;

    IF EXISTS (
      SELECT 1 FROM bp05_fixture_officer
      WHERE person_id=v_person_id AND role_code='candidate1'
    ) THEN
      -- One NPC uses the controlled transactional writer; replay must return
      -- the same appointment and must not duplicate its event or BP08 membership.
      SELECT sw_police.appoint_npc_to_authorised_post(
        o.personnel_id,o.post_id,'substantive',0,
        'domain:bp05-acceptance','BP05 disposable fixture appointment authority',
        'Controlled NPC staffing positive-path fixture',
        'BP05-POSITIVE:CONTROLLED-POST:'||o.personnel_id::text,
        'BP05-POSITIVE:CONTROLLED-POST:'||o.personnel_id::text
      ) INTO v_controlled_appointment
      FROM bp05_fixture_officer o WHERE o.person_id=v_person_id;

      SELECT sw_police.appoint_npc_to_authorised_post(
        o.personnel_id,o.post_id,'substantive',0,
        'domain:bp05-acceptance','BP05 disposable fixture appointment authority',
        'Controlled NPC staffing positive-path fixture',
        'BP05-POSITIVE:CONTROLLED-POST:'||o.personnel_id::text,
        'BP05-POSITIVE:CONTROLLED-POST:'||o.personnel_id::text
      ) INTO v_controlled_replay
      FROM bp05_fixture_officer o WHERE o.person_id=v_person_id;

      IF v_controlled_replay IS DISTINCT FROM v_controlled_appointment THEN
        RAISE EXCEPTION 'controlled NPC appointment replay must return the original appointment identity';
      END IF;
      UPDATE bp05_fixture_officer
      SET position_appointment_id=v_controlled_appointment
      WHERE person_id=v_person_id;
    ELSE
      INSERT INTO sw_core.simulation_event(
        event_type_id,occurred_at,world_tick,subject_kind,subject_id,
        source_ref,attributes,idempotency_key
      ) VALUES (
        v_post_appointed,clock_timestamp(),0,'person',v_person_id,
        'BP05-POSITIVE:POST:'||v_person_id,
        jsonb_build_object('npc_fixture',true),
        'BP05-POSITIVE:POST:'||v_person_id
      ) RETURNING event_id INTO v_event_id;

      INSERT INTO sw_police.career_post_appointment(
        position_appointment_id,career_id,personnel_id,post_id,position_id,
        appointment_type,effective_from_tick,effective_to_tick,source_event_id,authority_ref,idempotency_key
      )
      SELECT o.position_appointment_id,o.career_id,o.personnel_id,o.post_id,o.position_id,
        'substantive',
        CASE WHEN o.role_code='candidate6' THEN 10 ELSE 0 END,
        CASE WHEN o.role_code='candidate5' THEN 9 ELSE NULL END,
        v_event_id,'BP05 disposable fixture appointment authority',
        'BP05-POSITIVE:POST:'||v_person_id
      FROM bp05_fixture_officer o WHERE o.person_id=v_person_id;
    END IF;
  END LOOP;

  -- The controlled writer must reject an already-occupied post without
  -- leaving an event or appointment behind.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_candidate2,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-PATROL-001',
      'substantive',0,'domain:bp05-acceptance',
      'BP05 negative occupied-post authority','Occupied-post rejection fixture',
      'BP05-POSITIVE:CONTROLLED-POST:OCCUPIED',
      'BP05-POSITIVE:CONTROLLED-POST:OCCUPIED'
    );
    RAISE EXCEPTION 'expected controlled NPC appointment to reject an occupied post';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='expected controlled NPC appointment to reject an occupied post' THEN
      RAISE;
    END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE idempotency_key='BP05-POSITIVE:CONTROLLED-POST:OCCUPIED'
  ) THEN
    RAISE EXCEPTION 'occupied-post rejection must leave no appointment record';
  END IF;

  -- The writer delegates substantive rank eligibility to the BP07 trigger.
  -- Candidate4 is a Constable at tick 5 and cannot take a Branch Head post.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_candidate4,'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-BRANCHHEAD-001',
      'substantive',5,'domain:bp05-acceptance',
      'BP05 negative rank authority','Under-ranked appointment rejection fixture',
      'BP05-POSITIVE:CONTROLLED-POST:UNDER-RANKED',
      'BP05-POSITIVE:CONTROLLED-POST:UNDER-RANKED'
    );
    RAISE EXCEPTION 'expected controlled NPC appointment to reject an under-ranked officer';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='expected controlled NPC appointment to reject an under-ranked officer' THEN
      RAISE;
    END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE idempotency_key='BP05-POSITIVE:CONTROLLED-POST:UNDER-RANKED'
  ) OR EXISTS (
    SELECT 1 FROM sw_core.simulation_event
    WHERE idempotency_key='BP05-POSITIVE:CONTROLLED-POST:UNDER-RANKED'
  ) THEN
    RAISE EXCEPTION 'under-ranked NPC appointment rejection must roll back both event and appointment';
  END IF;

  -- A single NPC cannot hold two overlapping substantive posts.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_candidate1,'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-BRANCHHEAD-001',
      'substantive',0,'domain:bp05-acceptance',
      'BP05 negative duplicate substantive post authority',
      'Duplicate substantive post rejection fixture',
      'BP05-POSITIVE:CONTROLLED-POST:DUPLICATE-PERSON',
      'BP05-POSITIVE:CONTROLLED-POST:DUPLICATE-PERSON'
    );
    RAISE EXCEPTION 'expected controlled NPC appointment to reject a second substantive post';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='expected controlled NPC appointment to reject a second substantive post' THEN
      RAISE;
    END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE idempotency_key='BP05-POSITIVE:CONTROLLED-POST:DUPLICATE-PERSON'
  ) OR EXISTS (
    SELECT 1 FROM sw_core.simulation_event
    WHERE idempotency_key='BP05-POSITIVE:CONTROLLED-POST:DUPLICATE-PERSON'
  ) THEN
    RAISE EXCEPTION 'duplicate substantive NPC post rejection must roll back its event and appointment';
  END IF;

  -- The six NPC officers with Patrol-unit posts receive BP08 membership from
  -- their effective BP07 post appointments. The future successor is retained
  -- as a scheduled membership, not counted before tick 10.
  SELECT count(*) INTO v_unit_membership_rows
  FROM sw_police.unit_membership um
  JOIN bp05_fixture_officer o
    ON o.personnel_id=um.personnel_id
   AND o.position_appointment_id=um.position_appointment_id
   AND o.post_id=um.post_id
  WHERE o.role_code IN ('candidate1','candidate2','candidate3','candidate4','candidate5','candidate6')
    AND um.unit_id='SWPS-UNIT-PATROL';
  IF v_unit_membership_rows<>6 THEN
    RAISE EXCEPTION 'NPC substantive post appointments must create six linked Patrol unit membership records; found %',
      v_unit_membership_rows;
  END IF;

  -- UNIT-007: no post can be invented to exceed the authorised establishment.
  -- Candidate6 has a future-dated post beginning at tick 10, so is free at tick 5.
  -- Without an explicit BP05/BP34 temporary-establishment exception, an
  -- unregistered extra post must be rejected and leave no event or appointment.
  SELECT count(*) INTO v_authorised_post_count_before
  FROM sw_police.authorised_post;
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_candidate6,'SWPS-POST-BP08-UNAUTHORISED-OVERSTRENGTH-001',
      'substantive',5,'domain:bp08-overstrength-test',
      'BP08:TEST:NO-OVERSTRENGTH-EXCEPTION',
      'Reject additional unit post without BP05 establishment and BP34 budget authority',
      'BP08:TEST:UNAUTHORISED-OVERSTRENGTH',
      'BP08:TEST:UNAUTHORISED-OVERSTRENGTH'
    );
    RAISE EXCEPTION 'BP08 accepted a post outside the authorised establishment';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'unknown authorised post' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR (SELECT count(*) FROM sw_police.authorised_post)<>v_authorised_post_count_before
     OR EXISTS(SELECT 1 FROM sw_police.career_post_appointment
       WHERE idempotency_key='BP08:TEST:UNAUTHORISED-OVERSTRENGTH')
     OR EXISTS(SELECT 1 FROM sw_core.simulation_event
       WHERE idempotency_key='BP08:TEST:UNAUTHORISED-OVERSTRENGTH') THEN
    RAISE EXCEPTION 'unauthorised over-strength attempt changed establishment or left an appointment/event';
  END IF;

  SELECT count(*) INTO v_unit_members_tick0
  FROM sw_police.unit_membership um
  JOIN sw_police.personnel_service_current svc USING(personnel_id)
  WHERE um.unit_id='SWPS-UNIT-PATROL'
    AND um.effective_from_tick<=0
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=0)
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=0)
    AND svc.service_state IN ('active','probationary');
  SELECT count(*) INTO v_unit_members_tick10
  FROM sw_police.unit_membership um
  JOIN sw_police.personnel_service_current svc USING(personnel_id)
  WHERE um.unit_id='SWPS-UNIT-PATROL'
    AND um.effective_from_tick<=10
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=10)
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=10)
    AND svc.service_state IN ('active','probationary');
  IF v_unit_members_tick0<>5 OR v_unit_members_tick10<>5 THEN
    RAISE EXCEPTION 'effective NPC unit staffing must count five members before and after one-for-one command-post succession (tick 0 %, tick 10 %)',
      v_unit_members_tick0,v_unit_members_tick10;
  END IF;

  SELECT active_members,staffing_eligible,operational_status
    INTO v_unit_active_members,v_unit_staffing_eligible,v_unit_operational_status
  FROM sw_police.unit_readiness WHERE unit_id='SWPS-UNIT-PATROL';
  IF v_unit_active_members<>5 OR v_unit_staffing_eligible
     OR v_unit_operational_status<>'unavailable' THEN
    RAISE EXCEPTION 'Patrol readiness must show five active NPC members while remaining unavailable until its independent status is verified';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.career_episode c
    JOIN bp05_fixture_officer o USING(personnel_id)
    WHERE c.player_id IS NOT NULL
  ) OR EXISTS (
    SELECT 1 FROM sw_player.identity_binding b
    JOIN bp05_fixture_person p USING(person_id)
    WHERE p.role_code IN ('candidate1','candidate2','candidate3','candidate4','candidate5','candidate6')
  ) THEN
    RAISE EXCEPTION 'NPC staffing and ordinary post appointments must not create or bind player profiles';
  END IF;

  -- Candidate4 is a constable through tick 9, then receives a substantive
  -- Chief Inspector rank effective at tick 10. The prior rank row remains
  -- immutable and its end tick is part of the original assignment.
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_rank_assigned,clock_timestamp(),0,'person',
    (SELECT person_id FROM bp05_fixture_officer WHERE role_code='candidate4'),
    'BP05-POSITIVE:RANK-FUTURE:CANDIDATE4',
    jsonb_build_object('npc_fixture',true,'effective_tick',10),
    'BP05-POSITIVE:RANK-FUTURE:CANDIDATE4'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,source_event_id,decision_ref,idempotency_key
  )
  SELECT gen_random_uuid(),o.career_id,o.personnel_id,'CHIEF_INSPECTOR','substantive',
    10,v_event_id,'BP05 future-effective historical resolver fixture',
    'BP05-POSITIVE:RANK-FUTURE:CANDIDATE4'
  FROM bp05_fixture_officer o WHERE o.role_code='candidate4';

  IF (SELECT count(*) FROM sw_police.personnel_service_at_tick(v_candidate4,0)
      WHERE personnel_category='sworn_officer' AND service_state='active')<>1 THEN
    RAISE EXCEPTION 'BP06 service state must resolve from its effective service event at the requested tick';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.command_succession_candidates_at_tick(v_command_post,5)
    WHERE candidate_personnel_id=v_candidate4
  ) THEN
    RAISE EXCEPTION 'historical resolver must retain candidate4 rank before its future promotion tick';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.command_succession_candidates_at_tick(v_command_post,10)
    WHERE candidate_personnel_id=v_candidate4
      AND substantive_rank_code='CHIEF_INSPECTOR'
      AND substantive_rank_order=4
  ) THEN
    RAISE EXCEPTION 'historical resolver must recognise candidate4 substantive promotion from tick 10';
  END IF;

  -- Candidate4 is still a Constable at tick 5. A Branch Head post requires
  -- substantive rank order 4-7, so the BP07 appointment boundary must reject it.
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_post_appointed,clock_timestamp(),0,'person',
    (SELECT person_id FROM bp05_fixture_officer WHERE role_code='candidate4'),
    'BP05-POSITIVE:UNDER-RANKED:BRANCH-HEAD',
    jsonb_build_object('negative_test','substantive_rank_below_position_minimum','effective_tick',5),
    'BP05-POSITIVE:UNDER-RANKED:BRANCH-HEAD'
  ) RETURNING event_id INTO v_event_id;

  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.career_post_appointment(
      position_appointment_id,career_id,personnel_id,post_id,position_id,
      appointment_type,effective_from_tick,source_event_id,authority_ref,idempotency_key
    )
    SELECT gen_random_uuid(),o.career_id,o.personnel_id,
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-BRANCHHEAD-001',
      'SWPS-POS-BRANCHHEAD','substantive',5,v_event_id,
      'BP05 negative under-ranked appointment fixture',
      'BP05-POSITIVE:UNDER-RANKED:BRANCH-HEAD'
    FROM bp05_fixture_officer o WHERE o.role_code='candidate4';
    RAISE EXCEPTION 'under-ranked Branch Head appointment unexpectedly accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF position('substantive rank is outside the authorised position range' in v_error)=0 THEN
      RAISE;
    END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'under-ranked Branch Head appointment was not rejected';
  END IF;

  IF (SELECT count(*) FROM sw_police.npc_career_episode
      WHERE personnel_id IN (SELECT personnel_id FROM bp05_fixture_officer))<>8 THEN
    RAISE EXCEPTION 'all eight NPC career episodes must resolve through the canonical BP07 projection';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.personnel_service_current s
    JOIN bp05_fixture_officer o USING(personnel_id)
    WHERE s.personnel_category<>'sworn_officer'
       OR s.service_state<>'active' OR s.life_status<>1 OR s.scope_status<>1
  ) THEN
    RAISE EXCEPTION 'all four fixture officers must have active eligible BP06 service projections';
  END IF;

  SELECT personnel_id INTO STRICT v_candidate1
  FROM bp05_fixture_officer WHERE role_code='candidate1';
  SELECT personnel_id INTO STRICT v_candidate2
  FROM bp05_fixture_officer WHERE role_code='candidate2';
  SELECT personnel_id INTO STRICT v_candidate3
  FROM bp05_fixture_officer WHERE role_code='candidate3';

  -- The post has two valid sequential appointments (candidate5 through tick 9,
  -- candidate6 from tick 10). A third appointment overlapping the first must
  -- be rejected even though the candidate and career episode are otherwise valid.
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_post_appointed,clock_timestamp(),0,'person',
    (SELECT person_id FROM bp05_fixture_officer WHERE role_code='candidate3'),
    'BP05-POSITIVE:OVERLAP:POST',
    jsonb_build_object('negative_test','overlapping_authorised_post_appointment'),
    'BP05-POSITIVE:OVERLAP:POST'
  ) RETURNING event_id INTO v_event_id;

  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.career_post_appointment(
      position_appointment_id,career_id,personnel_id,post_id,position_id,
      appointment_type,effective_from_tick,effective_to_tick,source_event_id,
      authority_ref,idempotency_key
    )
    SELECT gen_random_uuid(),o.career_id,o.personnel_id,
      'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
      'SWPS-POS-BRANCHHEAD','substantive',5,7,v_event_id,
      'BP05 negative overlap fixture','BP05-POSITIVE:OVERLAP:POST'
    FROM bp05_fixture_officer o WHERE o.role_code='candidate3';
    RAISE EXCEPTION 'overlapping authorised-post appointment unexpectedly accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='overlapping authorised-post appointment unexpectedly accepted' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'overlapping authorised-post appointment was not rejected';
  END IF;

  IF (SELECT count(*) FROM sw_police.command_succession_candidates(v_command_post,0))<>3 THEN
    RAISE EXCEPTION 'three occupied direct-report posts must produce three eligible succession candidates';
  END IF;
  IF (SELECT candidate_personnel_id
      FROM sw_police.command_succession_candidates(v_command_post,0)
      ORDER BY substantive_rank_order DESC,candidate_personnel_id ASC LIMIT 1)<>v_candidate1 THEN
    RAISE EXCEPTION 'highest substantive rank must be selected before lower-ranked direct reports';
  END IF;
  IF (SELECT substantive_rank_order
      FROM sw_police.command_succession_candidates(v_command_post,0)
      ORDER BY substantive_rank_order DESC,candidate_personnel_id ASC LIMIT 1)<>4 THEN
    RAISE EXCEPTION 'rank-order selection did not preserve the top candidate rank';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.command_succession_candidates(v_command_post,0)
    WHERE candidate_personnel_id=v_candidate4
  ) THEN
    RAISE EXCEPTION 'candidate below the target position minimum substantive rank was not excluded';
  END IF;
  IF (
    SELECT array_agg(candidate_personnel_id ORDER BY substantive_rank_order DESC,candidate_personnel_id ASC)
    FROM sw_police.command_succession_candidates(v_command_post,0)
  ) IS DISTINCT FROM ARRAY[
    v_candidate1,
    least(v_candidate2,v_candidate3),
    greatest(v_candidate2,v_candidate3)
  ]::uuid[] THEN
    RAISE EXCEPTION 'equal-rank succession candidates must use stable personnel UUID ordering';
  END IF;

  -- A lower-ranked candidate must not be appointed over the highest-ranked
  -- eligible direct report, even when the proposed appointment otherwise fits.
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.acting_command_appointment(
      acting_command_appointment_id,command_post_id,acting_personnel_id,
      substantive_post_id,source_career_appointment_id,authoriser_personnel_id,
      authoriser_post_id,effective_from_tick,expected_end_tick,scope_ref,
      delegated_authorities,limitations,handover_ref,actor_ref,authority_ref,
      reason,source_ref,idempotency_key
    )
    SELECT 'BP05-CI-LOWER-ACTING-001',v_command_post,v_candidate2,o.post_id,
      o.position_appointment_id,v_director_personnel,v_director_post,5,18,
      'SWPS-UNIT-PATROL',ARRAY['UNIT_COMMAND'],ARRAY['NO_RANK_CHANGE'],
      'BP05-CI-LOWER-HANDOVER','npc:director','BP05:CI:AUTHORITY',
      'Negative test for rank order','BP05:CI:LOWER','BP05-CI-LOWER-ACTING-001'
    FROM bp05_fixture_officer o WHERE o.role_code='candidate2';
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'lower-ranked acting command candidate was incorrectly accepted';
  END IF;

  -- The correct candidate cannot be appointed by someone who does not
  -- substantively occupy the recorded superior post.
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.acting_command_appointment(
      acting_command_appointment_id,command_post_id,acting_personnel_id,
      substantive_post_id,source_career_appointment_id,authoriser_personnel_id,
      authoriser_post_id,effective_from_tick,expected_end_tick,scope_ref,
      delegated_authorities,limitations,handover_ref,actor_ref,authority_ref,
      reason,source_ref,idempotency_key
    )
    SELECT 'BP05-CI-WRONG-AUTH-001',v_command_post,v_candidate1,o.post_id,
      o.position_appointment_id,v_candidate2,v_director_post,5,18,
      'SWPS-UNIT-PATROL',ARRAY['UNIT_COMMAND'],ARRAY['NO_RANK_CHANGE'],
      'BP05-CI-WRONG-AUTH-HANDOVER','npc:candidate2','BP05:CI:AUTHORITY',
      'Negative test for authorising superior','BP05:CI:WRONG-AUTH','BP05-CI-WRONG-AUTH-001'
    FROM bp05_fixture_officer o WHERE o.role_code='candidate1';
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'non-superior officer was incorrectly accepted as acting-command authoriser';
  END IF;

  -- Correct highest-ranked direct-report candidate is appointed by the
  -- substantive holder of the superior division-director post.
  INSERT INTO sw_police.acting_command_appointment(
    acting_command_appointment_id,command_post_id,acting_personnel_id,
    substantive_post_id,source_career_appointment_id,authoriser_personnel_id,
    authoriser_post_id,effective_from_tick,expected_end_tick,scope_ref,
    delegated_authorities,limitations,handover_ref,actor_ref,authority_ref,
    reason,source_ref,idempotency_key
  )
  SELECT 'BP05-CI-ACTING-001',v_command_post,v_candidate1,o.post_id,
    o.position_appointment_id,v_director_personnel,v_director_post,0,20,
    'SWPS-UNIT-PATROL',ARRAY['UNIT_COMMAND'],ARRAY['NO_SUBSTANTIVE_RANK_CHANGE'],
    'BP05-CI-HANDOVER-001','npc:director','BP05:CI:AUTHORITY',
    'Positive-path acting command appointment','BP05:CI:ACTING','BP05-CI-ACTING-001'
  FROM bp05_fixture_officer o WHERE o.role_code='candidate1'
  RETURNING acting_command_appointment_id INTO STRICT v_appointment_id;

  IF (SELECT count(*) FROM sw_police.acting_command_authority_at_tick(5))<>1
     OR (SELECT count(*) FROM sw_police.command_delegation_at_tick(5))<>1 THEN
    RAISE EXCEPTION 'acting appointment must expose one acting authority and one matching command delegation';
  END IF;
  IF (SELECT delegate_personnel_id FROM sw_police.command_delegation_at_tick(5)
      WHERE delegation_id='SWPS-CMD-ACT-BP05-CI-ACTING-001')<>v_candidate1 THEN
    RAISE EXCEPTION 'command delegation does not resolve to the appointed acting officer';
  END IF;
  IF (SELECT rank_code FROM sw_police.career_current_rank
      WHERE personnel_id=v_candidate1)<>'CHIEF_INSPECTOR'
     OR (SELECT post_id FROM sw_police.career_current_post
      WHERE personnel_id=v_candidate1)<>'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-PATROL-001' THEN
    RAISE EXCEPTION 'acting command appointment must not alter substantive rank or post';
  END IF;

  -- Opening-baseline foundation credential fixture. This is an explicit
  -- BP30-approved pre-game credential, not a fabricated gameplay assessment.
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,effective_to_tick,subdelegation_allowed,
    source_decision_ref,source_ref
  ) VALUES
   ('BP30:BP05TEST:GRANT:QUALDEF:PATROL','player:bp05-test','domain:bp05-test',
    'BP05_TEST_OPENING_BASELINE','qualification_definition','qualification',
    'SWPS-QUAL-PATROL-OPERATIONS',0,NULL,false,'BP30:BP05TEST:BASELINE',
    'BP30:BP05TEST:GRANT:QUALDEF:PATROL'),
   ('BP30:BP05TEST:GRANT:QUALAWARD:PATROL','player:bp05-test','domain:bp05-test',
    'BP05_TEST_OPENING_BASELINE','qualification_award','qualification',
    'SWPS-QUAL-PATROL-OPERATIONS',0,NULL,false,'BP30:BP05TEST:BASELINE',
    'BP30:BP05TEST:GRANT:QUALAWARD:PATROL');

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
    rationale,conditions,source_ref,idempotency_key
  ) VALUES
   ('BP30:BP05TEST:DECISION:QUALDEF:PATROL','qualification_definition','approved',
    'player:bp05-test','domain:bp05-test','BP30:BP05TEST:GRANT:QUALDEF:PATROL',
    'qualification','SWPS-QUAL-PATROL-OPERATIONS',0,NULL,
    'Disposable BP05 acceptance fixture: approved opening Patrol foundation.',
    '{"provenance":"opening_baseline","effective_tick":0}'::jsonb,
    'BP30:BP05TEST:DECISION:QUALDEF:PATROL','BP30:BP05TEST:DECISION:QUALDEF:PATROL'),
   ('BP30:BP05TEST:DECISION:QUALAWARD:PATROL','qualification_award','approved',
    'player:bp05-test','domain:bp05-test','BP30:BP05TEST:GRANT:QUALAWARD:PATROL',
    'qualification','SWPS-QUAL-PATROL-OPERATIONS',0,NULL,
    'Disposable BP05 acceptance fixture: approved opening Patrol foundation awards.',
    '{"provenance":"opening_baseline","effective_tick":0}'::jsonb,
    'BP30:BP05TEST:DECISION:QUALAWARD:PATROL','BP30:BP05TEST:DECISION:QUALAWARD:PATROL');

  PERFORM sw_training.register_qualification_definition(
    'SWPS-QUAL-PATROL-OPERATIONS','1.0','Patrol Operations — Foundation',
    'SWPS-ACADEMY-OPENING-ISSUER',
    '{"provenance":"opening_baseline","competencies":["patrol safety","first response","public contact","task handover"],"explicit_limits":["no independent investigative command","no specialist tactical powers"]}'::jsonb,
    'BP30:BP05TEST:DECISION:QUALDEF:PATROL','domain:bp05-test',0,NULL,
    'BP32:BP05TEST:DEFINITION:PATROL'
  );

  FOREACH v_qualification_personnel_id IN ARRAY ARRAY[
    v_candidate1,v_candidate2,v_candidate3,v_candidate4
  ] LOOP
    v_qualification_evidence_ref:=
      'BP32:OPENING-BASELINE:EVIDENCE:BP05TEST:'||
      upper(replace(v_qualification_personnel_id::text,'-',''))||':PATROL';
    v_qualification_award_ref:=
      'BP32:OPENING-BASELINE:BP05TEST:'||
      upper(replace(v_qualification_personnel_id::text,'-',''))||
      ':SWPS-QUAL-PATROL-OPERATIONS';
    v_qualification_source_ref:=
      'BP32:OPENING-BASELINE:AWARD:BP05TEST:'||
      upper(replace(v_qualification_personnel_id::text,'-',''))||
      ':SWPS-QUAL-PATROL-OPERATIONS';

    PERFORM sw_training.record_opening_baseline_qualification_evidence(
      v_qualification_evidence_ref,v_qualification_personnel_id,
      'SWPS-QUAL-PATROL-OPERATIONS','1.0',
      'BP30:BP05TEST:DECISION:QUALAWARD:PATROL','domain:bp05-test',
      'BP32:OPENING-BASELINE:EVIDENCE-SOURCE:BP05TEST:'||
        upper(replace(v_qualification_personnel_id::text,'-','')),
      'BP32:OPENING-BASELINE:EVIDENCE-IDEM:BP05TEST:'||
        upper(replace(v_qualification_personnel_id::text,'-',''))
    );
    PERFORM sw_training.record_qualification_award(
      v_qualification_award_ref,v_qualification_personnel_id,
      'SWPS-QUAL-PATROL-OPERATIONS','1.0',
      'SWPS-ACADEMY-OPENING-ISSUER',
      'BP30:BP05TEST:DECISION:QUALAWARD:PATROL','domain:bp05-test',
      0,NULL,v_qualification_evidence_ref,
      v_qualification_source_ref,v_qualification_source_ref
    );
    PERFORM sw_training.publish_qualification_award_to_bp06(
      v_qualification_award_ref,
      'Disposable BP05 fixture: player-approved opening-baseline Patrol credential.',
      'BP32:OPENING-BASELINE:PUBLISH:BP05TEST:'||
        upper(replace(v_qualification_personnel_id::text,'-',''))
    );
  END LOOP;

  SELECT array_agg(m.membership_id ORDER BY m.membership_id)
  INTO STRICT v_patrol_memberships
  FROM sw_police.unit_membership m
  WHERE m.personnel_id=ANY(ARRAY[v_candidate1,v_candidate2,v_candidate3,v_candidate4]::uuid[])
    AND m.unit_id='SWPS-UNIT-PATROL'
    AND m.membership_type='primary'
    AND m.actual_end_tick IS NULL;
  IF cardinality(v_patrol_memberships)<>4 THEN
    RAISE EXCEPTION 'qualified Patrol fixture requires all four active primary members';
  END IF;
  SELECT minimum_crew_size,capability_codes
  INTO STRICT v_minimum_crew_size,v_patrol_capabilities
  FROM sw_police.unit_profile WHERE unit_id='SWPS-UNIT-PATROL';

  FOREACH v_capability_code IN ARRAY v_patrol_capabilities LOOP
    INSERT INTO sw_police.unit_capability_qualification_requirement(
      unit_id,capability_code,qualification_ref,minimum_qualified_members,
      effective_from_tick,effective_to_tick,approval_ref,source_ref
    ) VALUES(
      'SWPS-UNIT-PATROL',v_capability_code,'SWPS-QUAL-PATROL-OPERATIONS',
      v_minimum_crew_size,0,NULL,'BP30:BP05TEST:DECISION:QUALDEF:PATROL',
      'BP08:BP05TEST:CAPABILITY:'||v_capability_code
    );
  END LOOP;

  PERFORM * FROM sw_police.set_unit_operational_status(
    'SWPS-UNIT-PATROL','available',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Opening Patrol status verified for the disposable qualified-crew acceptance.',
    NULL,'BP08:TEST:PATROL-STATUS-AVAILABLE',
    'BP08:TEST:PATROL-STATUS-AVAILABLE',0
  );

  -- UNIT-020: populated negative path. Candidate5 is an active Patrol primary
  -- member but has no Patrol Operations award. A two-person crew ensures the
  -- configured minimum of two qualified members makes the missing award decisive.
  SELECT array_agg(m.membership_id ORDER BY m.membership_id)
  INTO STRICT v_unqualified_memberships
  FROM sw_police.unit_membership m
  WHERE m.personnel_id=ANY(ARRAY[v_candidate1,v_candidate5]::uuid[])
    AND m.unit_id='SWPS-UNIT-PATROL' AND m.membership_type='primary'
    AND m.actual_end_tick IS NULL;
  IF cardinality(v_unqualified_memberships)<>2 THEN
    RAISE EXCEPTION 'UNIT-020 fixture requires two active Patrol primary members including one unqualified officer';
  END IF;
  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.propose_unit_deployment_order(
      '00000000-0000-4000-8000-000000000820','SWPS-UNIT-PATROL','training_exercise',
      'BP08-UNIT-020-UNQUALIFIED',NULL,
      'Reject a crew containing an officer without the required Patrol qualification.',
      3::smallint,v_unqualified_memberships,v_patrol_capabilities,
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      1,10,'BP08:UNIT-020:UNQUALIFIED','BP08:UNIT-020:UNQUALIFIED'
    );
    RAISE EXCEPTION 'UNIT-020 accepted a crew without the required qualification';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error<>'required capability qualification policy or qualified crew evidence is missing' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment WHERE deployment_id='00000000-0000-4000-8000-000000000820')
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment_event WHERE source_ref='BP08:UNIT-020:UNQUALIFIED')
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment_member WHERE deployment_id='00000000-0000-4000-8000-000000000820') THEN
    RAISE EXCEPTION 'UNIT-020 rejection must leave no order, event or crew rows';
  END IF;

  -- UNIT-021: change one member's authoritative BP06 service state to leave,
  -- prove the same four-person crew is rejected, then restore service.
  SELECT appointment_id INTO STRICT v_unavailable_appointment
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=v_candidate4 AND is_primary AND service_state='active';
  PERFORM sw_police.transition_personnel_service_engagement(
    v_unavailable_appointment,'leave','BP08:UNIT-021:LEAVE',
    'simulation:personnel-availability','Disposable UNIT-021 unavailability test'
  );
  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.propose_unit_deployment_order(
      '00000000-0000-4000-8000-000000000819','SWPS-UNIT-PATROL','training_exercise',
      'BP08-UNIT-021-UNAVAILABLE',NULL,
      'Reject a crew containing an officer on leave.',
      3::smallint,v_patrol_memberships,v_patrol_capabilities,
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      1,10,'BP08:UNIT-021:UNAVAILABLE','BP08:UNIT-021:UNAVAILABLE'
    );
    RAISE EXCEPTION 'UNIT-021 accepted an unavailable officer';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error<>'deployment crew must be active NPC primary members and meet the unit minimum crew size' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment WHERE deployment_id='00000000-0000-4000-8000-000000000819')
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment_event WHERE source_ref='BP08:UNIT-021:UNAVAILABLE')
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment_member WHERE deployment_id='00000000-0000-4000-8000-000000000819') THEN
    RAISE EXCEPTION 'UNIT-021 rejection must leave no order, event or crew rows';
  END IF;
  PERFORM sw_police.transition_personnel_service_engagement(
    v_unavailable_appointment,'active','BP08:UNIT-021:RETURN',
    'simulation:personnel-availability','Restore NPC from disposable leave test'
  );

  -- UNIT-029: reject a task whose location cannot resolve within the single
  -- canonical Saltwater BP02 geography; leave no order, event or crew rows.
  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.propose_unit_deployment_order(
      '00000000-0000-4000-8000-000000000875','SWPS-UNIT-PATROL','planned_operation',
      'BP08-UNIT-029-EXTERNAL','external:outside-saltwater:district-1',
      'Attempt to task a Saltwater unit to a location outside Saltwater.',
      3::smallint,v_patrol_memberships,v_patrol_capabilities,
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      1,10,'BP08:UNIT-029:EXTERNAL','BP08:UNIT-029:EXTERNAL'
    );
    RAISE EXCEPTION 'UNIT-029 accepted a deployment outside Saltwater';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error='UNIT-029 accepted a deployment outside Saltwater' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment
       WHERE deployment_id='00000000-0000-4000-8000-000000000875')
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment_event
       WHERE source_ref='BP08:UNIT-029:EXTERNAL')
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment_member
       WHERE deployment_id='00000000-0000-4000-8000-000000000875') THEN
    RAISE EXCEPTION 'UNIT-029 external-location rejection left deployment, event or crew records';
  END IF;

  SELECT membership_id INTO STRICT v_patrol_membership
  FROM sw_police.unit_membership
  WHERE personnel_id=v_candidate1 AND unit_id='SWPS-UNIT-PATROL'
    AND membership_type='primary' AND actual_end_tick IS NULL
  ORDER BY effective_from_tick DESC LIMIT 1;

  -- Positive controlled qualified-crew deployment path: proposal, authority,
  -- issue, acknowledgement, mobilisation, activation and stand-down.
  SELECT event_id INTO STRICT v_deployment_event
  FROM sw_police.propose_unit_deployment_order(
    v_deployment_fixture,'SWPS-UNIT-PATROL','training_exercise',
    'BP08-TEST-TRAINING-DEPLOYMENT',NULL,
    'Qualified Patrol crew completes a controlled training deployment.',3::smallint,
    v_patrol_memberships,v_patrol_capabilities,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    1,10,'BP08:TEST:DEPLOYMENT:START','BP08:TEST:DEPLOYMENT:START'
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_deployment_fixture,'proposed','awaiting_approval',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Submit the qualified-crew order for command approval.',
    'BP08:TEST:DEPLOYMENT:AWAITING','BP08:TEST:DEPLOYMENT:AWAITING',1
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_deployment_fixture,'awaiting_approval','authorised',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Approve the qualified-crew training order.',
    'BP08:TEST:DEPLOYMENT:AUTHORISE','BP08:TEST:DEPLOYMENT:AUTHORISE',1
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_deployment_fixture,'authorised','issued',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Issue the approved training deployment.',
    'BP08:TEST:DEPLOYMENT:ISSUE','BP08:TEST:DEPLOYMENT:ISSUE',1
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_deployment_fixture,'issued','acknowledged',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Crew acknowledges the training deployment.',
    'BP08:TEST:DEPLOYMENT:ACK','BP08:TEST:DEPLOYMENT:ACK',1
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_deployment_fixture,'acknowledged','mobilising',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Qualified crew mobilises.',
    'BP08:TEST:DEPLOYMENT:MOBILISE','BP08:TEST:DEPLOYMENT:MOBILISE',1
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_deployment_fixture,'mobilising','active',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Qualified crew deployment is active.',
    'BP08:TEST:DEPLOYMENT:ACTIVE','BP08:TEST:DEPLOYMENT:ACTIVE',1
  );

  -- Exact proposal replay must return the existing order before readiness
  -- checks, without creating a duplicate order or event.
  SELECT deployment_id,status,assigned_members,event_id
  INTO STRICT v_proposal_replay,v_proposal_replay_status,
    v_proposal_replay_members,v_proposal_replay_event
  FROM sw_police.propose_unit_deployment_order(
    v_deployment_fixture,'SWPS-UNIT-PATROL','training_exercise',
    'BP08-TEST-TRAINING-DEPLOYMENT',NULL,
    'Qualified Patrol crew completes a controlled training deployment.',3::smallint,
    v_patrol_memberships,v_patrol_capabilities,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    1,10,'BP08:TEST:DEPLOYMENT:START','BP08:TEST:DEPLOYMENT:START'
  );
  IF v_proposal_replay<>v_deployment_fixture
     OR v_proposal_replay_status<>'active'
     OR v_proposal_replay_members<>4
     OR v_proposal_replay_event<>v_deployment_event
     OR (SELECT count(*) FROM sw_police.unit_deployment
       WHERE idempotency_key='BP08:TEST:DEPLOYMENT:START')<>1 THEN
    RAISE EXCEPTION 'exact BP08 deployment proposal replay created a duplicate or changed the original order';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_deployment_fixture,'proposed','stood_down',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Reject out-of-order deployment transition',
      'BP08:TEST:DEPLOYMENT:OUT-OF-ORDER',
      'BP08:TEST:DEPLOYMENT:OUT-OF-ORDER',1
    );
    RAISE EXCEPTION 'out-of-order deployment transition was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'deployment status conflict:%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected OR (SELECT status FROM sw_police.unit_deployment
      WHERE deployment_id=v_deployment_fixture)<>'active' THEN
    RAISE EXCEPTION 'out-of-order transition changed active deployment state';
  END IF;

  SELECT event_id INTO STRICT v_transition_event
  FROM sw_police.transition_bp08_unit_deployment_order(
    v_deployment_fixture,'active','stood_down',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Stand down the qualified training deployment',
    'BP08:TEST:DEPLOYMENT:STAND-DOWN',
    'BP08:TEST:DEPLOYMENT:STAND-DOWN',2
  );
  SELECT event_id INTO STRICT v_transition_replay
  FROM sw_police.transition_bp08_unit_deployment_order(
    v_deployment_fixture,'active','stood_down',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Stand down the qualified training deployment',
    'BP08:TEST:DEPLOYMENT:STAND-DOWN',
    'BP08:TEST:DEPLOYMENT:STAND-DOWN',2
  );
  IF v_transition_replay<>v_transition_event
     OR (SELECT status FROM sw_police.unit_deployment
       WHERE deployment_id=v_deployment_fixture)<>'stood_down'
     OR (SELECT actual_end_tick FROM sw_police.unit_deployment
       WHERE deployment_id=v_deployment_fixture)<>2
     OR (SELECT released_tick FROM sw_police.unit_deployment_member
       WHERE deployment_id=v_deployment_fixture AND membership_id=v_patrol_membership)<>2
     OR (SELECT count(*) FROM sw_police.unit_deployment_member
       WHERE deployment_id=v_deployment_fixture AND released_tick=2)<>4
     OR (SELECT count(*) FROM sw_police.unit_deployment_event
       WHERE deployment_id=v_deployment_fixture)<>8 THEN
    RAISE EXCEPTION 'stand-down must release assigned crew, append one event and replay idempotently';
  END IF;

  -- BP08 UNIT-032: risk-assess and explicitly displace a live task before
  -- an emergency replacement, then enforce the simulation-tick review.
  v_emergency_incident_id:=sw_incident.create_incident(
    'system','BP05-D03:EMERGENCY-INCIDENT-001',
    'Fictional major-event response used for emergency redeployment acceptance.',
    'test:bp05-emergency','BP05-D03:EMERGENCY-INCIDENT-001'
  );
  PERFORM sw_incident.transition_incident(v_emergency_incident_id,'AWAITING_TRIAGE',
    'test:bp05-emergency','BP05:CI:AUTHORITY','Emergency incident triage',
    'BP05-D03:EMERGENCY-INCIDENT-TRIAGE');
  PERFORM sw_incident.transition_incident(v_emergency_incident_id,'ASSESSED',
    'test:bp05-emergency','BP05:CI:AUTHORITY','Emergency incident assessed',
    'BP05-D03:EMERGENCY-INCIDENT-ASSESS');
  PERFORM sw_incident.transition_incident(v_emergency_incident_id,'ALLOCATED',
    'test:bp05-emergency','BP05:CI:AUTHORITY','Emergency incident allocated',
    'BP05-D03:EMERGENCY-INCIDENT-ALLOCATE');
  SELECT incident_ref INTO STRICT v_emergency_incident_ref
  FROM sw_incident.incident WHERE incident_id=v_emergency_incident_id;

  -- Create the live displaced task through the controlled BP08 writer.
  SELECT event_id INTO STRICT v_emergency_event
  FROM sw_police.propose_unit_deployment_order(
    v_displaced_deployment_id,'SWPS-UNIT-PATROL','training_exercise',
    'BP05-D03:DISPLACED-TASK',NULL,
    'Routine Patrol task to be displaced by the allocated major event.',
    4::smallint,v_patrol_memberships,v_patrol_capabilities,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    3,15,'BP05-D03:EMERGENCY-DISPLACED','BP05-D03:EMERGENCY-DISPLACED'
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_displaced_deployment_id,'proposed','awaiting_approval',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Submit routine Patrol task for approval.',
    'BP05-D03:DISPLACED-AWAITING','BP05-D03:DISPLACED-AWAITING',3
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_displaced_deployment_id,'awaiting_approval','authorised',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Authorise routine Patrol task.',
    'BP05-D03:DISPLACED-AUTHORISE','BP05-D03:DISPLACED-AUTHORISE',3
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_displaced_deployment_id,'authorised','issued',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Issue routine Patrol task.',
    'BP05-D03:DISPLACED-ISSUE','BP05-D03:DISPLACED-ISSUE',3
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_displaced_deployment_id,'issued','acknowledged',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Crew acknowledges routine Patrol task.',
    'BP05-D03:DISPLACED-ACK','BP05-D03:DISPLACED-ACK',3
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_displaced_deployment_id,'acknowledged','mobilising',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Routine Patrol crew mobilises.',
    'BP05-D03:DISPLACED-MOBILISE','BP05-D03:DISPLACED-MOBILISE',3
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_displaced_deployment_id,'mobilising','active',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Routine Patrol task becomes active.',
    'BP05-D03:DISPLACED-ACTIVE','BP05-D03:DISPLACED-ACTIVE',3
  );

  SELECT * INTO STRICT v_emergency_assessment
  FROM sw_police.record_unit_emergency_redeployment_assessment(
    v_emergency_deployment_id,v_displaced_deployment_id,v_emergency_incident_ref,
    'SWPS-UNIT-PATROL','BP05-D03:RISK-001','high',
    'Major-event response will leave the routine patrol task uncovered.',
    'Transfer the patrol task to the relief queue, notify dispatch and review the emergency unit at tick 6.',
    'officer-person:'||v_candidate1_person_id::text,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    3,6,'BP05-D03:EMERGENCY-ASSESSMENT','BP05-D03:EMERGENCY-ASSESSMENT-IDEM'
  );
  IF v_emergency_assessment.risk_assessment_ref<>'BP05-D03:RISK-001'
     OR v_emergency_assessment.review_due_tick<>6
     OR v_emergency_assessment.replayed THEN
    RAISE EXCEPTION 'emergency redeployment risk assessment did not persist its review deadline';
  END IF;

  SELECT * INTO STRICT v_emergency_displacement
  FROM sw_police.confirm_unit_emergency_redeployment_displacement(
    v_emergency_deployment_id,'officer-person:'||v_candidate1_person_id::text,
    'BP05:CI:AUTHORITY',3,
    'Displace routine patrol task to the relief queue for the allocated major event.',
    'BP05-D03:EMERGENCY-DISPLACEMENT','BP05-D03:EMERGENCY-DISPLACEMENT-IDEM'
  );
  IF v_emergency_displacement.resulting_status<>'reassigned'
     OR (SELECT status FROM sw_police.unit_deployment
         WHERE deployment_id=v_displaced_deployment_id)<>'reassigned'
     OR (SELECT released_tick FROM sw_police.unit_deployment_member
         WHERE deployment_id=v_displaced_deployment_id AND membership_id=v_patrol_membership)<>3 THEN
    RAISE EXCEPTION 'emergency redeployment must explicitly reassign the displaced task and release its crew';
  END IF;

  SELECT event_id INTO STRICT v_emergency_event
  FROM sw_police.propose_unit_deployment_order(
    v_emergency_deployment_id,'SWPS-UNIT-PATROL','emergency_redeployment',
    v_emergency_incident_ref,NULL,
    'Respond to the allocated fictional major event with a qualified Patrol crew.',
    1::smallint,v_patrol_memberships,v_patrol_capabilities,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    4,15,'BP05-D03:EMERGENCY-REPLACEMENT','BP05-D03:EMERGENCY-REPLACEMENT'
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_emergency_deployment_id,'proposed','awaiting_approval',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Submit emergency deployment for command approval.',
    'BP05-D03:EMERGENCY-AWAITING','BP05-D03:EMERGENCY-AWAITING',4
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_emergency_deployment_id,'awaiting_approval','authorised',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Authorise emergency deployment.',
    'BP05-D03:EMERGENCY-AUTHORISE','BP05-D03:EMERGENCY-AUTHORISE',4
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_emergency_deployment_id,'authorised','issued',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Issue emergency deployment.',
    'BP05-D03:EMERGENCY-ISSUE','BP05-D03:EMERGENCY-ISSUE',4
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_emergency_deployment_id,'issued','acknowledged',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Emergency crew acknowledges deployment.',
    'BP05-D03:EMERGENCY-ACK','BP05-D03:EMERGENCY-ACK',4
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_emergency_deployment_id,'acknowledged','mobilising',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Emergency crew mobilises.',
    'BP05-D03:EMERGENCY-MOBILISE','BP05-D03:EMERGENCY-MOBILISE',4
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_emergency_deployment_id,'mobilising','active',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Emergency deployment becomes active.',
    'BP05-D03:EMERGENCY-ACTIVE','BP05-D03:EMERGENCY-ACTIVE',4
  );

  SELECT * INTO STRICT v_emergency_review
  FROM sw_police.record_unit_emergency_redeployment_review(
    v_emergency_deployment_id,6,'stand_down',NULL,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Major-event surge has ended; stand down and return the crew to normal readiness.',
    'BP05-D03:EMERGENCY-REVIEW','BP05-D03:EMERGENCY-REVIEW-IDEM'
  );
  IF v_emergency_review.review_outcome<>'stand_down'
     OR v_emergency_review.replayed
     OR (SELECT status FROM sw_police.unit_deployment
         WHERE deployment_id=v_emergency_deployment_id)<>'stood_down'
     OR (SELECT actual_end_tick FROM sw_police.unit_deployment
         WHERE deployment_id=v_emergency_deployment_id)<>6
     OR (SELECT released_tick FROM sw_police.unit_deployment_member
         WHERE deployment_id=v_emergency_deployment_id AND membership_id=v_patrol_membership)<>6 THEN
    RAISE EXCEPTION 'emergency redeployment timed review must stand down the task and release crew';
  END IF;
  SELECT * INTO STRICT v_emergency_review
  FROM sw_police.record_unit_emergency_redeployment_review(
    v_emergency_deployment_id,6,'stand_down',NULL,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Major-event surge has ended; stand down and return the crew to normal readiness.',
    'BP05-D03:EMERGENCY-REVIEW','BP05-D03:EMERGENCY-REVIEW-IDEM'
  );
  IF NOT v_emergency_review.replayed THEN
    RAISE EXCEPTION 'emergency redeployment review must replay idempotently';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)'::regprocedure
  ) INTO v_emergency_gate_def;
  IF position('unit_emergency_redeployment_assessment' IN v_emergency_gate_def)=0
     OR position('unit_emergency_redeployment_displacement' IN v_emergency_gate_def)=0
     OR position('review_due_tick' IN v_emergency_gate_def)=0 THEN
    RAISE EXCEPTION 'emergency deployment proposal must require risk, displaced-task and timed-review evidence';
  END IF;
  v_emergency_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.propose_unit_deployment_order(
      '00000000-0000-4000-8000-000000000863','SWPS-UNIT-PATROL',
      'emergency_redeployment',v_emergency_incident_ref,NULL,
      'Attempt emergency order without its own risk and displacement assessment',
      1::smallint,v_patrol_memberships,v_patrol_capabilities,
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      7::bigint,15::bigint,'BP05-D03:EMERGENCY-MISSING-ASSESSMENT',
      'BP05-D03:EMERGENCY-MISSING-ASSESSMENT'
    );
    RAISE EXCEPTION 'emergency redeployment was accepted without a matching assessment and displaced-task record';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error<>'emergency redeployment requires a current incident, documented risk/mitigation, displaced-task reassignment and future review tick'
    THEN RAISE; END IF;
    v_emergency_rejected:=true;
  END;
  IF NOT v_emergency_rejected THEN
    RAISE EXCEPTION 'emergency redeployment missing-assessment gate did not reject';
  END IF;

  v_case_gate_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.propose_unit_deployment_order(
      '00000000-0000-4000-8000-000000000864','SWPS-UNIT-PATROL',
      'case_support','SW-CASE-NOT-FOUND',NULL,
      'Attempt case-support task without a persistent BP15 case',
      1::smallint,ARRAY[v_patrol_membership]::uuid[],ARRAY['patrol']::text[],
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      7::bigint,15::bigint,'BP05-D03:CASE-SUPPORT-MISSING',
      'BP05-D03:CASE-SUPPORT-MISSING'
    );
    RAISE EXCEPTION 'case-support order was accepted without a persistent BP15 case';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error<>'case-support deployment requires an active, allocated BP15 case with a current owner'
    THEN RAISE; END IF;
    v_case_gate_rejected:=true;
  END;
  IF NOT v_case_gate_rejected THEN
    RAISE EXCEPTION 'case-support order missing-case gate did not reject';
  END IF;

  -- BP08 UNIT-011/012: prove dual-command temporary attachment, home-post
  -- retention, one permitted extension, explicit return and BP37-driven expiry.
  IF (SELECT substantive_holder_personnel_id
      FROM sw_police.unit_command_roles_at_tick(5)
      WHERE unit_id='SWPS-UNIT-TRAFFIC'
        AND command_post_id='SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001')
      IS DISTINCT FROM v_candidate7 THEN
    RAISE EXCEPTION 'Traffic host unit must have the explicit substantive Sergeant supervisor fixture';
  END IF;
  v_attachment_day_ticks:=sw_police.bp08_attachment_ticks_per_day();
  v_attachment_due_tick:=5+(30*v_attachment_day_ticks);

  -- UNIT-027/028: when the disposable BP02 source map is installed (PKG-001),
  -- use an actual canonical neighbourhood ref to prove exclusive primary
  -- coverage, effective handover and immutable source-boundary versioning.
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    SELECT 'bp02:'||bp02_table||':'||bp02_source_id
    INTO v_area_ref
    FROM sw_runtime.bp02_identity_map
    WHERE bp02_table='bp02_neighbourhood'
    ORDER BY bp02_source_id LIMIT 1;
    IF v_area_ref IS NULL THEN
      RAISE EXCEPTION 'BP02 neighbourhood identity map is empty in integrated PKG fixture';
    END IF;

    SELECT event_id INTO STRICT v_coverage_event
    FROM sw_police.assign_unit_geographic_responsibility(
      v_coverage_patrol,'SWPS-UNIT-PATROL',v_area_ref,'SW-GEO-V1','primary',5,
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Patrol assumes primary responsibility for the canonical BP02 neighbourhood',
      'BP08:TEST:COVERAGE:PATROL','BP08:TEST:COVERAGE:PATROL'
    );
    SELECT event_id INTO STRICT v_coverage_replay_event
    FROM sw_police.assign_unit_geographic_responsibility(
      v_coverage_patrol,'SWPS-UNIT-PATROL',v_area_ref,'SW-GEO-V1','primary',5,
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Patrol assumes primary responsibility for the canonical BP02 neighbourhood',
      'BP08:TEST:COVERAGE:PATROL','BP08:TEST:COVERAGE:PATROL'
    );
    IF v_coverage_replay_event<>v_coverage_event THEN
      RAISE EXCEPTION 'BP02 primary coverage exact replay did not return the original event';
    END IF;

    v_coverage_conflict:=false;
    BEGIN
      PERFORM * FROM sw_police.assign_unit_geographic_responsibility(
        v_coverage_traffic,'SWPS-UNIT-TRAFFIC',v_area_ref,'SW-GEO-V1','primary',5,
        'officer-person:'||v_candidate7_person_id::text,
        'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
        'Reject competing primary ownership of the same BP02 neighbourhood',
        'BP08:TEST:COVERAGE:CONFLICT','BP08:TEST:COVERAGE:CONFLICT'
      );
      RAISE EXCEPTION 'two units were assigned primary responsibility for the same BP02 neighbourhood at one tick';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM<>'a primary unit already owns this BP02 area at the requested tick' THEN RAISE; END IF;
      v_coverage_conflict:=true;
    END;
    IF NOT v_coverage_conflict
       OR EXISTS(SELECT 1 FROM sw_police.unit_geographic_responsibility
         WHERE responsibility_id=v_coverage_traffic)
       OR EXISTS(SELECT 1 FROM sw_police.unit_geographic_responsibility_event
         WHERE source_ref='BP08:TEST:COVERAGE:CONFLICT') THEN
      RAISE EXCEPTION 'competing BP02 primary coverage left a partial assignment or event';
    END IF;

    PERFORM * FROM sw_police.end_unit_geographic_responsibility(
      v_coverage_patrol,
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Primary responsibility handed over at the effective boundary',
      'BP08:TEST:COVERAGE:PATROL-END','BP08:TEST:COVERAGE:PATROL-END',9
    );
    SELECT event_id INTO STRICT v_coverage_event
    FROM sw_police.assign_unit_geographic_responsibility(
      v_coverage_traffic,'SWPS-UNIT-TRAFFIC',v_area_ref,'SW-GEO-V1','primary',9,
      'officer-person:'||v_candidate7_person_id::text,
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
      'Traffic assumes primary responsibility after Patrol handover',
      'BP08:TEST:COVERAGE:TRAFFIC','BP08:TEST:COVERAGE:TRAFFIC'
    );
    SELECT unit_id INTO STRICT v_coverage_owner
    FROM sw_police.unit_geographic_responsibility_at_tick(8)
    WHERE canonical_area_ref=v_area_ref AND responsibility_type='primary';
    IF v_coverage_owner<>'SWPS-UNIT-PATROL' THEN
      RAISE EXCEPTION 'Patrol must remain primary owner before the handover tick';
    END IF;
    SELECT unit_id INTO STRICT v_coverage_owner
    FROM sw_police.unit_geographic_responsibility_at_tick(9)
    WHERE canonical_area_ref=v_area_ref AND responsibility_type='primary';
    IF v_coverage_owner<>'SWPS-UNIT-TRAFFIC'
       OR (SELECT boundary_version FROM sw_police.unit_geographic_responsibility_at_tick(9)
           WHERE canonical_area_ref=v_area_ref AND responsibility_type='primary')<>'SW-GEO-V1' THEN
      RAISE EXCEPTION 'BP02 primary coverage handover or boundary version was not preserved';
    END IF;
  END IF;

  -- UNIT-018: a valid commander with the wrong unit's authority reference
  -- cannot approve the home side of a cross-unit attachment.
  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.create_unit_temporary_attachment(
      '00000000-0000-4000-8000-000000000813'::uuid,v_candidate2,
      'SWPS-UNIT-PATROL','SWPS-UNIT-TRAFFIC',
      'Reject a mismatched home-unit authority reference',
      'BP08:TEST:TRAFFIC-SUPPORT',v_candidate7,
      5,v_attachment_due_tick,
      'officer-person:'||v_candidate1_person_id::text,
      'officer-person:'||v_candidate7_person_id::text,
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
      'BP08:TEST:ATTACHMENT:WRONG-AUTHORITY',
      'BP08:TEST:ATTACHMENT:WRONG-AUTHORITY'
    );
    RAISE EXCEPTION 'attachment accepted a host-unit authority reference for the home unit';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'both home and host BP05 command approvals are required' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR EXISTS(SELECT 1 FROM sw_police.unit_temporary_attachment
       WHERE attachment_id='00000000-0000-4000-8000-000000000813'::uuid)
     OR EXISTS(SELECT 1 FROM sw_police.unit_temporary_attachment_event
       WHERE source_ref='BP08:TEST:ATTACHMENT:WRONG-AUTHORITY') THEN
    RAISE EXCEPTION 'mismatched BP05 home authority left an attachment or lifecycle event';
  END IF;

  SELECT attachment_id INTO STRICT v_attachment_home_return
  FROM sw_police.create_unit_temporary_attachment(
    '00000000-0000-4000-8000-000000000811'::uuid,v_candidate2,
    'SWPS-UNIT-PATROL','SWPS-UNIT-TRAFFIC',
    'Temporary Traffic support for a planned operational exercise',
    'BP08:TEST:TRAFFIC-SUPPORT',v_candidate7,
    5,v_attachment_due_tick,
    'officer-person:'||v_candidate1_person_id::text,
    'officer-person:'||v_candidate7_person_id::text,
    'BP05:CI:AUTHORITY',
    'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
    'BP08:TEST:ATTACHMENT:HOME-RETURN',
    'BP08:TEST:ATTACHMENT:HOME-RETURN'
  );

  SELECT attachment_id INTO STRICT v_attachment_replay
  FROM sw_police.create_unit_temporary_attachment(
    v_attachment_home_return,v_candidate2,
    'SWPS-UNIT-PATROL','SWPS-UNIT-TRAFFIC',
    'Temporary Traffic support for a planned operational exercise',
    'BP08:TEST:TRAFFIC-SUPPORT',v_candidate7,
    5,v_attachment_due_tick,
    'officer-person:'||v_candidate1_person_id::text,
    'officer-person:'||v_candidate7_person_id::text,
    'BP05:CI:AUTHORITY',
    'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
    'BP08:TEST:ATTACHMENT:HOME-RETURN',
    'BP08:TEST:ATTACHMENT:HOME-RETURN'
  );
  IF v_attachment_replay<>v_attachment_home_return THEN
    RAISE EXCEPTION 'temporary attachment exact replay did not return the original attachment identity';
  END IF;

  PERFORM * FROM sw_police.extend_unit_temporary_attachment(
    v_attachment_home_return,5+(60*v_attachment_day_ticks),
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Approved one-time extension for continuing temporary support',
    'BP08:TEST:ATTACHMENT:EXTEND','BP08:TEST:ATTACHMENT:EXTEND',5
  );
  PERFORM * FROM sw_police.extend_unit_temporary_attachment(
    v_attachment_home_return,5+(60*v_attachment_day_ticks),
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Approved one-time extension for continuing temporary support',
    'BP08:TEST:ATTACHMENT:EXTEND','BP08:TEST:ATTACHMENT:EXTEND',5
  );
  IF (SELECT extension_count FROM sw_police.unit_temporary_attachment
      WHERE attachment_id=v_attachment_home_return)<>1
     OR (SELECT planned_end_tick FROM sw_police.unit_temporary_attachment
      WHERE attachment_id=v_attachment_home_return)<>5+(60*v_attachment_day_ticks) THEN
    RAISE EXCEPTION 'temporary attachment must record exactly one BP37-bounded extension';
  END IF;

  -- A separate one-day attachment exercises the due-expiry processor without
  -- advancing the disposable simulation through 30+ fictional days.
  v_attachment_due_tick:=5+v_attachment_day_ticks;
  SELECT attachment_id INTO STRICT v_attachment_expiry
  FROM sw_police.create_unit_temporary_attachment(
    '00000000-0000-4000-8000-000000000812'::uuid,v_candidate3,
    'SWPS-UNIT-PATROL','SWPS-UNIT-TRAFFIC',
    'Temporary Traffic support to exercise automatic expiry',
    'BP08:TEST:TRAFFIC-EXPIRY',v_candidate7,
    5,v_attachment_due_tick,
    'officer-person:'||v_candidate1_person_id::text,
    'officer-person:'||v_candidate7_person_id::text,
    'BP05:CI:AUTHORITY',
    'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
    'BP08:TEST:ATTACHMENT:EXPIRY',
    'BP08:TEST:ATTACHMENT:EXPIRY'
  );
  IF (SELECT lifecycle_state FROM sw_police.unit_temporary_attachment
      WHERE attachment_id=v_attachment_expiry)<>'active'
     OR (SELECT count(*) FROM sw_police.unit_membership
      WHERE personnel_id=v_candidate2 AND unit_id='SWPS-UNIT-PATROL'
        AND membership_type='primary' AND actual_end_tick IS NULL)<>1
     OR EXISTS(SELECT 1 FROM sw_police.unit_membership
      WHERE personnel_id=v_candidate2 AND unit_id='SWPS-UNIT-TRAFFIC'
        AND membership_type='primary') THEN
    RAISE EXCEPTION 'temporary attachment must preserve the home primary membership without creating a host primary membership';
  END IF;

  -- CAREER-022: an acting-only Chief appointment is not a valid route.
  -- Chief succession is exclusively the dedicated formal BP05 selection path.
  SELECT post_id INTO STRICT v_chief_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-CHIEF'
  ORDER BY post_id
  LIMIT 1;
  v_rejected:=false;
  v_error:=NULL;
  BEGIN
    INSERT INTO sw_police.acting_command_appointment(
      acting_command_appointment_id,command_post_id,acting_personnel_id,
      substantive_post_id,source_career_appointment_id,authoriser_personnel_id,
      authoriser_post_id,effective_from_tick,expected_end_tick,scope_ref,
      delegated_authorities,limitations,handover_ref,actor_ref,authority_ref,
      reason,source_ref,idempotency_key
    )
    SELECT
      'BP05-CHIEF-ACTING-FORBIDDEN',v_chief_post,o.personnel_id,
      o.post_id,o.position_appointment_id,v_director_personnel,
      v_director_post,5,20,'BP05:CHIEF:ACTING-ONLY:FORBIDDEN',
      ARRAY['temporary command coordination']::text[],
      ARRAY['does not confer formal Chief appointment or tenure']::text[],
      'BP05:CHIEF:ACTING-ONLY:HANDOVER','test:bp07-career-022',
      'BP05:AUTHORITY:CHIEF-SELECTION-ONLY',
      'Acting-only Chief status must not create a formal Chief tenure or service exception',
      'BP05:CHIEF:ACTING-ONLY:FORBIDDEN',
      'bp05-chief-acting-only-forbidden-0001'
    FROM bp05_fixture_officer o
    WHERE o.role_code='candidate1';
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
    v_error:=SQLERRM;
  END;
  IF NOT v_rejected
     OR v_error NOT LIKE '%Police Chief succession must use the dedicated BP05 Chief selection procedure%'
     OR EXISTS(
       SELECT 1 FROM sw_police.acting_command_appointment
       WHERE acting_command_appointment_id='BP05-CHIEF-ACTING-FORBIDDEN'
     ) THEN
    RAISE EXCEPTION 'CAREER-022 acting-only Chief route was not rejected by the dedicated Chief succession boundary; error=%',v_error;
  END IF;

  -- A second overlapping appointment for the same command post/officer is blocked.
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.acting_command_appointment(
      acting_command_appointment_id,command_post_id,acting_personnel_id,
      substantive_post_id,source_career_appointment_id,authoriser_personnel_id,
      authoriser_post_id,effective_from_tick,expected_end_tick,scope_ref,
      delegated_authorities,limitations,handover_ref,actor_ref,authority_ref,
      reason,source_ref,idempotency_key
    )
    SELECT 'BP05-CI-OVERLAP-001',v_command_post,v_candidate1,o.post_id,
      o.position_appointment_id,v_director_personnel,v_director_post,6,19,
      'SWPS-UNIT-PATROL',ARRAY['UNIT_COMMAND'],ARRAY['NO_SUBSTANTIVE_RANK_CHANGE'],
      'BP05-CI-OVERLAP-HANDOVER','npc:director','BP05:CI:AUTHORITY',
      'Negative test for overlap','BP05:CI:OVERLAP','BP05-CI-OVERLAP-001'
    FROM bp05_fixture_officer o WHERE o.role_code='candidate1';
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'overlapping acting command appointment was incorrectly accepted';
  END IF;

  -- Natural expiry and early termination are both resolved on simulation ticks.
  IF (SELECT count(*) FROM sw_police.acting_command_authority_at_tick(20))<>0
     OR (SELECT count(*) FROM sw_police.command_delegation_at_tick(20))<>0 THEN
    RAISE EXCEPTION 'acting authority must expire at its expected end tick';
  END IF;
  SELECT sw_police.end_acting_command_appointment(
    'BP05-CI-ACTING-001',10,'npc:director','BP05:CI:AUTHORITY',
    'Command handover completed','BP05:CI:EARLY-END','BP05-CI-ACTING-END-001'
  ) INTO v_end_event;
  IF (SELECT count(*) FROM sw_police.acting_command_authority_at_tick(9))<>1
     OR (SELECT count(*) FROM sw_police.acting_command_authority_at_tick(10))<>0
     OR (SELECT count(*) FROM sw_police.command_delegation_at_tick(10))<>0 THEN
    RAISE EXCEPTION 'early termination must close acting authority and its delegation at the same tick';
  END IF;
  IF sw_police.end_acting_command_appointment(
    'BP05-CI-ACTING-001',10,'npc:director','BP05:CI:AUTHORITY',
    'Command handover completed','BP05:CI:EARLY-END','BP05-CI-ACTING-END-001'
  )<>v_end_event THEN
    RAISE EXCEPTION 'acting appointment termination replay must return its original event';
  END IF;

  IF (SELECT count(*) FROM sw_police.acting_command_appointment_event
      WHERE acting_command_appointment_id='BP05-CI-ACTING-001'
        AND event_kind='terminated')<>1
     OR (SELECT count(*) FROM sw_police.command_delegation_termination
      WHERE delegation_id='SWPS-CMD-ACT-BP05-CI-ACTING-001')<>1 THEN
    RAISE EXCEPTION 'early termination must create one appointment and one delegation termination record';
  END IF;

  -- Candidate1's substantive rank is reduced at the same effective tick,
  -- leaving candidate4 as the highest-ranked eligible successor while both
  -- remain within the Patrol Officer post's rank limits.
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_rank_assigned,clock_timestamp(),0,'person',
    (SELECT person_id FROM bp05_fixture_officer WHERE role_code='candidate1'),
    'BP05-POSITIVE:RANK-FUTURE:CANDIDATE1',
    jsonb_build_object('npc_fixture',true,'effective_tick',10,'rank_change','Inspector'),
    'BP05-POSITIVE:RANK-FUTURE:CANDIDATE1'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,source_event_id,decision_ref,idempotency_key
  )
  SELECT gen_random_uuid(),o.career_id,o.personnel_id,'INSPECTOR','substantive',
    10,v_event_id,'BP05 future-effective rank change for handover fixture',
    'BP05-POSITIVE:RANK-FUTURE:CANDIDATE1'
  FROM bp05_fixture_officer o WHERE o.role_code='candidate1';

  -- The highest-ranked eligible direct report succeeds the outgoing acting
  -- commander at the organisational command post on tick 10.
  INSERT INTO sw_police.acting_command_appointment(
    acting_command_appointment_id,command_post_id,acting_personnel_id,
    substantive_post_id,source_career_appointment_id,authoriser_personnel_id,
    authoriser_post_id,effective_from_tick,expected_end_tick,scope_ref,
    delegated_authorities,limitations,handover_ref,actor_ref,authority_ref,
    reason,source_ref,idempotency_key
  )
  SELECT 'BP05-CI-ACTING-002',v_command_post,v_candidate4,o.post_id,
    o.position_appointment_id,v_director_personnel,v_director_post,10,20,
    'SWPS-UNIT-PATROL',ARRAY['UNIT_COMMAND'],ARRAY['NO_SUBSTANTIVE_RANK_CHANGE'],
    'BP05-CI-HANDOVER-002','npc:director','BP05:CI:AUTHORITY',
    'Successor acting command appointment after accepted organisational handover',
    'BP05:CI:ACTING:SUCCESSOR','BP05-CI-ACTING-002'
  FROM bp05_fixture_officer o WHERE o.role_code='candidate4';

  v_handover_document:=jsonb_build_object(
    'handover_ref','BP05-ORG-HANDOVER-001',
    'command_post_id',v_command_post,
    'outgoing_personnel_id',v_candidate1::text,
    'incoming_personnel_id',v_candidate4::text,
    'prepared_by_ref','npc:director',
    'authority_ref','BP05:ORG:COMMAND-AUTHORITY',
    'source_ref','BP05:ORG:HANDOVER-001',
    'effective_tick',10,
    'record_status','PROJECTED_NOT_PERSISTED',
    'read_only',true,
    'handover_ready',true,
    'commander_decisions',jsonb_build_array(
      jsonb_build_object('decision_ref','BP05:ORG:DECISION-001','decision','SUCCESSION_ACCEPTED')
    ),
    'outstanding_actions',jsonb_build_array(),
    'responsibility_transfers',jsonb_build_array(
      jsonb_build_object(
        'from_ref',v_candidate1::text,'to_ref',v_candidate4::text,
        'command_post_id',v_command_post,
        'responsibilities',jsonb_build_array('UNIT_COMMAND')
      )
    ),
    'acknowledgements',jsonb_build_array(
      jsonb_build_object('recipient_ref',v_candidate1::text,
        'acknowledgement','RELEASED','handover_ref','BP05-ORG-HANDOVER-001'),
      jsonb_build_object('recipient_ref',v_candidate4::text,
        'acknowledgement','ACCEPTED','handover_ref','BP05-ORG-HANDOVER-001')
    )
  );

  SELECT sw_police.record_organisation_command_handover(
    v_command_post,'BP05-ORG-HANDOVER-001',
    v_candidate1,v_candidate4,'acting','acting',
    NULL,NULL,'BP05-CI-ACTING-001','BP05-CI-ACTING-002',
    v_director_personnel,v_director_post,'npc:director',
    'BP05:ORG:COMMAND-AUTHORITY','BP05:ORG:HANDOVER-001',10,
    v_handover_document,'BP05-ORG-HANDOVER-IDEM-001'
  ) INTO v_handover_id;

  IF (SELECT count(*) FROM sw_police.organisation_command_handover_at_tick(v_command_post,9))<>0
     OR (SELECT count(*) FROM sw_police.organisation_command_handover_at_tick(v_command_post,10))<>1 THEN
    RAISE EXCEPTION 'organisational handover must resolve only from its effective simulation tick';
  END IF;
  IF (SELECT incoming_personnel_id
      FROM sw_police.organisation_command_handover_at_tick(v_command_post,10))<>v_candidate4
     OR (SELECT handover_document->>'record_status'
      FROM sw_police.organisation_command_handover_at_tick(v_command_post,10))<>'PERSISTED' THEN
    RAISE EXCEPTION 'organisational command handover must persist the accepted incoming commander and status';
  END IF;

  SELECT sw_police.record_organisation_command_handover(
    v_command_post,'BP05-ORG-HANDOVER-001',
    v_candidate1,v_candidate4,'acting','acting',
    NULL,NULL,'BP05-CI-ACTING-001','BP05-CI-ACTING-002',
    v_director_personnel,v_director_post,'npc:director',
    'BP05:ORG:COMMAND-AUTHORITY','BP05:ORG:HANDOVER-001',10,
    v_handover_document,'BP05-ORG-HANDOVER-IDEM-001'
  ) INTO v_handover_replay;
  IF v_handover_replay<>v_handover_id THEN
    RAISE EXCEPTION 'organisational command handover idempotent replay must return its original record';
  END IF;

  -- Acknowledgement and superior-authority controls reject incomplete transfers.
  v_bad_handover_document:=jsonb_set(v_handover_document,'{acknowledgements}','[]'::jsonb,true);
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_organisation_command_handover(
      v_command_post,'BP05-ORG-HANDOVER-BAD-ACK',
      v_candidate1,v_candidate4,'acting','acting',
      NULL,NULL,'BP05-CI-ACTING-001','BP05-CI-ACTING-002',
      v_director_personnel,v_director_post,'npc:director',
      'BP05:ORG:COMMAND-AUTHORITY','BP05:ORG:HANDOVER-BAD-ACK',10,
      v_bad_handover_document,'BP05-ORG-HANDOVER-IDEM-BAD-ACK'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'organisational handover without release and acceptance acknowledgements was accepted';
  END IF;

  v_bad_handover_document:=jsonb_set(v_handover_document,'{handover_ref}',
    '"BP05-ORG-HANDOVER-BAD-AUTH"'::jsonb,true);
  v_bad_handover_document:=jsonb_set(v_bad_handover_document,'{source_ref}',
    '"BP05:ORG:HANDOVER-BAD-AUTH"'::jsonb,true);
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_organisation_command_handover(
      v_command_post,'BP05-ORG-HANDOVER-BAD-AUTH',
      v_candidate1,v_candidate4,'acting','acting',
      NULL,NULL,'BP05-CI-ACTING-001','BP05-CI-ACTING-002',
      v_candidate2,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-PATROL-002',
      'npc:candidate2','BP05:ORG:COMMAND-AUTHORITY',
      'BP05:ORG:HANDOVER-BAD-AUTH',10,
      v_bad_handover_document,'BP05-ORG-HANDOVER-IDEM-BAD-AUTH'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'non-superior officer was incorrectly accepted as organisational handover authoriser';
  END IF;

  IF (SELECT count(*) FROM sw_police.organisation_command_handover
      WHERE command_post_id=v_command_post)<>1
     OR (SELECT count(*) FROM sw_police.organisation_command_handover_history(v_command_post))<>1 THEN
    RAISE EXCEPTION 'organisational handover must create one immutable post history record';
  END IF;

  -- A substantive command post transition is independently supported. The
  -- outgoing Branch Head holds the post through tick 9; the successor begins
  -- the same post at tick 10, with the Division Director authorising transfer.
  v_substantive_handover_document:=jsonb_build_object(
    'handover_ref','BP05-ORG-HANDOVER-SUBSTANTIVE-001',
    'command_post_id','SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    'outgoing_personnel_id',v_candidate5::text,
    'incoming_personnel_id',v_candidate6::text,
    'prepared_by_ref','npc:director',
    'authority_ref','BP05:ORG:BRANCH:AUTHORITY',
    'source_ref','BP05:ORG:BRANCH:HANDOVER-001',
    'effective_tick',10,
    'record_status','PROJECTED_NOT_PERSISTED',
    'read_only',true,
    'handover_ready',true,
    'commander_decisions',jsonb_build_array(
      jsonb_build_object('decision_ref','BP05:ORG:BRANCH:DECISION-001','decision','SUCCESSION_ACCEPTED')
    ),
    'outstanding_actions',jsonb_build_array(),
    'responsibility_transfers',jsonb_build_array(
      jsonb_build_object(
        'from_ref',v_candidate5::text,'to_ref',v_candidate6::text,
        'command_post_id','SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
        'responsibilities',jsonb_build_array('BRANCH_COMMAND')
      )
    ),
    'acknowledgements',jsonb_build_array(
      jsonb_build_object('recipient_ref',v_candidate5::text,
        'acknowledgement','RELEASED','handover_ref','BP05-ORG-HANDOVER-SUBSTANTIVE-001'),
      jsonb_build_object('recipient_ref',v_candidate6::text,
        'acknowledgement','ACCEPTED','handover_ref','BP05-ORG-HANDOVER-SUBSTANTIVE-001')
    )
  );

  SELECT sw_police.record_organisation_command_handover(
    'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    'BP05-ORG-HANDOVER-SUBSTANTIVE-001',
    v_candidate5,v_candidate6,'substantive','substantive',
    (SELECT position_appointment_id FROM bp05_fixture_officer WHERE role_code='candidate5'),
    (SELECT position_appointment_id FROM bp05_fixture_officer WHERE role_code='candidate6'),
    NULL,NULL,v_director_personnel,v_director_post,'npc:director',
    'BP05:ORG:BRANCH:AUTHORITY','BP05:ORG:BRANCH:HANDOVER-001',10,
    v_substantive_handover_document,'BP05-ORG-HANDOVER-SUBSTANTIVE-IDEM-001'
  ) INTO v_substantive_handover_id;

  IF (SELECT count(*) FROM sw_police.organisation_command_handover_at_tick(
        'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',9))<>0
     OR (SELECT incoming_personnel_id
       FROM sw_police.organisation_command_handover_at_tick(
         'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',10))<>v_candidate6 THEN
    RAISE EXCEPTION 'substantive organisational handover must resolve the new Branch Head only from tick 10';
  END IF;
  IF (SELECT count(*) FROM sw_police.organisation_command_handover
      WHERE command_post_id='SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001')<>1
     OR v_substantive_handover_id IS NULL THEN
    RAISE EXCEPTION 'substantive organisational handover must persist its own immutable command-post record';
  END IF;

  -- BP05 permanent organisational command handovers must not create or mutate
  -- BP12 incident command handover records.
  SELECT count(*) INTO v_bp12_handover_count
  FROM sw_incident.command_handover;
  IF v_bp12_handover_count<>0 THEN
    RAISE EXCEPTION 'BP05 organisational command handover leaked into BP12 incident command history';
  END IF;

  SELECT count(*) INTO v_bp05_handover_count
  FROM sw_police.organisation_command_handover;
  SELECT count(*) INTO v_bp05_post_appointment_count
  FROM sw_police.career_post_appointment;
  SELECT count(*) INTO v_bp05_structure_version_count
  FROM sw_police.structure_version;

  -- Now write a distinct incident command handover through the BP12-owned
  -- writer. It must leave BP05 post occupancy, structural versions and
  -- permanent organisational command history unchanged.
  v_bp12_incident_id:=sw_incident.create_incident(
    'system','BP05-D03:INCIDENT-001',
    'Disposable BP05/BP12 command-boundary acceptance incident.',
    'test:bp05-d03','BP05-D03:INCIDENT-001'
  );
  SELECT incident_ref INTO STRICT v_bp12_incident_ref
  FROM sw_incident.incident WHERE incident_id=v_bp12_incident_id;

  SELECT membership_id INTO STRICT v_bp08_incident_membership
  FROM sw_police.unit_membership
  WHERE personnel_id=v_candidate1 AND unit_id='SWPS-UNIT-PATROL'
    AND membership_type='primary' AND effective_from_tick<=0
    AND (actual_end_tick IS NULL OR actual_end_tick>=0)
  ORDER BY effective_from_tick DESC LIMIT 1;

  -- BP15 owns the case and its incident linkage; BP08 owns the case-support
  -- deployment. The BP12 handover must reconcile this active BP08 order.
  v_bp15_case_id:='SW-CASE-BP05-HANDOVER-001';
  PERFORM * FROM sw_police.register_case_record(
    v_bp15_case_id,'BP05/BP12 case-support handover acceptance',
    'Player-approved disposable opening-baseline case fixture',
    'officer-person:'||v_candidate1_person_id::text,
    ARRAY[v_bp12_incident_ref]::text[],
    'BP15:TEST:CLASSIFICATION:BP05',
    'domain:bp05-test',0,
    'BP15:BP05TEST:CASE-REGISTER','BP15:BP05TEST:CASE-REGISTER'
  );
  PERFORM * FROM sw_police.change_case_state(
    v_bp15_case_id,'REGISTERED','ALLOCATED','domain:bp05-test',0,
    'Allocate the BP15 case to its recorded owner.',
    'BP15:BP05TEST:CASE-ALLOCATE','BP15:BP05TEST:CASE-ALLOCATE'
  );
  PERFORM * FROM sw_police.change_case_state(
    v_bp15_case_id,'ALLOCATED','ACTIVE','domain:bp05-test',0,
    'Activate the BP15 case for unit case-support.',
    'BP15:BP05TEST:CASE-ACTIVATE','BP15:BP05TEST:CASE-ACTIVATE'
  );
  IF NOT sw_police.bp08_case_support_case_is_valid(v_bp15_case_id) THEN
    RAISE EXCEPTION 'BP15 case must be active, allocated and owned before BP08 case-support deployment';
  END IF;

  SELECT event_id INTO STRICT v_bp08_incident_deployment_event
  FROM sw_police.propose_unit_deployment_order(
    v_bp08_incident_deployment,'SWPS-UNIT-PATROL','case_support',
    v_bp15_case_id,NULL,
    'Provide qualified Patrol support to the active BP15 case linked to this BP12 incident.',
    2::smallint,v_patrol_memberships,v_patrol_capabilities,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    0,20,'BP05-D03:CASE-SUPPORT-DEPLOYMENT','BP05-D03:CASE-SUPPORT-DEPLOYMENT'
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_incident_deployment,'proposed','awaiting_approval',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Submit case-support deployment for command approval.',
    'BP05-D03:CASE-SUPPORT-AWAITING','BP05-D03:CASE-SUPPORT-AWAITING',0
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_incident_deployment,'awaiting_approval','authorised',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Authorise case-support deployment.',
    'BP05-D03:CASE-SUPPORT-AUTHORISE','BP05-D03:CASE-SUPPORT-AUTHORISE',0
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_incident_deployment,'authorised','issued',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Issue case-support deployment.',
    'BP05-D03:CASE-SUPPORT-ISSUE','BP05-D03:CASE-SUPPORT-ISSUE',0
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_incident_deployment,'issued','acknowledged',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Case-support crew acknowledges the task.',
    'BP05-D03:CASE-SUPPORT-ACK','BP05-D03:CASE-SUPPORT-ACK',0
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_incident_deployment,'acknowledged','mobilising',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Case-support crew mobilises.',
    'BP05-D03:CASE-SUPPORT-MOBILISE','BP05-D03:CASE-SUPPORT-MOBILISE',0
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_incident_deployment,'mobilising','active',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Case-support deployment becomes active.',
    'BP05-D03:CASE-SUPPORT-ACTIVE','BP05-D03:CASE-SUPPORT-ACTIVE',0
  );

  SELECT * INTO STRICT v_preference_result
  FROM sw_police.record_player_unit_preference(
    'BP05-D03:PLAYER-PREFERENCE-001','SWPS-UNIT-PATROL',
    'player:preferred-patrol-task','Player requests a different patrol priority',
    0,'BP05-D03:PLAYER-PREFERENCE','BP05-D03:PLAYER-PREFERENCE-IDEM-001'
  );
  IF v_preference_result.decision<>'refused_conflict'
     OR v_preference_result.blocking_deployment_id<>v_bp08_incident_deployment
     OR (SELECT status FROM sw_police.unit_deployment
         WHERE deployment_id=v_bp08_incident_deployment)<>'active' THEN
    RAISE EXCEPTION 'player preference must be refused while an authorised incident deployment remains active';
  END IF;
  SELECT * INTO STRICT v_preference_replay
  FROM sw_police.record_player_unit_preference(
    'BP05-D03:PLAYER-PREFERENCE-001','SWPS-UNIT-PATROL',
    'player:preferred-patrol-task','Player requests a different patrol priority',
    0,'BP05-D03:PLAYER-PREFERENCE','BP05-D03:PLAYER-PREFERENCE-IDEM-001'
  );
  IF NOT v_preference_replay.replayed OR
     v_preference_replay.preference_event_id<>v_preference_result.preference_event_id THEN
    RAISE EXCEPTION 'player preference refusal must replay idempotently';
  END IF;

  BEGIN
    PERFORM * FROM sw_police.change_unit_lifecycle_state(
      'SWPS-UNIT-PATROL','suspended',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Attempt suspension with active incident deployment',
      'BP05-D03:ACTIVE-DEPLOYMENT-SUSPEND-TEST',
      'BP05-D03:ACTIVE-DEPLOYMENT-SUSPEND-TEST',0
    );
    RAISE EXCEPTION 'unit suspension was accepted while an incident deployment remained active';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error<>'unit cannot suspend while unresolved deployments remain; stand down, cancel or reassign them first'
    THEN RAISE; END IF;
  END;

  v_bp12_handover_document:=jsonb_build_object(
    'handover_ref','BP12-D03-HANDOVER-001',
    'incident_id',v_bp12_incident_id,
    'outgoing_commander_ref','personnel:'||v_candidate1::text,
    'incoming_commander_ref','personnel:'||v_candidate4::text,
    'prepared_by_ref','test:bp12-command-room',
    'authority_ref','test:bp12-incident-command-authority',
    'source_ref','BP05-D03:INCIDENT-HANDOVER',
    'effective_world_tick',0,
    'record_status','PROJECTED_NOT_PERSISTED',
    'read_only',true,
    'assignment_reconciliation',jsonb_build_object(
      'incident_id',v_bp12_incident_id,'handover_ready',true
    ),
    'commander_decisions',jsonb_build_array(),
    'outstanding_actions',jsonb_build_array(),
    'responsibility_transfers',jsonb_build_array(jsonb_build_object(
      'from_ref','personnel:'||v_candidate1::text,
      'to_ref','personnel:'||v_candidate4::text,
      'responsibility_ref','incident-command'
    )),
    'acknowledgements',jsonb_build_array(jsonb_build_object(
      'recipient_ref','personnel:'||v_candidate4::text,
      'acknowledgement','ACCEPTED',
      'handover_ref','BP12-D03-HANDOVER-001'
    )),
    'handover_ready',true
  );
  v_bp12_handover_id:=sw_incident.record_command_handover(
    v_bp12_incident_id,'BP12-D03-HANDOVER-001',
    'personnel:'||v_candidate1::text,'personnel:'||v_candidate4::text,
    'test:bp12-command-room','test:bp12-incident-command-authority',
    'BP05-D03:INCIDENT-HANDOVER',0,v_bp12_handover_document,
    'BP12-D03-HANDOVER-IDEM-001'
  );

  IF v_bp12_handover_id IS NULL
     OR (SELECT count(*) FROM sw_incident.command_handover
         WHERE incident_id=v_bp12_incident_id)<>1 THEN
    RAISE EXCEPTION 'BP12 incident command handover was not persisted in its own ledger';
  END IF;
  SELECT count(*)::integer INTO v_bp08_handover_rows
  FROM sw_police.unit_deployment_command_handover
  WHERE deployment_id=v_bp08_incident_deployment
    AND incident_id=v_bp12_incident_id
    AND handover_ref='BP12-D03-HANDOVER-001'
    AND outgoing_commander_ref='personnel:'||v_candidate1::text
    AND incoming_commander_ref='personnel:'||v_candidate4::text
    AND unit_id='SWPS-UNIT-PATROL'
    AND deployment_status='active' AND assigned_crew_count=4
    AND effective_tick=0;
  IF v_bp08_handover_rows<>1 THEN
    RAISE EXCEPTION 'BP12 command handover must reconcile the active BP08 case-support deployment and assigned crew';
  END IF;

  -- Once BP12 has recorded the handover, the BP08 case-support task can be
  -- stood down through its own lifecycle writer before the acting authority expires.
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_incident_deployment,'active','stood_down',
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Stand down case-support deployment after the BP12 handover is accepted.',
    'BP05-D03:CASE-SUPPORT-STAND-DOWN','BP05-D03:CASE-SUPPORT-STAND-DOWN',0
  );
  IF (SELECT status FROM sw_police.unit_deployment
      WHERE deployment_id=v_bp08_incident_deployment)<>'stood_down'
     OR (SELECT count(*) FROM sw_police.unit_deployment_member
      WHERE deployment_id=v_bp08_incident_deployment AND released_tick=0)<>4 THEN
    RAISE EXCEPTION 'BP08 case-support deployment must release all four crew members after BP12 handover';
  END IF;
  IF (SELECT count(*) FROM sw_police.organisation_command_handover)<>v_bp05_handover_count
     OR (SELECT count(*) FROM sw_police.career_post_appointment)<>v_bp05_post_appointment_count
     OR (SELECT count(*) FROM sw_police.structure_version)<>v_bp05_structure_version_count THEN
    RAISE EXCEPTION 'BP12 incident command handover mutated BP05 permanent organisation, post or structure records';
  END IF;

  IF (SELECT count(*)
      FROM sw_police.organisation_command_handover h
      JOIN sw_runtime.event_work ew ON ew.event_id=h.source_event_id
      WHERE h.handover_ref IN (
        'BP05-ORG-HANDOVER-001','BP05-ORG-HANDOVER-SUBSTANTIVE-001'
      )
        AND ew.handler_key='sw_police.organisation_command_handover_effective'
        AND ew.handler_version=1 AND ew.schema_version=1
        AND ew.due_tick=10 AND ew.created_tick=0
        AND ew.status='pending'
        AND ew.source_division='police_architecture'
        AND ew.visibility_class='command_confidential')<>2 THEN
    RAISE EXCEPTION 'each organisational handover must enqueue one confidential BP35 work item for its effective simulation tick';
  END IF;

  -- The organisational handover writer is a narrow command-role capability;
  -- neither game role receives direct write access to police records.
  IF NOT has_function_privilege(
      'sw_game_command',
      'sw_police.record_organisation_command_handover(text,text,uuid,uuid,text,text,uuid,uuid,text,text,uuid,text,text,text,text,bigint,jsonb,text)',
      'EXECUTE')
     OR has_function_privilege(
      'sw_game_readonly',
      'sw_police.record_organisation_command_handover(text,text,uuid,uuid,text,text,uuid,uuid,text,text,uuid,text,text,text,text,bigint,jsonb,text)',
      'EXECUTE') THEN
    RAISE EXCEPTION 'BP05 handover writer must be executable only by sw_game_command';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.organisation_command_handover','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.organisation_command_handover','UPDATE')
     OR has_table_privilege('sw_game_readonly','sw_police.organisation_command_handover','SELECT') THEN
    RAISE EXCEPTION 'game roles must not receive direct access to the organisational handover ledger';
  END IF;
  IF NOT (
    SELECT p.prosecdef
    FROM pg_proc p
    WHERE p.oid='sw_police.record_organisation_command_handover(text,text,uuid,uuid,text,text,uuid,uuid,text,text,uuid,text,text,text,text,bigint,jsonb,text)'::regprocedure
  ) OR NOT (
    SELECT p.prosecdef
    FROM pg_proc p
    WHERE p.oid='sw_police.enqueue_organisation_command_handover_event()'::regprocedure
  ) THEN
    RAISE EXCEPTION 'BP05 handover writer and BP35 enqueue trigger must execute with controlled definer rights';
  END IF;

END
$bp05$;

-- Exercise the writer through the actual command role. The SECURITY DEFINER
-- function performs the idempotent replay without granting ledger table DML.
SELECT
  command_post_id AS command_post_id,
  handover_ref AS handover_ref,
  outgoing_personnel_id AS outgoing_personnel_id,
  incoming_personnel_id AS incoming_personnel_id,
  outgoing_authority_type AS outgoing_authority_type,
  incoming_authority_type AS incoming_authority_type,
  coalesce(outgoing_position_appointment_id::text,'') AS outgoing_position_appointment_id,
  coalesce(incoming_position_appointment_id::text,'') AS incoming_position_appointment_id,
  outgoing_acting_appointment_id AS outgoing_acting_appointment_id,
  incoming_acting_appointment_id AS incoming_acting_appointment_id,
  authoriser_personnel_id AS authoriser_personnel_id,
  authoriser_post_id AS authoriser_post_id,
  prepared_by_ref AS prepared_by_ref,
  authority_ref AS authority_ref,
  source_ref AS source_ref,
  effective_tick AS effective_tick,
  jsonb_set(handover_document,'{record_status}','"PROJECTED_NOT_PERSISTED"'::jsonb,true)::text AS handover_document,
  idempotency_key AS idempotency_key
FROM sw_police.organisation_command_handover
WHERE handover_ref='BP05-ORG-HANDOVER-001'
\gset h_
SET ROLE sw_game_command;
SELECT sw_police.record_organisation_command_handover(
  :'h_command_post_id',
  :'h_handover_ref',
  :'h_outgoing_personnel_id'::uuid,
  :'h_incoming_personnel_id'::uuid,
  :'h_outgoing_authority_type',
  :'h_incoming_authority_type',
  NULLIF(:'h_outgoing_position_appointment_id','')::uuid,
  NULLIF(:'h_incoming_position_appointment_id','')::uuid,
  :'h_outgoing_acting_appointment_id',
  :'h_incoming_acting_appointment_id',
  :'h_authoriser_personnel_id'::uuid,
  :'h_authoriser_post_id',
  :'h_prepared_by_ref',
  :'h_authority_ref',
  :'h_source_ref',
  :'h_effective_tick'::bigint,
  :'h_handover_document'::jsonb,
  :'h_idempotency_key'
) AS command_role_replay;
RESET ROLE;

-- Row-level BP05 selection-cycle and interview writer acceptance.
-- Reuse the NPC officer fixture above; create a one-tick Chief term for
-- candidate6, reject its renewal at tick 0, then open succession at tick 1.
DO $bp05_selection$
DECLARE
  v_admin uuid:=gen_random_uuid();
  v_incumbent uuid;
  v_candidate uuid:=gen_random_uuid();
  v_career uuid;
  v_candidate_career uuid:=gen_random_uuid();
  v_candidate_person integer;
  v_candidate_supervisor integer;
  v_successor_appointment uuid:=gen_random_uuid();
  v_successor_term uuid:=gen_random_uuid();
  v_renewal_appointment uuid:=gen_random_uuid();
  v_renewal_term uuid:=gen_random_uuid();
  v_event_type smallint;
  v_chief_post text;
  v_appointment uuid:=gen_random_uuid();
  v_term uuid:=gen_random_uuid();
  v_cycle uuid:=gen_random_uuid();
  v_assessment uuid:=gen_random_uuid();
  v_event bigint;
  v_config_id text;
  v_config_version integer;
  v_service_number text;
  v_rank_order integer;
  v_shortlist jsonb;
  v_metrics jsonb:=jsonb_build_object(
    'leadership_and_command',80,
    'operational_performance',82,
    'integrity_and_professional_conduct',78,
    'decision_making',81,
    'staff_development_and_welfare',79,
    'strategic_and_administrative_performance',83
  );
  v_cycle_result uuid;
  v_assessment_result uuid;
  v_rejected boolean;
  v_candidate1_person_id integer;
  v_candidate7_person_id integer;
  v_attachment_home_return uuid:='00000000-0000-4000-8000-000000000811';
  v_attachment_expiry uuid:='00000000-0000-4000-8000-000000000812';
  v_attachment_day_ticks bigint;
  v_attachment_due_tick bigint;
  v_expired_count integer;
  v_director_person_id integer;
  v_traffic_coverage_to_end uuid;
  v_traffic_supervisor_appointment uuid;
  v_traffic_close_event bigint;
  v_dissolution_invariants_failed boolean;
  v_bp08_replay_digest_before text;
  v_bp08_replay_digest_after text;
  v_bp08_geo_area_ref text;
  v_bp08_geo_coverage_v1 uuid:='00000000-0000-4000-8000-000000000872';
  v_bp08_geo_coverage_v2 uuid:='00000000-0000-4000-8000-000000000873';
  v_bp08_geo_deployment uuid:='00000000-0000-4000-8000-000000000874';
  v_bp08_geo_memberships uuid[];
  v_bp08_geo_capabilities text[];
  v_bp08_geo_event bigint;
  v_bp08_separation_person uuid;
  v_candidate6_person_id integer;
  v_bp08_separation_appointment uuid;
  v_bp08_separation_memberships uuid[];
  v_bp08_separation_capabilities text[];
  v_bp08_separation_deployment uuid:='00000000-0000-4000-8000-000000000871';
  v_bp08_separation_event bigint;
  v_bp08_separation_career_event bigint;
  v_bp08_separation_service_event_count integer;
  v_bp08_separation_deployment_event_count integer;
  v_bp08_separation_career_event_count integer;
  v_bp08_geo_event_count integer;
BEGIN
  SELECT person_id INTO STRICT v_candidate1_person_id
  FROM bp05_fixture_officer WHERE role_code='candidate1';
  SELECT person_id INTO STRICT v_candidate7_person_id
  FROM bp05_fixture_officer WHERE role_code='candidate7';
  SELECT person_id INTO STRICT v_candidate6_person_id
  FROM bp05_fixture_officer WHERE role_code='candidate6';
  SELECT person_id INTO STRICT v_director_person_id
  FROM bp05_fixture_person WHERE role_code='director';
  v_attachment_day_ticks:=sw_police.bp08_attachment_ticks_per_day();
  v_attachment_due_tick:=5+v_attachment_day_ticks;
  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES (v_admin,'saltwater-test','bp05-selection-fixture-approver','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES (v_admin,'recruitment_approver',v_admin);

  SELECT personnel_id,career_id INTO STRICT v_incumbent,v_career
  FROM bp05_fixture_officer WHERE role_code='candidate6';
  SELECT person_id INTO STRICT v_candidate_person
  FROM bp05_fixture_person WHERE role_code='director_supervisor';
  SELECT person_id INTO STRICT v_candidate_supervisor
  FROM bp05_fixture_person WHERE role_code='director';

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_candidate_person,
    'BP05-POSITIVE:SUCCESSOR-PERSONNEL',
    jsonb_build_object('standing','established','personnel_category','sworn_officer',
      'authorised_by_principal_id',v_admin),
    'BP05-POSITIVE:SUCCESSOR-PERSONNEL'
  ) RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES (
    v_candidate,v_candidate_person,'BP05-CI-successor','established','active','sworn_officer',
    v_candidate_supervisor,0,'BP05 Chief succession fixture',v_event
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_candidate_person,
    'BP05-POSITIVE:SUCCESSOR-CAREER',jsonb_build_object('fixture',true),
    'BP05-POSITIVE:SUCCESSOR-CAREER'
  ) RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,started_tick,start_event_id
  ) VALUES (
    v_candidate_career,NULL,v_candidate,1,'established','active',0,v_event
  );

  SELECT rank_order INTO STRICT v_rank_order
  FROM sw_police.rank_definition WHERE rank_code='CHIEF_SUPERINTENDENT';
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_candidate_person,
    'BP05-POSITIVE:SUCCESSOR-RANK',jsonb_build_object('rank_code','CHIEF_SUPERINTENDENT'),
    'BP05-POSITIVE:SUCCESSOR-RANK'
  ) RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,effective_to_tick,source_event_id,decision_ref,idempotency_key
  ) VALUES (
    gen_random_uuid(),v_candidate_career,v_candidate,'CHIEF_SUPERINTENDENT','substantive',
    0,NULL,v_event,'BP05 Chief succession fixture','BP05-POSITIVE:SUCCESSOR-RANK'
  );
  SELECT post_id INTO STRICT v_chief_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-CHIEF' AND component_id='SWPS-DIV-EXEC';
  IF NOT EXISTS (SELECT 1 FROM sw_runtime.active_temporal_configuration WHERE singleton=1) THEN
    PERFORM sw_runtime.register_temporal_configuration(
      'bp05-fixture-calendar',1,
      jsonb_build_object(
        'format','saltwater.temporal-configuration',
        'format_version',1,
        'configuration_id','bp05-fixture-calendar',
        'configuration_version',1,
        'epoch_tick',0,
        'ticks_per_day',1440,
        'calendar',jsonb_build_object('kind','disposable-bp05-fixture'),
        'timezone',jsonb_build_object('name','UTC','offset_minutes',0)
      ),
      'system:bp05-fixture','BP05 disposable fixture approval','BP05:FIXTURE:TEMPORAL-CONFIG'
    );
    PERFORM sw_runtime.activate_temporal_configuration(
      'bp05-fixture-calendar',1,0,'BP05:FIXTURE:TEMPORAL-CONFIG-ACTIVATE',
      'system:bp05-fixture','BP05 disposable fixture approval'
    );
  END IF;
  SELECT configuration_id,configuration_version
    INTO STRICT v_config_id,v_config_version
  FROM sw_runtime.active_temporal_configuration WHERE singleton=1;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED'),
    clock_timestamp(),0,'personnel','BP05-POSITIVE:CHIEF-POST',
    jsonb_build_object('personnel_id',v_incumbent,'post_id',v_chief_post,'position_id','SWPS-POS-CHIEF'),
    'BP05-POSITIVE:CHIEF-POST'
  ) RETURNING event_id INTO v_event;

  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,effective_to_tick,source_event_id,
    authority_ref,idempotency_key
  ) VALUES (
    v_appointment,v_career,v_incumbent,v_chief_post,'SWPS-POS-CHIEF',
    'substantive',0,0,v_event,'BP05 disposable Chief term fixture',
    'BP05-POSITIVE:CHIEF-POST'
  );

  INSERT INTO sw_police.chief_term(
    term_id,personnel_id,position_appointment_id,post_id,term_number,
    renewal_of_term_id,starts_at_tick,ends_at_tick_exclusive,
    temporal_configuration_id,temporal_configuration_version,
    source_event_id,source_ref
  ) VALUES (
    v_term,v_incumbent,v_appointment,v_chief_post,1,NULL,0,1,
    v_config_id,v_config_version,v_event,'BP05-POSITIVE:CHIEF-TERM'
  );

  PERFORM sw_police.record_chief_term_event(
    v_term,'renewal_offered',v_incumbent::text,
    'BP05-POSITIVE:CHIEF-OFFER','Fixture Chief renewal offer','BP05-POSITIVE:CHIEF-OFFER'
  );
  PERFORM sw_police.record_chief_term_event(
    v_term,'renewal_rejected',v_incumbent::text,
    'BP05-POSITIVE:CHIEF-REJECT','Fixture Chief renewal rejection','BP05-POSITIVE:CHIEF-REJECT'
  );

  UPDATE sw_runtime.state SET world_tick=1
  WHERE singleton=1 AND world_tick=0 AND state=2;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not move disposable fixture to the vacant Chief term boundary'; END IF;

  v_service_number:='BP05-CI-successor';
  SELECT rank_order INTO STRICT v_rank_order
  FROM sw_police.rank_definition WHERE rank_code='CHIEF_SUPERINTENDENT';

  v_shortlist:=jsonb_build_array(jsonb_build_object(
    'personnel_id',v_candidate::text,
    'service_number',v_service_number,
    'rank_order',v_rank_order,
    'service_year',1
  ));

  v_cycle_result:=sw_police.record_chief_selection_cycle(
    v_cycle,v_term,'highest_rank_below_30_years',NULL,v_shortlist,
    'BP05-POSITIVE:CHIEF-SELECTION-CYCLE'
  );
  IF v_cycle_result<>v_cycle THEN
    RAISE EXCEPTION 'controlled selection-cycle writer returned a different cycle identity';
  END IF;
  IF sw_police.record_chief_selection_cycle(
    v_cycle,v_term,'highest_rank_below_30_years',NULL,v_shortlist,
    'BP05-POSITIVE:CHIEF-SELECTION-CYCLE'
  )<>v_cycle_result THEN
    RAISE EXCEPTION 'selection-cycle idempotent replay did not return the original cycle';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_chief_selection_cycle(
      gen_random_uuid(),v_term,'highest_rank_below_30_years',NULL,v_shortlist,
      'BP05-POSITIVE:CHIEF-SELECTION-CYCLE'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'selection-cycle source-reference conflict was accepted'; END IF;

  v_assessment_result:=sw_police.record_chief_interview_assessment(
    v_assessment,v_cycle,v_candidate,'npc:fixture-interviewer',v_metrics,
    'BP05-POSITIVE:CHIEF-INTERVIEW'
  );
  IF v_assessment_result<>v_assessment THEN
    RAISE EXCEPTION 'controlled interview writer returned a different assessment identity';
  END IF;
  IF sw_police.record_chief_interview_assessment(
    v_assessment,v_cycle,v_candidate,'npc:fixture-interviewer',v_metrics,
    'BP05-POSITIVE:CHIEF-INTERVIEW'
  )<>v_assessment_result THEN
    RAISE EXCEPTION 'interview assessment replay did not return the original assessment';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_chief_interview_assessment(
      gen_random_uuid(),v_cycle,
      (SELECT personnel_id FROM bp05_fixture_officer WHERE role_code='candidate2'),
      'npc:fixture-interviewer',v_metrics,'BP05-POSITIVE:CHIEF-INTERVIEW-OUTSIDER'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'interview assessment for a non-shortlisted officer was accepted'; END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_chief_interview_assessment(
      v_assessment,v_cycle,v_candidate,'npc:fixture-interviewer',
      jsonb_set(v_metrics,'{leadership_and_command}','79'::jsonb,true),
      'BP05-POSITIVE:CHIEF-INTERVIEW'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'assessment replay with changed scores was accepted'; END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_chief_interview_assessment(
      gen_random_uuid(),v_cycle,v_candidate,'npc:fixture-interviewer',
      jsonb_set(v_metrics,'{leadership_and_command}','101'::jsonb,true),
      'BP05-POSITIVE:CHIEF-INTERVIEW-INVALID-SCORE'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'interview assessment score outside 0-100 was accepted'; END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_police.chief_selection_cycle SET shortlist='[]'::jsonb WHERE cycle_id=v_cycle;
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'immutable selection-cycle shortlist was updated'; END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_police.chief_interview_assessment
    SET assessor_ref='npc:changed' WHERE assessment_id=v_assessment;
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'immutable interview assessment was updated'; END IF;

  IF (SELECT count(*) FROM sw_police.chief_selection_cycle WHERE cycle_id=v_cycle)<>1
     OR (SELECT count(*) FROM sw_police.chief_interview_assessment WHERE assessment_id=v_assessment)<>1 THEN
    RAISE EXCEPTION 'positive selection-cycle and interview writer records are missing or duplicated';
  END IF;

  -- The interviewed successor takes the vacant post, then accepts a same-person renewal.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),1,'personnel','BP05-POSITIVE:SUCCESSOR-POST',
    jsonb_build_object('personnel_id',v_candidate,'post_id',v_chief_post,'position_id','SWPS-POS-CHIEF'),
    'BP05-POSITIVE:SUCCESSOR-POST'
  ) RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,effective_to_tick,source_event_id,
    authority_ref,idempotency_key
  ) VALUES (
    v_successor_appointment,v_candidate_career,v_candidate,v_chief_post,'SWPS-POS-CHIEF',
    'substantive',1,1,v_event,'BP05 interviewed successor fixture','BP05-POSITIVE:SUCCESSOR-POST'
  );
  INSERT INTO sw_police.chief_term(
    term_id,personnel_id,position_appointment_id,post_id,term_number,
    renewal_of_term_id,starts_at_tick,ends_at_tick_exclusive,
    temporal_configuration_id,temporal_configuration_version,source_event_id,source_ref
  ) VALUES (
    v_successor_term,v_candidate,v_successor_appointment,v_chief_post,2,NULL,
    1,2,v_config_id,v_config_version,v_event,'BP05-POSITIVE:SUCCESSOR-TERM'
  );

  PERFORM sw_police.record_chief_term_event(
    v_successor_term,'renewal_offered',v_candidate::text,
    'BP05-POSITIVE:SUCCESSOR-OFFER','Fixture successor renewal offer','BP05-POSITIVE:SUCCESSOR-OFFER'
  );
  PERFORM sw_police.record_chief_term_event(
    v_successor_term,'renewal_accepted',v_candidate::text,
    'BP05-POSITIVE:SUCCESSOR-ACCEPT','Fixture successor renewal accepted','BP05-POSITIVE:SUCCESSOR-ACCEPT'
  );

  UPDATE sw_runtime.state SET world_tick=2
  WHERE singleton=1 AND world_tick=1 AND state=2;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not advance fixture to accepted-renewal boundary'; END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),2,'personnel','BP05-POSITIVE:RENEWAL-POST',
    jsonb_build_object('personnel_id',v_candidate,'post_id',v_chief_post,'position_id','SWPS-POS-CHIEF'),
    'BP05-POSITIVE:RENEWAL-POST'
  ) RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,effective_to_tick,source_event_id,
    authority_ref,idempotency_key
  ) VALUES (
    v_renewal_appointment,v_candidate_career,v_candidate,v_chief_post,'SWPS-POS-CHIEF',
    'substantive',2,2,v_event,'BP05 accepted renewal fixture','BP05-POSITIVE:RENEWAL-POST'
  );
  INSERT INTO sw_police.chief_term(
    term_id,personnel_id,position_appointment_id,post_id,term_number,
    renewal_of_term_id,starts_at_tick,ends_at_tick_exclusive,
    temporal_configuration_id,temporal_configuration_version,source_event_id,source_ref
  ) VALUES (
    v_renewal_term,v_candidate,v_renewal_appointment,v_chief_post,3,v_successor_term,
    2,3,v_config_id,v_config_version,v_event,'BP05-POSITIVE:RENEWAL-TERM'
  );

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.chief_term
    WHERE term_id=v_renewal_term AND personnel_id=v_candidate
      AND renewal_of_term_id=v_successor_term AND term_number=3
      AND starts_at_tick=2 AND ends_at_tick_exclusive=3
  ) THEN
    RAISE EXCEPTION 'accepted same-incumbent Chief renewal did not create the linked next term';
  END IF;

  -- The BP05-only architecture workflow has no BP02 identity map; the
  -- integrated PKG-001 run does. Exercise UNIT-028 only with the canonical
  -- BP02 identity map installed.
  IF to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
  -- UNIT-028: run a live beat deployment against BP02 geometry version V1,
    -- revise the effective responsibility to V2, require an automatic pause,
    -- record the new boundary, then resume only after command reapproval.
    SELECT 'bp02:'||bp02_table||':'||bp02_source_id
    INTO STRICT v_bp08_geo_area_ref
    FROM sw_runtime.bp02_identity_map
    WHERE bp02_table='bp02_neighbourhood'
    ORDER BY bp02_source_id OFFSET 1 LIMIT 1;
    SELECT array_agg(m.membership_id ORDER BY m.membership_id)
    INTO STRICT v_bp08_geo_memberships
    FROM sw_police.unit_membership m
    WHERE m.personnel_id IN (
      (SELECT personnel_id FROM bp05_fixture_officer WHERE role_code='candidate3'),
      (SELECT personnel_id FROM bp05_fixture_officer WHERE role_code='candidate4')
    ) AND m.unit_id='SWPS-UNIT-PATROL'
      AND m.membership_type='primary' AND m.actual_end_tick IS NULL;
    IF cardinality(v_bp08_geo_memberships)<>2 THEN
      RAISE EXCEPTION 'UNIT-028 requires two active Patrol primary crew members outside the separate UNIT-034 deployment';
    END IF;
    SELECT capability_codes INTO STRICT v_bp08_geo_capabilities
    FROM sw_police.unit_profile WHERE unit_id='SWPS-UNIT-PATROL';
    SELECT event_id INTO STRICT v_bp08_geo_event
    FROM sw_police.assign_unit_geographic_responsibility(
      v_bp08_geo_coverage_v1,'SWPS-UNIT-PATROL',v_bp08_geo_area_ref,'SW-GEO-V1',
      'primary',5,'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Patrol assumes a second BP02 neighbourhood for live geometry-version acceptance.',
      'BP08:UNIT-028:COVERAGE-V1','BP08:UNIT-028:COVERAGE-V1'
    );
    SELECT event_id INTO STRICT v_bp08_geo_event
    FROM sw_police.propose_unit_deployment_order(
      v_bp08_geo_deployment,'SWPS-UNIT-PATROL','beat',
      'BP08-UNIT-028-LIVE-GEOMETRY',v_bp08_geo_area_ref,
      'Live beat deployment spanning a BP02 boundary-version change.',
      2::smallint,v_bp08_geo_memberships,v_bp08_geo_capabilities,
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      5,20,'BP08:UNIT-028:DEPLOYMENT','BP08:UNIT-028:DEPLOYMENT'
    );
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'proposed','awaiting_approval',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Submit live beat deployment for approval.',
      'BP08:UNIT-028:AWAITING','BP08:UNIT-028:AWAITING',5
    );
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'awaiting_approval','authorised',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Authorise live beat deployment.',
      'BP08:UNIT-028:AUTHORISE','BP08:UNIT-028:AUTHORISE',5
    );
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'authorised','issued',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Issue live beat deployment.',
      'BP08:UNIT-028:ISSUE','BP08:UNIT-028:ISSUE',5
    );
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'issued','acknowledged',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Crew acknowledges live beat deployment.',
      'BP08:UNIT-028:ACK','BP08:UNIT-028:ACK',5
    );
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'acknowledged','mobilising',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Crew mobilises for live beat deployment.',
      'BP08:UNIT-028:MOBILISE','BP08:UNIT-028:MOBILISE',5
    );
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'mobilising','active',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Live beat deployment becomes active.',
      'BP08:UNIT-028:ACTIVE','BP08:UNIT-028:ACTIVE',5
    );
    PERFORM * FROM sw_police.end_unit_geographic_responsibility(
      v_bp08_geo_coverage_v1,'officer-person:'||v_candidate1_person_id::text,
      'BP05:CI:AUTHORITY','BP02 boundary version V1 is superseded by V2.',
      'BP08:UNIT-028:COVERAGE-END-V1','BP08:UNIT-028:COVERAGE-END-V1',9
    );
    IF (SELECT status FROM sw_police.unit_deployment
        WHERE deployment_id=v_bp08_geo_deployment)<>'paused'
       OR NOT EXISTS(SELECT 1 FROM sw_police.unit_deployment_geography_event
        WHERE deployment_id=v_bp08_geo_deployment AND event_kind='invalidated'
          AND boundary_version='SW-GEO-V1') THEN
      RAISE EXCEPTION 'UNIT-028 must pause the live beat and preserve its invalidated V1 boundary';
    END IF;
    PERFORM * FROM sw_police.assign_unit_geographic_responsibility(
      v_bp08_geo_coverage_v2,'SWPS-UNIT-PATROL',v_bp08_geo_area_ref,'SW-GEO-V2',
      'primary',9,'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Patrol reaccepts the same neighbourhood against the revised BP02 geometry boundary.',
      'BP08:UNIT-028:COVERAGE-V2','BP08:UNIT-028:COVERAGE-V2'
    );
    IF NOT EXISTS(SELECT 1 FROM sw_police.unit_deployment_geography_event
        WHERE deployment_id=v_bp08_geo_deployment AND event_kind='boundary_changed'
          AND boundary_version='SW-GEO-V2'
          AND responsibility_id=v_bp08_geo_coverage_v2) THEN
      RAISE EXCEPTION 'UNIT-028 revised BP02 boundary version was not attached to deployment history';
    END IF;
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'paused','active',
      'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
      'Reapprove beat deployment against the revised BP02 geometry boundary.',
      'BP08:UNIT-028:REAPPROVE','BP08:UNIT-028:REAPPROVE',9
    );
    IF NOT EXISTS(SELECT 1 FROM sw_police.unit_deployment_geography_event
        WHERE deployment_id=v_bp08_geo_deployment AND event_kind='reapproved'
          AND boundary_version='SW-GEO-V2'
          AND effective_tick=9)
       OR (SELECT status FROM sw_police.unit_deployment
        WHERE deployment_id=v_bp08_geo_deployment)<>'active'
       OR (SELECT count(*) FROM sw_police.unit_deployment_geography_event
        WHERE deployment_id=v_bp08_geo_deployment)<>4 THEN
      RAISE EXCEPTION 'UNIT-028 must prove V1 binding, invalidation, V2 boundary and command reapproval history';
    END IF;
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'active','stood_down',
      'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
      'Complete live beat geometry-version acceptance after reapproval.',
      'BP08:UNIT-028:STAND-DOWN','BP08:UNIT-028:STAND-DOWN',10
    );
    -- UNIT-040: replay the terminal deployment transition and prove the
    -- deployment event and geography-version ledgers remain unchanged.
    SELECT count(*) INTO v_bp08_geo_event_count
    FROM sw_police.unit_deployment_event WHERE deployment_id=v_bp08_geo_deployment;
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      v_bp08_geo_deployment,'active','stood_down',
      'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
      'Complete live beat geometry-version acceptance after reapproval.',
      'BP08:UNIT-028:STAND-DOWN','BP08:UNIT-028:STAND-DOWN',10
    );
    IF (SELECT count(*) FROM sw_police.unit_deployment_event
        WHERE deployment_id=v_bp08_geo_deployment)<>v_bp08_geo_event_count
       OR (SELECT count(*) FROM sw_police.unit_deployment_geography_event
        WHERE deployment_id=v_bp08_geo_deployment)<>4 THEN
      RAISE EXCEPTION 'UNIT-040 geography/deployment replay must not duplicate lifecycle or boundary history';
    END IF;
  
  
  END IF;



  -- UNIT-034: create a two-person active Patrol deployment while both
  -- NPCs are available. The later BP06 terminal service event must cause BP08
  -- to stand down the now-understrength deployment and release every crew row.
  SELECT personnel_id INTO STRICT v_bp08_separation_person
  FROM bp05_fixture_officer WHERE role_code='candidate2';
  SELECT array_agg(m.membership_id ORDER BY m.membership_id)
  INTO STRICT v_bp08_separation_memberships
  FROM sw_police.unit_membership m
  WHERE m.personnel_id IN (
    v_bp08_separation_person,
    (SELECT personnel_id FROM bp05_fixture_officer WHERE role_code='candidate3')
  ) AND m.unit_id='SWPS-UNIT-PATROL'
    AND m.membership_type='primary' AND m.actual_end_tick IS NULL;
  IF cardinality(v_bp08_separation_memberships)<>2 THEN
    RAISE EXCEPTION 'UNIT-034 requires two active Patrol primary crew members';
  END IF;
  SELECT array_agg(capability_code ORDER BY capability_code)
  INTO STRICT v_bp08_separation_capabilities
  FROM sw_police.unit_capability_qualification_requirement
  WHERE unit_id='SWPS-UNIT-PATROL' AND effective_from_tick<=11
    AND (effective_to_tick IS NULL OR effective_to_tick>=11);
  SELECT event_id INTO STRICT v_bp08_separation_event
  FROM sw_police.propose_unit_deployment_order(
    v_bp08_separation_deployment,'SWPS-UNIT-PATROL','training_exercise',
    'BP08-UNIT-034-SEPARATION',NULL,
    'Two-person Patrol task used to verify safe service-separation drain-down.',
    3::smallint,v_bp08_separation_memberships,v_bp08_separation_capabilities,
    'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    11,20,'BP08:UNIT-034:DEPLOYMENT','BP08:UNIT-034:DEPLOYMENT'
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_separation_deployment,'proposed','awaiting_approval',
    'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    'Submit separation test deployment for approval.',
    'BP08:UNIT-034:AWAITING','BP08:UNIT-034:AWAITING',11
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_separation_deployment,'awaiting_approval','authorised',
    'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    'Authorise separation test deployment.',
    'BP08:UNIT-034:AUTHORISE','BP08:UNIT-034:AUTHORISE',11
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_separation_deployment,'authorised','issued',
    'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    'Issue separation test deployment.',
    'BP08:UNIT-034:ISSUE','BP08:UNIT-034:ISSUE',11
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_separation_deployment,'issued','acknowledged',
    'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    'Crew acknowledges separation test deployment.',
    'BP08:UNIT-034:ACK','BP08:UNIT-034:ACK',11
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_separation_deployment,'acknowledged','mobilising',
    'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    'Crew mobilises for separation test deployment.',
    'BP08:UNIT-034:MOBILISE','BP08:UNIT-034:MOBILISE',11
  );
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
    v_bp08_separation_deployment,'mobilising','active',
    'officer-person:'||v_candidate6_person_id::text,'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-BRANCHHEAD-001',
    'Separation test deployment becomes active.',
    'BP08:UNIT-034:ACTIVE','BP08:UNIT-034:ACTIVE',11
  );
  IF (SELECT status FROM sw_police.unit_deployment
      WHERE deployment_id=v_bp08_separation_deployment)<>'active' THEN
    RAISE EXCEPTION 'UNIT-034 deployment did not reach active state before separation';
  END IF;

  -- Advance only after the BP05 tick-0/1/2 succession assertions are complete.
  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<6 LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1
    WHERE singleton=1 AND state=2 AND player_present=true;
    IF NOT FOUND THEN RAISE EXCEPTION 'could not advance fixture to BP08 attachment return tick'; END IF;
  END LOOP;

  PERFORM * FROM sw_police.end_unit_temporary_attachment(
    v_attachment_home_return,
    'officer-person:'||v_candidate1_person_id::text,'BP05:CI:AUTHORITY',
    'Temporary support has concluded; return officer to home unit',
    'BP08:TEST:ATTACHMENT:RETURN','BP08:TEST:ATTACHMENT:RETURN',6
  );
  IF (SELECT lifecycle_state FROM sw_police.unit_temporary_attachment
      WHERE attachment_id=v_attachment_home_return)<>'ended'
     OR (SELECT actual_end_tick FROM sw_police.unit_temporary_attachment
      WHERE attachment_id=v_attachment_home_return)<>6
     OR (SELECT count(*) FROM sw_police.unit_temporary_attachment_event
      WHERE attachment_id=v_attachment_home_return
        AND event_kind IN ('created','extended','returned'))<>3 THEN
    RAISE EXCEPTION 'temporary attachment return must close the attachment and preserve all three lifecycle events';
  END IF;

  IF sw_police.expire_due_unit_temporary_attachments(6,'BP08:TEST:EARLY-EXPIRY')<>0 THEN
    RAISE EXCEPTION 'attachment expiry processor expired an attachment before its planned BP37 tick';
  END IF;
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.expire_due_unit_temporary_attachments(
      v_attachment_due_tick,'BP08:TEST:FUTURE-EXPIRY'
    );
    RAISE EXCEPTION 'attachment expiry processor accepted a future BP37 tick';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 attachment expiry requires the exact current BP37 simulation tick' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'future attachment expiry was not rejected'; END IF;

  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<v_attachment_due_tick LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1
    WHERE singleton=1 AND state=2 AND player_present=true;
    IF NOT FOUND THEN RAISE EXCEPTION 'could not advance fixture to BP37 attachment expiry boundary'; END IF;
  END LOOP;
  v_expired_count:=sw_police.expire_due_unit_temporary_attachments(
    v_attachment_due_tick,'BP08:TEST:BP37-EXPIRY'
  );
  IF v_expired_count<>1
     OR (SELECT lifecycle_state FROM sw_police.unit_temporary_attachment
      WHERE attachment_id=v_attachment_expiry)<>'expired'
     OR (SELECT actual_end_tick FROM sw_police.unit_temporary_attachment
      WHERE attachment_id=v_attachment_expiry)<>v_attachment_due_tick
     OR (SELECT count(*) FROM sw_police.unit_temporary_attachment_event
      WHERE attachment_id=v_attachment_expiry AND event_kind IN ('created','expired'))<>2 THEN
    RAISE EXCEPTION 'BP37 attachment expiry must close only the due attachment and append its expiry event';
  END IF;
  IF sw_police.expire_due_unit_temporary_attachments(
    v_attachment_due_tick,'BP08:TEST:BP37-EXPIRY-REPLAY'
  )<>0 THEN
    RAISE EXCEPTION 'BP37 attachment expiry replay processed the same attachment twice';
  END IF;
  -- The BP05-only acceptance job does not install BP07 career closure.
  -- The integrated PKG-001 job installs both owners and exercises this path.
  IF to_regprocedure('sw_police.close_npc_career_on_terminal_service(uuid,text,text,text,text)') IS NOT NULL
     AND EXISTS(SELECT 1 FROM pg_trigger
       WHERE tgname='bp08_terminal_service_deployment_reconciliation' AND NOT tgisinternal) THEN
    -- Complete UNIT-034 after the clock reaches the active deployment's
    -- later effective tick. BP06 service history remains authoritative; BP07
    -- closes the NPC career, while the BP08 trigger drains the active crew.
    SELECT appointment_id INTO STRICT v_bp08_separation_appointment
    FROM sw_police.personnel_service_engagement
    WHERE personnel_id=v_bp08_separation_person AND is_primary AND service_state='active';
    PERFORM sw_police.transition_personnel_service_engagement(
      v_bp08_separation_appointment,'separated','BP08:UNIT-034:SERVICE-SEPARATED',
      'simulation:personnel-separation','NPC separation during an active BP08 deployment'
    );
    v_bp08_separation_career_event:=sw_police.close_npc_career_on_terminal_service(
      v_bp08_separation_appointment,'system:bp08-acceptance','BP07:TERMINAL-SERVICE',
      'Close NPC career after authoritative separation during active deployment',
      'BP08:UNIT-034:CAREER-CLOSE'
    );
    IF (SELECT status FROM sw_police.unit_deployment
        WHERE deployment_id=v_bp08_separation_deployment)<>'stood_down'
       OR (SELECT actual_end_tick FROM sw_police.unit_deployment
        WHERE deployment_id=v_bp08_separation_deployment)<>v_attachment_due_tick
       OR (SELECT count(*) FROM sw_police.unit_deployment_member
        WHERE deployment_id=v_bp08_separation_deployment
          AND released_tick=v_attachment_due_tick)<>2
       OR NOT EXISTS(SELECT 1 FROM sw_police.unit_deployment_event
        WHERE deployment_id=v_bp08_separation_deployment
          AND event_kind='stood_down' AND resulting_status='stood_down'
          AND effective_tick=v_attachment_due_tick
          AND actor_ref='system:bp07-service-closure')
       OR (SELECT career_status FROM sw_police.career_episode
        WHERE personnel_id=v_bp08_separation_person AND player_id IS NULL
        ORDER BY started_tick DESC LIMIT 1)<>'ended'
       OR v_bp08_separation_career_event IS NULL THEN
      RAISE EXCEPTION 'UNIT-034 terminal service must close the NPC career and stand down/release an understrength active BP08 deployment';
    END IF;
    IF sw_police.close_npc_career_on_terminal_service(
      v_bp08_separation_appointment,'system:bp08-acceptance','BP07:TERMINAL-SERVICE',
      'Close NPC career after authoritative separation during active deployment',
      'BP08:UNIT-034:CAREER-CLOSE'
    )<>v_bp08_separation_career_event THEN
      RAISE EXCEPTION 'UNIT-034 career closure replay must return the original event';
    END IF;
    -- UNIT-040: replay BP06 service separation and BP07 career closure,
    -- then verify BP06, BP07 and BP08 ledgers have identical cardinalities.
    SELECT count(*) INTO v_bp08_separation_service_event_count
    FROM sw_police.personnel_service_event
    WHERE personnel_id=v_bp08_separation_person;
    SELECT count(*) INTO v_bp08_separation_deployment_event_count
    FROM sw_police.unit_deployment_event
    WHERE deployment_id=v_bp08_separation_deployment;
    SELECT count(*) INTO v_bp08_separation_career_event_count
    FROM sw_police.career_event
    WHERE personnel_id=v_bp08_separation_person;
    PERFORM sw_police.transition_personnel_service_engagement(
      v_bp08_separation_appointment,'separated','BP08:UNIT-034:SERVICE-SEPARATED',
      'simulation:personnel-separation','NPC separation during an active BP08 deployment'
    );
    PERFORM sw_police.close_npc_career_on_terminal_service(
      v_bp08_separation_appointment,'system:bp08-acceptance','BP07:TERMINAL-SERVICE',
      'Close NPC career after authoritative separation during active deployment',
      'BP08:UNIT-034:CAREER-CLOSE'
    );
    IF (SELECT count(*) FROM sw_police.personnel_service_event
        WHERE personnel_id=v_bp08_separation_person)<>v_bp08_separation_service_event_count
       OR (SELECT count(*) FROM sw_police.career_event
        WHERE personnel_id=v_bp08_separation_person)<>v_bp08_separation_career_event_count
       OR (SELECT count(*) FROM sw_police.unit_deployment_event
        WHERE deployment_id=v_bp08_separation_deployment)<>v_bp08_separation_deployment_event_count
       OR (SELECT status FROM sw_police.unit_deployment
        WHERE deployment_id=v_bp08_separation_deployment)<>'stood_down' THEN
      RAISE EXCEPTION 'UNIT-040 cross-ledger BP06/BP07/BP08 replay must not duplicate events or reopen deployment';
    END IF;
  
  
  
  END IF;

  -- Exercise the live operational-status writer and its exact idempotent replay.
  PERFORM * FROM sw_police.set_unit_operational_status(
    'SWPS-UNIT-TRAFFIC','unavailable',
    'officer-person:'||v_candidate7_person_id::text,
    'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
    'Traffic unit temporarily unavailable during the lifecycle test',
    NULL,'BP08:TEST:TRAFFIC-STATUS','BP08:TEST:TRAFFIC-STATUS',
    v_attachment_due_tick
  );
  PERFORM * FROM sw_police.set_unit_operational_status(
    'SWPS-UNIT-TRAFFIC','unavailable',
    'officer-person:'||v_candidate7_person_id::text,
    'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
    'Traffic unit temporarily unavailable during the lifecycle test',
    NULL,'BP08:TEST:TRAFFIC-STATUS','BP08:TEST:TRAFFIC-STATUS',
    v_attachment_due_tick
  );
  IF (SELECT count(*) FROM sw_police.unit_status_event
      WHERE unit_id='SWPS-UNIT-TRAFFIC' AND status='unavailable'
        AND source_ref='BP08:TEST:TRAFFIC-STATUS')<>1 THEN
    RAISE EXCEPTION 'unit operational status idempotent replay must append exactly one status event';
  END IF;

  -- UNIT-033: suspend Traffic after all temporary work is resolved, then prove
  -- a correctly identified unit commander still cannot create new tasking.
  PERFORM * FROM sw_police.change_unit_lifecycle_state(
    'SWPS-UNIT-TRAFFIC','suspended',
    'officer-person:'||v_candidate7_person_id::text,
    'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
    'Traffic unit suspended for the lifecycle acceptance boundary',
    'BP08:TEST:TRAFFIC-SUSPENSION','BP08:TEST:TRAFFIC-SUSPENSION',
    v_attachment_due_tick
  );
  IF (SELECT lifecycle_state FROM sw_police.unit_profile
      WHERE unit_id='SWPS-UNIT-TRAFFIC')<>'suspended'
     OR NOT EXISTS(SELECT 1 FROM sw_police.unit_lifecycle_event
      WHERE unit_id='SWPS-UNIT-TRAFFIC'
        AND resulting_state='suspended'
        AND effective_tick=v_attachment_due_tick) THEN
    RAISE EXCEPTION 'BP08 unit suspension did not persist its effective lifecycle event';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.propose_unit_deployment_order(
      gen_random_uuid(),'SWPS-UNIT-TRAFFIC','beat','BP08-SUSPENDED-UNIT-TASKING',
      NULL,'Suspended-unit tasking must fail closed',3::smallint,
      ARRAY[gen_random_uuid()]::uuid[],ARRAY['traffic']::text[],
      'officer-person:'||v_candidate7_person_id::text,
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
      v_attachment_due_tick,v_attachment_due_tick+60,
      'BP08:TEST:SUSPENDED-UNIT-TASKING',
      'BP08:TEST:SUSPENDED-UNIT-TASKING'
    );
    RAISE EXCEPTION 'deployment order was accepted for a suspended unit';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'unit is not active' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment
       WHERE idempotency_key='BP08:TEST:SUSPENDED-UNIT-TASKING')
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment_event
       WHERE source_ref='BP08:TEST:SUSPENDED-UNIT-TASKING')
     OR EXISTS(SELECT 1 FROM sw_police.unit_deployment_member
       WHERE deployment_id IN (SELECT deployment_id FROM sw_police.unit_deployment
         WHERE idempotency_key='BP08:TEST:SUSPENDED-UNIT-TASKING')) THEN
    RAISE EXCEPTION 'suspended-unit tasking rejection left a deployment, event or crew record';
  END IF;

  -- UNIT-039: a closed-state request must fail while authorised posts remain
  -- occupied; rejection must not change the suspended unit or append history.
  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.change_unit_lifecycle_state(
      'SWPS-UNIT-TRAFFIC','closed',
      'officer-person:'||v_candidate7_person_id::text,
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
      'Attempt dissolution while authorised Traffic posts remain filled',
      'BP08:TEST:TRAFFIC-CLOSE-BLOCKED','BP08:TEST:TRAFFIC-CLOSE-BLOCKED',
      v_attachment_due_tick
    );
    RAISE EXCEPTION 'unit dissolution was accepted while authorised posts remained occupied';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'unit cannot close while deployments, attachments, geographic coverage, filled posts or authorised rosters remain'
    THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR (SELECT lifecycle_state FROM sw_police.unit_profile WHERE unit_id='SWPS-UNIT-TRAFFIC')<>'suspended'
     OR EXISTS(SELECT 1 FROM sw_police.unit_lifecycle_event
       WHERE unit_id='SWPS-UNIT-TRAFFIC' AND resulting_state='closed'
         AND source_ref='BP08:TEST:TRAFFIC-CLOSE-BLOCKED') THEN
    RAISE EXCEPTION 'blocked unit dissolution must preserve suspended state and append no closure event';
  END IF;

  -- The full PKG-001 chain includes BP07 post-vacating and BP08 parent
  -- command closure. Skip this integrated positive path in narrower BP05-only
  -- runs that do not install those owning interfaces.
  IF to_regprocedure('sw_police.vacate_npc_authorised_post(uuid,bigint,text,text,text,text,text)') IS NOT NULL
     AND to_regprocedure('sw_police.bp08_parent_command_authority_matches_unit(text,text,text,bigint)') IS NOT NULL
     AND to_regclass('sw_runtime.bp02_identity_map') IS NOT NULL THEN
    -- UNIT-039: clear the remaining operational dependencies, vacate the
    -- incumbent command post through BP07, then let the parent division
    -- commander authorise the final dissolution.
    SELECT responsibility_id INTO STRICT v_traffic_coverage_to_end
    FROM sw_police.unit_geographic_responsibility
    WHERE unit_id='SWPS-UNIT-TRAFFIC' AND lifecycle_state='active';
    PERFORM * FROM sw_police.end_unit_geographic_responsibility(
      v_traffic_coverage_to_end,
      'officer-person:'||v_candidate7_person_id::text,
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
      'Clear Traffic primary geographic responsibility before dissolution.',
      'BP08:UNIT-039:COVERAGE-END','BP08:UNIT-039:COVERAGE-END',
      v_attachment_due_tick
    );
    SELECT position_appointment_id INTO STRICT v_traffic_supervisor_appointment
    FROM bp05_fixture_officer WHERE role_code='candidate7';
    PERFORM sw_police.vacate_npc_authorised_post(
      v_traffic_supervisor_appointment,v_attachment_due_tick+1,
      'officer-person:'||v_candidate7_person_id::text,
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-001',
      'Vacate the incumbent Traffic command post as the final dissolution prerequisite.',
      'BP08:UNIT-039:COMMAND-POST-VACATED','BP08:UNIT-039:COMMAND-POST-VACATED'
    );
    SELECT event_id INTO STRICT v_traffic_close_event
    FROM sw_police.change_unit_lifecycle_state(
      'SWPS-UNIT-TRAFFIC','closed',
      'officer-person:'||v_director_person_id::text,
      'SWPS-POST-SWPS-DIV-UNIFORM-SWPS-POS-DIVDIRECTOR-001',
      'Dissolve Traffic after all deployments, attachments, geographic responsibilities, rosters and filled posts are cleared.',
      'BP08:UNIT-039:CLOSE','BP08:UNIT-039:CLOSE',
      v_attachment_due_tick+1
    );
    SELECT
      (SELECT lifecycle_state FROM sw_police.unit_profile
        WHERE unit_id='SWPS-UNIT-TRAFFIC')<>'closed'
      OR NOT EXISTS(SELECT 1 FROM sw_police.unit_lifecycle_event
        WHERE unit_id='SWPS-UNIT-TRAFFIC' AND resulting_state='closed'
          AND source_event_id=v_traffic_close_event
          AND effective_tick=v_attachment_due_tick+1)
      OR EXISTS(SELECT 1 FROM sw_police.authorised_post ap
        WHERE sw_police.authorised_post_component_owner_at(ap.post_id,v_attachment_due_tick+1)='SWPS-UNIT-TRAFFIC'
          AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,v_attachment_due_tick+1,NULL)='filled')
      OR EXISTS(SELECT 1 FROM sw_police.unit_geographic_responsibility
        WHERE unit_id='SWPS-UNIT-TRAFFIC' AND lifecycle_state='active')
      OR EXISTS(SELECT 1 FROM sw_police.unit_temporary_attachment
        WHERE (home_unit_id='SWPS-UNIT-TRAFFIC' OR host_unit_id='SWPS-UNIT-TRAFFIC')
          AND lifecycle_state IN ('active','suspended'))
      OR EXISTS(SELECT 1 FROM sw_police.unit_deployment
        WHERE unit_id='SWPS-UNIT-TRAFFIC'
          AND status IN ('proposed','awaiting_approval','authorised','issued','acknowledged','mobilising','active','paused'))
      OR EXISTS(SELECT 1 FROM sw_police.duty_roster_plan
        WHERE unit_id='SWPS-UNIT-TRAFFIC' AND lifecycle_state IN ('authorised','published'))
    INTO v_dissolution_invariants_failed;
    IF v_dissolution_invariants_failed THEN
      RAISE EXCEPTION 'UNIT-039 successful dissolution must leave no active dependencies or filled posts';
    END IF;
  -- UNIT-040: the canonical membership, deployment, geography, attachment,
  -- resource and readiness projections must reproduce the same snapshot when
  -- read again from their authoritative records/events at the same sim tick.
  IF to_regclass('sw_police.unit_resource_readiness') IS NOT NULL
     AND to_regclass('sw_police.unit_deployment_geography_event') IS NOT NULL THEN
    SELECT md5(jsonb_build_object(
      'membership',coalesce((SELECT jsonb_agg(to_jsonb(m) ORDER BY m.membership_id)
        FROM sw_police.unit_membership m), '[]'::jsonb),
      'deployment',coalesce((SELECT jsonb_agg(to_jsonb(d) ORDER BY d.deployment_id)
        FROM sw_police.unit_deployment d), '[]'::jsonb),
      'deployment_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.deployment_event_id)
        FROM sw_police.unit_deployment_event e), '[]'::jsonb),
      'deployment_geography',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.deployment_geography_event_id)
        FROM sw_police.unit_deployment_geography_event e), '[]'::jsonb),
      'geographic_responsibility',coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.responsibility_id)
        FROM sw_police.unit_geographic_responsibility g), '[]'::jsonb),
      'geographic_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.geographic_event_id)
        FROM sw_police.unit_geographic_responsibility_event e), '[]'::jsonb),
      'attachments',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.attachment_id)
        FROM sw_police.unit_temporary_attachment a), '[]'::jsonb),
      'attachment_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.attachment_event_id)
        FROM sw_police.unit_temporary_attachment_event e), '[]'::jsonb),
      'status_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.status_event_id)
        FROM sw_police.unit_status_event e), '[]'::jsonb),
      'lifecycle_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.lifecycle_event_id)
        FROM sw_police.unit_lifecycle_event e), '[]'::jsonb),
      'resource_assets',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.asset_id)
        FROM sw_police.resource_asset a), '[]'::jsonb),
      'resource_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.resource_asset_event_id)
        FROM sw_police.resource_asset_event e), '[]'::jsonb),
      'unit_readiness',coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.unit_id)
        FROM sw_police.unit_readiness r), '[]'::jsonb),
      'resource_readiness',coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.unit_id)
        FROM sw_police.unit_resource_readiness r), '[]'::jsonb)
    )::text) INTO v_bp08_replay_digest_before;

    SELECT md5(jsonb_build_object(
      'membership',coalesce((SELECT jsonb_agg(to_jsonb(m) ORDER BY m.membership_id)
        FROM sw_police.unit_membership m), '[]'::jsonb),
      'deployment',coalesce((SELECT jsonb_agg(to_jsonb(d) ORDER BY d.deployment_id)
        FROM sw_police.unit_deployment d), '[]'::jsonb),
      'deployment_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.deployment_event_id)
        FROM sw_police.unit_deployment_event e), '[]'::jsonb),
      'deployment_geography',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.deployment_geography_event_id)
        FROM sw_police.unit_deployment_geography_event e), '[]'::jsonb),
      'geographic_responsibility',coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.responsibility_id)
        FROM sw_police.unit_geographic_responsibility g), '[]'::jsonb),
      'geographic_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.geographic_event_id)
        FROM sw_police.unit_geographic_responsibility_event e), '[]'::jsonb),
      'attachments',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.attachment_id)
        FROM sw_police.unit_temporary_attachment a), '[]'::jsonb),
      'attachment_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.attachment_event_id)
        FROM sw_police.unit_temporary_attachment_event e), '[]'::jsonb),
      'status_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.status_event_id)
        FROM sw_police.unit_status_event e), '[]'::jsonb),
      'lifecycle_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.lifecycle_event_id)
        FROM sw_police.unit_lifecycle_event e), '[]'::jsonb),
      'resource_assets',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.asset_id)
        FROM sw_police.resource_asset a), '[]'::jsonb),
      'resource_events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.resource_asset_event_id)
        FROM sw_police.resource_asset_event e), '[]'::jsonb),
      'unit_readiness',coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.unit_id)
        FROM sw_police.unit_readiness r), '[]'::jsonb),
      'resource_readiness',coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.unit_id)
        FROM sw_police.unit_resource_readiness r), '[]'::jsonb)
    )::text) INTO v_bp08_replay_digest_after;

    IF v_bp08_replay_digest_before IS DISTINCT FROM v_bp08_replay_digest_after THEN
      RAISE EXCEPTION 'UNIT-040 canonical cross-ledger membership, deployment, geography, resource and readiness replay is not deterministic';
    END IF;
  END IF;

  END IF;

END
$bp05_selection$;

ROLLBACK;
SELECT 'BP05 succession, acting command, handover, selection-cycle and interview writer acceptance passed' AS result;
