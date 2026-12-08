\set ON_ERROR_STOP on

-- Runtime handover fixture consumed by the authenticated BP05 Python E2E.
CREATE SCHEMA IF NOT EXISTS sw_test;
CREATE TABLE IF NOT EXISTS sw_test.bp07_chief_retirement_successor_fixture (
  fixture_id text PRIMARY KEY,
  target_tick bigint NOT NULL,
  outgoing_term_id uuid NOT NULL,
  cycle_id uuid NOT NULL,
  successor_personnel_id uuid NOT NULL
);
TRUNCATE sw_test.bp07_chief_retirement_successor_fixture;

-- Full positive-path BP06/BP07 retirement exercise in disposable PostgreSQL.
-- All identities and the 35-tick calendar below are synthetic test fixtures.
DO $test$
DECLARE
  v_person_id integer;
  v_supervisor_id integer;
  v_personnel_id uuid := '70000000-0000-4000-8000-000000000007';
  v_career_id uuid := '71000000-0000-4000-8000-000000000007';
  v_appointment_id uuid;
  v_post_id text := 'TEST-POST-BP07';
  v_position_id text := 'TEST-POSITION-BP07';
  v_component_id text := 'TEST-COMPONENT-BP07';
  v_config_id text := 'bp07-retirement-fixture';
  v_config_version integer := 1;
  v_config_payload jsonb;
  v_config_hash text;
  v_event_type smallint;
  v_event_id bigint;
  v_retirement_event bigint;
  v_repeat_event bigint;
  v_tick integer;
  v_count integer;
  v_birth_claim bigint;
  v_age_years integer;
  v_age_only_rejected boolean;
  v_chief_person_id integer;
  v_chief_personnel_id uuid := '70000000-0000-4000-8000-000000000008';
  v_chief_career_id uuid := '71000000-0000-4000-8000-000000000008';
  v_chief_appointment_id uuid;
  v_chief_retirement_event bigint;
  v_chief_term_id uuid := '74000000-0000-4000-8000-000000000008';
  v_chief_offer_event bigint;
  v_chief_schedule_id bigint;
  v_chief_schedule_repeat_id bigint;
  v_chief_accept_event bigint;
  v_chief_repeat_event bigint;
  v_chief_player_principal uuid := '75000000-0000-4000-8000-000000000008';
  v_other_player_principal uuid := '75000000-0000-4000-8000-000000000009';
  v_chief_player_profile uuid := '76000000-0000-4000-8000-000000000008';
  v_chief_post_id text := 'SWPS-POST-SWPS-DIV-EXEC-SWPS-POS-CHIEF-001';
  v_credit_decision_id uuid := '73000000-0000-4000-8000-000000000001';
  v_exclude_decision_id uuid := '73000000-0000-4000-8000-000000000002';
  v_reverse_decision_id uuid := '73000000-0000-4000-8000-000000000003';
  v_unresolved_decision_id uuid := '73000000-0000-4000-8000-000000000004';
  v_recorded_decision_id uuid;
  v_conflict_count integer;
  v_successor_person_id integer;
  v_successor_personnel_id uuid := '77000000-0000-4000-8000-000000000009';
  v_successor_career_id uuid := '78000000-0000-4000-8000-000000000009';
  v_successor_cycle_id uuid := '79000000-0000-4000-8000-000000000009';
  v_successor_assessment_id uuid := '73000000-0000-4000-8000-000000000005';
  v_successor_rank_order integer;
  v_successor_shortlist jsonb;
  v_successor_metrics jsonb := jsonb_build_object(
    'leadership_and_command',86,
    'operational_performance',84,
    'integrity_and_professional_conduct',80,
    'decision_making',87,
    'staff_development_and_welfare',82,
    'strategic_and_administrative_performance',85
  );
BEGIN
  IF to_regprocedure('sw_police.retire_career_at_tick(uuid,bigint,text,integer,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP07 retirement writer is missing';
  END IF;
  IF to_regprocedure('sw_police.record_service_credit_decision(uuid,uuid,uuid,uuid,text,bigint,bigint,bigint,uuid,text,text,text,text,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP07 structured service-credit decision writer is missing';
  END IF;

  INSERT INTO sw_core.event_type(event_code,description) VALUES
    ('BP07_FIXTURE_CREATED','Disposable BP07 integration fixture event'),
    ('CAREER_EPISODE_OPENED','Career episode opened'),
    ('CAREER_POST_APPOINTED','Career post appointment recorded')
  ON CONFLICT(event_code) DO NOTHING;

  -- Put the disposable runtime into the normal running/player-present state.
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
  UPDATE sw_runtime.state SET player_present=true WHERE singleton=1;
  UPDATE sw_runtime.state SET state=2 WHERE singleton=1;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='BP07_FIXTURE_CREATED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person','bp07-fixture:supervisor',
    jsonb_build_object('fixture',true),'bp07-fixture:supervisor'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('Fixture','Supervisor',0,'bp07-fixture:supervisor',v_event_id)
  RETURNING person_id INTO v_supervisor_id;

  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_supervisor_id,1,0,0,v_event_id,false,false,false);

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person','bp07-fixture:officer',
    jsonb_build_object('fixture',true),'bp07-fixture:officer'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('Fixture','Retiring Officer',0,'bp07-fixture:officer',v_event_id)
  RETURNING person_id INTO v_person_id;

  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_id,1,0,0,v_event_id,false,false,false);

  v_birth_claim:=sw_people.record_person_attribute_claim(
    v_person_id,'birth_date','"2000-01-01"'::jsonb,'confirmed',1.0,0,
    v_event_id,NULL,'BP07:FIXTURE:BIRTH-DATE-AGE-ONLY','npc:director',
    'Synthetic birth date proves age 35 is not a service-retirement threshold'
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_person_id,'bp07-fixture:appointment',
    jsonb_build_object('fixture',true),'bp07-fixture:appointment'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES (
    v_personnel_id,v_person_id,'SW-TEST-0007','established','active',
    v_supervisor_id,0,'BP07 disposable fixture',v_event_id
  );

  SELECT appointment_id INTO STRICT v_appointment_id
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=v_personnel_id AND is_primary;

  -- Open a synthetic NPC career; no player profile is involved.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_person_id,'bp07-fixture:career-open',
    jsonb_build_object('fixture',true),'bp07-fixture:career-open'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,
    started_tick,start_event_id
  ) VALUES (
    v_career_id,NULL,v_personnel_id,1,'established','active',0,v_event_id
  );

  -- The sworn fixture must have a substantive rank effective when appointed.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_person_id,'bp07-fixture:rank',
    jsonb_build_object('fixture',true,'rank_code','CONSTABLE'),
    'bp07-fixture:rank'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,source_event_id,decision_ref,idempotency_key
  ) VALUES (
    gen_random_uuid(),v_career_id,v_personnel_id,'CONSTABLE','substantive',
    0,v_event_id,'BP07 disposable retirement fixture rank','bp07-fixture:rank'
  );

  INSERT INTO sw_police.organisation_component(
    component_id,component_code,component_type,created_tick,source_ref
  ) VALUES(v_component_id,'TEST-BP07-COMPONENT','unit',0,'bp07-fixture');

  INSERT INTO sw_police.unit_profile(
    unit_id,unit_type_code,functional_domain,mandate,prohibited_functions,
    dispatchable,minimum_crew_size,target_crew_size,maximum_crew_size,
    capability_codes,geographic_scope,lifecycle_state,source_ref
  ) VALUES(
    v_component_id,'fixture_unit','frontline','Disposable retirement fixture unit',
    'No operational authority; test fixture only',false,1,1,1,
    ARRAY['fixture'],'SALTWATER_CITY_STATE','active','bp07-fixture'
  );

  INSERT INTO sw_police.position_definition(
    position_id,position_code,component_id,position_title,position_type,
    purpose,command_scope,minimum_rank_order,maximum_rank_order,source_ref
  ) VALUES(
    v_position_id,'TEST-BP07-POSITION',v_component_id,'Fixture Officer','sworn',
    'Disposable retirement test position','fixture',1,9,'bp07-fixture'
  );

  INSERT INTO sw_police.authorised_post(
    post_id,post_code,position_id,component_id,slot_no,post_status,authorised_tick,source_ref
  ) VALUES(
    v_post_id,'TEST-BP07-POST',v_position_id,v_component_id,1,'vacant',0,'bp07-fixture'
  );

  -- The fail-closed BP08 qualification-policy gate requires every fixture
  -- position to declare its policy explicitly. This synthetic retirement
  -- position requires no additional BP32 award.
  INSERT INTO sw_police.position_qualification_policy(
    position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
  ) VALUES
  (
    v_position_id,'not_required',0,'BP07:DISPOSABLE-RETIREMENT-FIXTURE',
    'BP07:TEST:RETIREMENT:QUALIFICATION-POLICY',
    'Disposable retirement fixture position; no additional qualification policy is required.'
  ),
  (
    'SWPS-POS-CHIEF','not_required',0,'BP07:DISPOSABLE-RETIREMENT-FIXTURE',
    'BP07:TEST:CHIEF:QUALIFICATION-POLICY',
    'Disposable Chief succession fixture; rank and appointment eligibility are governed by BP05/BP07, not an additional BP32 qualification.'
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_person_id,'bp07-fixture:post-appointment',
    jsonb_build_object('fixture',true),'bp07-fixture:post-appointment'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,source_event_id,authority_ref,idempotency_key
  ) VALUES (
    '72000000-0000-4000-8000-000000000007',v_career_id,v_personnel_id,
    v_post_id,v_position_id,'substantive',0,v_event_id,'fixture authority',
    'bp07-fixture:post-appointment'
  );

  IF (SELECT post_status FROM sw_police.authorised_post WHERE post_id=v_post_id)<>'filled' THEN
    RAISE EXCEPTION 'fixture post was not filled by its appointment trigger';
  END IF;

  -- Synthetic test-only calendar using the canonical BP37 payload contract.
  -- One one-day year makes tick 35 the exact 35-year anniversary without
  -- inventing a Saltwater civil calendar or using an incomplete legacy payload.
  v_config_payload:=jsonb_build_object(
    'format','saltwater.temporal-configuration',
    'format_version',1,
    'configuration_id',v_config_id,
    'configuration_version',v_config_version,
    'epoch_tick',0,
    'ticks_per_day',1,
    'calendar',jsonb_build_object(
      'calendar_id','bp07-fixture-calendar',
      'version',1,
      'epoch_year',2035,
      'month_cycle',jsonb_build_array(jsonb_build_array(1)),
      'weekday_names',jsonb_build_array(),
      'weekday_epoch_index',NULL
    ),
    'timezone',jsonb_build_object(
      'timezone_id','fixture/UTC',
      'version',1,
      'initial_offset_ticks',0,
      'transitions',jsonb_build_array()
    )
  );

  v_config_hash:=sw_runtime.register_temporal_configuration(
    v_config_id,v_config_version,v_config_payload,
    'test:bp07','test-only','bp07-fixture:temporal-config'
  );

  PERFORM sw_runtime.activate_temporal_configuration(
    v_config_id,v_config_version,0,'bp07-fixture:activate',
    'test:bp07','test-only'
  );

  -- CAREER-020: the synthetic calendar starts in 2035 and the
  -- officer's confirmed birth date is 2000-01-01, so the officer is age 35
  -- at tick 0 but has zero years of police service.
  SELECT 2035-EXTRACT(YEAR FROM (attribute_value #>> '{}')::date)::integer
  INTO STRICT v_age_years
  FROM sw_people.person_attribute_claim
  WHERE person_id=v_person_id AND attribute_code='birth_date'
    AND claim_status='confirmed' AND effective_tick<=0
  ORDER BY effective_tick DESC,claim_id DESC LIMIT 1;
  IF v_birth_claim IS NULL OR v_age_years<>35 THEN
    RAISE EXCEPTION 'CAREER-020 age-only fixture did not resolve to age 35';
  END IF;
  v_age_only_rejected:=false;
  BEGIN
    PERFORM sw_police.retire_career_at_tick(
      v_personnel_id,35,v_config_id,v_config_version,
      'bp07-fixture:age-only-retirement','Age 35 alone must not trigger mandatory retirement; BP37 resolves the 35th service anniversary to tick 35'
    );
    RAISE EXCEPTION 'CAREER-020 retired an officer aged 35 with less than 35 years of service';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='CAREER-020 retired an officer aged 35 with less than 35 years of service' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%35-year anniversary tick%' THEN RAISE; END IF;
    v_age_only_rejected:=true;
  END;
  IF NOT v_age_only_rejected
     OR (SELECT service_state FROM sw_police.personnel_service_engagement
         WHERE personnel_id=v_personnel_id AND is_primary)<>'active'
     OR (SELECT career_status FROM sw_police.career_episode WHERE career_id=v_career_id)<>'active'
     OR EXISTS (SELECT 1 FROM sw_core.simulation_event
                WHERE source_ref='bp07-fixture:age-only-retirement') THEN
    RAISE EXCEPTION 'CAREER-020 age-only retirement attempt changed service, career or event history';
  END IF;

  -- In this synthetic calendar, tick 35 is the 35-year anniversary.
  -- The Police Chief is not exempt: exercise the same writer against the canonical Chief post.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='BP07_FIXTURE_CREATED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person','bp07-fixture:chief-person',
    jsonb_build_object('fixture',true,'role','Police Chief'),'bp07-fixture:chief-person'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('Fixture','Chief',0,'bp07-fixture:chief-person',v_event_id)
  RETURNING person_id INTO v_chief_person_id;

  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_chief_person_id,1,0,0,v_event_id,false,false,false);

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_chief_person_id,'bp07-fixture:chief-appointment',
    jsonb_build_object('fixture',true,'role','Police Chief'),'bp07-fixture:chief-appointment'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES (
    v_chief_personnel_id,v_chief_person_id,'SW-TEST-CHIEF','established','active',
    v_supervisor_id,0,'BP07 Chief retirement fixture',v_event_id
  );

  SELECT appointment_id INTO STRICT v_chief_appointment_id
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=v_chief_personnel_id AND is_primary;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_chief_person_id,'bp07-fixture:chief-career-open',
    jsonb_build_object('fixture',true,'role','Police Chief'),'bp07-fixture:chief-career-open'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,
    started_tick,start_event_id
  ) VALUES (
    v_chief_career_id,NULL,v_chief_personnel_id,1,'established','active',0,v_event_id
  );

  -- Chief position permits ranks 1-9; this incumbent retains a substantive rank.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),0,'person',v_chief_person_id,'bp07-fixture:chief-rank',
    jsonb_build_object('fixture',true,'rank_code','CHIEF_SUPERINTENDENT'),
    'bp07-fixture:chief-rank'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,source_event_id,decision_ref,idempotency_key
  ) VALUES (
    gen_random_uuid(),v_chief_career_id,v_chief_personnel_id,'CHIEF_SUPERINTENDENT',
    'substantive',0,v_event_id,'BP07 disposable Chief retirement fixture rank',
    'bp07-fixture:chief-rank'
  );

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED'),
    clock_timestamp(),0,'person',v_chief_person_id,'bp07-fixture:chief-post-appointment',
    jsonb_build_object('fixture',true,'role','Police Chief'),'bp07-fixture:chief-post-appointment'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,effective_to_tick,source_event_id,authority_ref,idempotency_key
  ) VALUES (
    '72000000-0000-4000-8000-000000000008',v_chief_career_id,v_chief_personnel_id,
    v_chief_post_id,'SWPS-POS-CHIEF','substantive',0,34,v_event_id,
    'fixture Chief appointment authority','bp07-fixture:chief-post-appointment'
  );

  IF (SELECT post_status FROM sw_police.authorised_post WHERE post_id=v_chief_post_id)<>'filled' THEN
    RAISE EXCEPTION 'canonical Chief post was not filled by fixture appointment';
  END IF;

  INSERT INTO sw_police.chief_term(
    term_id,personnel_id,position_appointment_id,post_id,term_number,
    renewal_of_term_id,starts_at_tick,ends_at_tick_exclusive,
    temporal_configuration_id,temporal_configuration_version,source_event_id,source_ref
  ) VALUES (
    v_chief_term_id,v_chief_personnel_id,'72000000-0000-4000-8000-000000000008',
    v_chief_post_id,1,NULL,0,35,v_config_id,v_config_version,v_event_id,
    'bp07-fixture:chief-term'
  );

  -- CAREER-021: formal Chief appointment is made at the service-start
  -- boundary (zero completed service years), not as a post-35-year exception.
  IF (SELECT effective_from_tick FROM sw_police.personnel_service_engagement
      WHERE appointment_id=v_chief_appointment_id)<>0
     OR (SELECT starts_at_tick FROM sw_police.chief_term
         WHERE term_id=v_chief_term_id)<>0 THEN
    RAISE EXCEPTION 'CAREER-021 formal Chief appointment was not anchored before the 35-year service threshold';
  END IF;

  FOR v_tick IN 1..34 LOOP
    UPDATE sw_runtime.state SET world_tick=v_tick WHERE singleton=1;
  END LOOP;

  -- A decision without a preceding offer must be rejected for the incumbent NPC.
  BEGIN
    PERFORM sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_accepted',v_chief_personnel_id::text,
      'bp07-fixture:chief-renewal-no-offer','Decision without an offer must fail',
      'bp07-fixture:chief-renewal-no-offer'
    );
    RAISE EXCEPTION 'Chief renewal decision without an offer unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%renewal decision requires a prior renewal offer%' THEN RAISE; END IF;
  END;

  -- An early call must fail and leave the NPC and post unchanged.
  BEGIN
    PERFORM sw_police.retire_career_at_tick(
      v_personnel_id,35,v_config_id,v_config_version,
      'bp07-fixture:early','Early retirement must be rejected'
    );
    RAISE EXCEPTION 'early retirement unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%exact committed 35-year anniversary tick%' THEN
      RAISE;
    END IF;
  END;

  IF (SELECT service_state FROM sw_police.personnel_service_engagement
      WHERE appointment_id=v_appointment_id)<>'active'
     OR (SELECT post_status FROM sw_police.authorised_post WHERE post_id=v_post_id)<>'filled' THEN
    RAISE EXCEPTION 'early retirement attempt changed service or post state';
  END IF;

  UPDATE sw_runtime.state SET world_tick=34 WHERE singleton=1;

  -- Exercise BP05 final-tick offer scheduling and the real lifecycle writer.
  -- The schedule and offer are rolled back after the isolated NPC decision checks.
  BEGIN
    v_chief_schedule_id:=sw_runtime.create_schedule(
      'police_chief',v_chief_term_id::text,34,NULL,950,34,
      'saltwater:bp05:chief-renewal-offer:'||v_chief_term_id::text||':34'
    );
    v_chief_schedule_repeat_id:=sw_runtime.create_schedule(
      'police_chief',v_chief_term_id::text,34,NULL,950,34,
      'saltwater:bp05:chief-renewal-offer:'||v_chief_term_id::text||':34'
    );
    IF v_chief_schedule_id IS NULL OR v_chief_schedule_repeat_id<>v_chief_schedule_id
       OR NOT EXISTS (
         SELECT 1 FROM sw_runtime.schedule
         WHERE schedule_id=v_chief_schedule_id
           AND owner_domain='police_chief'
           AND subject_ref=v_chief_term_id::text
           AND due_tick=34 AND expires_at_tick=34 AND priority=950
           AND idempotency_key='saltwater:bp05:chief-renewal-offer:'||v_chief_term_id::text||':34'
       ) THEN
      RAISE EXCEPTION 'Chief renewal offer schedule was not registered idempotently for the final term tick';
    END IF;

    v_chief_offer_event:=sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_offered','SWPS:BP05:CHIEF-TERM-SCHEDULER',
      'bp05:chief-term-renewal-offer:'||v_chief_term_id::text||':34',
      'The five-year Chief term reached its final tick; a renewal decision is now due.',
      'bp05:chief-term-renewal-offer:'||v_chief_term_id::text||':34'
    );
    BEGIN
      PERFORM sw_police.record_chief_term_event(
        v_chief_term_id,'renewal_accepted',v_personnel_id::text,
        'bp07-fixture:chief-renewal-wrong-actor','Wrong officer must be rejected',
        'bp07-fixture:chief-renewal-wrong-actor'
      );
      RAISE EXCEPTION 'non-incumbent NPC unexpectedly accepted the Chief renewal';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM NOT LIKE '%incumbent player character or unbound NPC%' THEN RAISE; END IF;
    END;
    v_chief_accept_event:=sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_accepted',v_chief_personnel_id::text,
      'bp07-fixture:chief-renewal-accepted','Synthetic incumbent NPC accepted renewal',
      'bp07-fixture:chief-renewal-accepted'
    );
    v_chief_repeat_event:=sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_accepted',v_chief_personnel_id::text,
      'bp07-fixture:chief-renewal-accepted','Synthetic incumbent NPC accepted renewal',
      'bp07-fixture:chief-renewal-accepted'
    );
    IF v_chief_offer_event IS NULL OR v_chief_accept_event IS NULL
       OR v_chief_repeat_event<>v_chief_accept_event
       OR (SELECT count(*) FROM sw_police.chief_term_event WHERE term_id=v_chief_term_id)<>2 THEN
      RAISE EXCEPTION 'incumbent NPC renewal decision or idempotent replay failed';
    END IF;
    RAISE EXCEPTION 'bp05_fixture_rollback_npc_renewal';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'bp05_fixture_rollback_npc_renewal' THEN RAISE; END IF;
  END;

  INSERT INTO sw_player.profile(player_id,display_name)
  VALUES(v_chief_player_profile,'BP05 Chief incumbent fixture');
  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status,person_id)
  VALUES
    (v_chief_player_principal,'saltwater-test','bp05-chief-incumbent','player','active',v_chief_person_id),
    (v_other_player_principal,'saltwater-test','bp05-other-player','player','active',NULL);
  INSERT INTO sw_player.identity_binding(principal_id,player_id,person_id,source_code)
  VALUES(v_chief_player_principal,v_chief_player_profile,v_chief_person_id,'accepted_recruit_career');

  -- Player-bound incumbent accepts; an exact retry returns the original event.
  BEGIN
    v_chief_offer_event:=sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_offered','bp05-fixture-renewal-scheduler',
      'bp07-fixture:player-renewal-offer','Synthetic player-bound final-tick offer',
      'bp07-fixture:player-renewal-offer'
    );
    v_chief_accept_event:=sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_accepted',v_chief_player_principal::text,
      'bp07-fixture:player-renewal-accepted','Player incumbent accepted renewal',
      'bp07-fixture:player-renewal-accepted'
    );
    v_chief_repeat_event:=sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_accepted',v_chief_player_principal::text,
      'bp07-fixture:player-renewal-accepted','Player incumbent accepted renewal',
      'bp07-fixture:player-renewal-accepted'
    );
    IF v_chief_offer_event IS NULL OR v_chief_accept_event IS NULL
       OR v_chief_repeat_event<>v_chief_accept_event
       OR (SELECT count(*) FROM sw_police.chief_term_event WHERE term_id=v_chief_term_id)<>2
       OR NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event WHERE term_id=v_chief_term_id
                     AND event_kind='renewal_accepted' AND actor_ref=v_chief_player_principal::text) THEN
      RAISE EXCEPTION 'player-bound incumbent acceptance or exact replay failed';
    END IF;
    RAISE EXCEPTION 'bp05_fixture_rollback_player_accept';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'bp05_fixture_rollback_player_accept' THEN RAISE; END IF;
  END;

  -- Player-bound incumbent rejection is also a valid decision.
  BEGIN
    PERFORM sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_offered','bp05-fixture-renewal-scheduler',
      'bp07-fixture:player-rejection-offer','Synthetic player-bound final-tick offer',
      'bp07-fixture:player-rejection-offer'
    );
    v_chief_accept_event:=sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_rejected',v_chief_player_principal::text,
      'bp07-fixture:player-renewal-rejected','Player incumbent rejected renewal',
      'bp07-fixture:player-renewal-rejected'
    );
    v_chief_repeat_event:=sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_rejected',v_chief_player_principal::text,
      'bp07-fixture:player-renewal-rejected','Player incumbent rejected renewal',
      'bp07-fixture:player-renewal-rejected'
    );
    IF v_chief_accept_event IS NULL OR v_chief_repeat_event<>v_chief_accept_event
       OR (SELECT count(*) FROM sw_police.chief_term_event WHERE term_id=v_chief_term_id)<>2
       OR NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event WHERE term_id=v_chief_term_id
                     AND event_kind='renewal_rejected' AND actor_ref=v_chief_player_principal::text) THEN
      RAISE EXCEPTION 'player-bound incumbent rejection or exact replay failed';
    END IF;
    RAISE EXCEPTION 'bp05_fixture_rollback_player_reject';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'bp05_fixture_rollback_player_reject' THEN RAISE; END IF;
  END;

  -- Different player principal is rejected without writing an event.
  BEGIN
    PERFORM sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_offered','bp05-fixture-renewal-scheduler',
      'bp07-fixture:wrong-principal-offer','Synthetic player-bound final-tick offer',
      'bp07-fixture:wrong-principal-offer'
    );
    BEGIN
      PERFORM sw_police.record_chief_term_event(
        v_chief_term_id,'renewal_accepted',v_other_player_principal::text,
        'bp07-fixture:wrong-principal-decision','Wrong player must be rejected',
        'bp07-fixture:wrong-principal-decision'
      );
      RAISE EXCEPTION 'different player principal unexpectedly decided for the Chief';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM NOT LIKE '%incumbent player character or unbound NPC%' THEN RAISE; END IF;
    END;
    IF (SELECT count(*) FROM sw_police.chief_term_event WHERE term_id=v_chief_term_id)<>1 THEN
      RAISE EXCEPTION 'wrong-principal attempt wrote a lifecycle event';
    END IF;
    RAISE EXCEPTION 'bp05_fixture_rollback_wrong_principal';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'bp05_fixture_rollback_wrong_principal' THEN RAISE; END IF;
  END;

  -- A player-bound incumbent cannot decide by supplying personnel UUID.
  BEGIN
    PERFORM sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_offered','bp05-fixture-renewal-scheduler',
      'bp07-fixture:personnel-uuid-offer','Synthetic player-bound final-tick offer',
      'bp07-fixture:personnel-uuid-offer'
    );
    BEGIN
      PERFORM sw_police.record_chief_term_event(
        v_chief_term_id,'renewal_accepted',v_chief_personnel_id::text,
        'bp07-fixture:personnel-uuid-decision','Personnel UUID bypass must be rejected',
        'bp07-fixture:personnel-uuid-decision'
      );
      RAISE EXCEPTION 'player-bound incumbent personnel UUID unexpectedly made the decision';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM NOT LIKE '%incumbent player character or unbound NPC%' THEN RAISE; END IF;
    END;
    IF (SELECT count(*) FROM sw_police.chief_term_event WHERE term_id=v_chief_term_id)<>1 THEN
      RAISE EXCEPTION 'personnel UUID attempt wrote a lifecycle event';
    END IF;
    RAISE EXCEPTION 'bp05_fixture_rollback_personnel_uuid';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'bp05_fixture_rollback_personnel_uuid' THEN RAISE; END IF;
  END;

  -- Conflicting source-reference content and idempotency-key reuse are rejected.
  BEGIN
    PERFORM sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_offered','bp05-fixture-renewal-scheduler',
      'bp07-fixture:conflict-offer','Synthetic player-bound final-tick offer',
      'bp07-fixture:conflict-offer'
    );
    PERFORM sw_police.record_chief_term_event(
      v_chief_term_id,'renewal_accepted',v_chief_player_principal::text,
      'bp07-fixture:conflict-decision','Original player decision',
      'bp07-fixture:conflict-decision'
    );
    BEGIN
      PERFORM sw_police.record_chief_term_event(
        v_chief_term_id,'renewal_accepted',v_chief_player_principal::text,
        'bp07-fixture:conflict-decision','Changed reason must be rejected',
        'bp07-fixture:conflict-decision'
      );
      RAISE EXCEPTION 'conflicting source-reference replay unexpectedly succeeded';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM NOT LIKE '%source reference is already bound to different content%' THEN RAISE; END IF;
    END;
    BEGIN
      PERFORM sw_police.record_chief_term_event(
        v_chief_term_id,'renewal_accepted',v_chief_player_principal::text,
        'bp07-fixture:conflict-second-source','Different source with reused idempotency key',
        'bp07-fixture:conflict-decision'
      );
      RAISE EXCEPTION 'conflicting idempotency-key replay unexpectedly succeeded';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM NOT LIKE '%idempotency key exists without its matching lifecycle record%' THEN RAISE; END IF;
    END;
    IF (SELECT count(*) FROM sw_police.chief_term_event WHERE term_id=v_chief_term_id)<>2 THEN
      RAISE EXCEPTION 'conflicting replay attempt changed the lifecycle ledger';
    END IF;
    RAISE EXCEPTION 'bp05_fixture_rollback_conflicting_replay';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'bp05_fixture_rollback_conflicting_replay' THEN RAISE; END IF;
  END;

  UPDATE sw_runtime.state SET world_tick=35 WHERE singleton=1;

  -- The ledger records explicit adjudications only; it does not infer policy.
  v_recorded_decision_id:=sw_police.record_service_credit_decision(
    v_credit_decision_id,v_personnel_id,v_appointment_id,v_career_id,
    'credit',5,10,5,NULL,'fixture-policy','test-v1','fixture-decision-credit',
    'fixture-authority','fixture-evidence-credit','bp07-fixture:credit',
    'Synthetic positive credit decision','bp07-fixture:credit'
  );
  IF v_recorded_decision_id<>v_credit_decision_id THEN
    RAISE EXCEPTION 'service-credit decision writer returned the wrong identity';
  END IF;
  -- Replaying the same idempotency key returns the same immutable decision.
  IF sw_police.record_service_credit_decision(
    v_credit_decision_id,v_personnel_id,v_appointment_id,v_career_id,
    'credit',5,10,5,NULL,'fixture-policy','test-v1','fixture-decision-credit',
    'fixture-authority','fixture-evidence-credit','bp07-fixture:credit',
    'Synthetic positive credit decision','bp07-fixture:credit'
  )<>v_credit_decision_id THEN
    RAISE EXCEPTION 'service-credit decision replay was not idempotent';
  END IF;

  PERFORM sw_police.record_service_credit_decision(
    v_exclude_decision_id,v_personnel_id,v_appointment_id,v_career_id,
    'exclude',5,10,NULL,NULL,'fixture-policy','test-v1','fixture-decision-exclude',
    'fixture-authority','fixture-evidence-exclude','bp07-fixture:exclude',
    'Synthetic conflicting exclusion decision','bp07-fixture:exclude'
  );
  SELECT count(*) INTO v_conflict_count
  FROM sw_police.service_credit_decision_conflict
  WHERE personnel_id=v_personnel_id AND appointment_id=v_appointment_id;
  IF v_conflict_count<>1 THEN
    RAISE EXCEPTION 'overlapping contradictory service-credit decisions were not surfaced';
  END IF;

  -- Reversal is a new immutable decision; it does not rewrite the original.
  PERFORM sw_police.record_service_credit_decision(
    v_reverse_decision_id,v_personnel_id,v_appointment_id,v_career_id,
    'reverse',5,10,NULL,v_exclude_decision_id,'fixture-policy','test-v1',
    'fixture-decision-reversal','fixture-authority','fixture-evidence-reversal',
    'bp07-fixture:reverse-exclude','Reverse the synthetic exclusion',
    'bp07-fixture:reverse-exclude'
  );
  SELECT count(*) INTO v_conflict_count
  FROM sw_police.service_credit_decision_conflict
  WHERE personnel_id=v_personnel_id AND appointment_id=v_appointment_id;
  IF v_conflict_count<>0
     OR EXISTS(SELECT 1 FROM sw_police.service_credit_decision_current
               WHERE decision_id=v_exclude_decision_id) THEN
    RAISE EXCEPTION 'reversal did not remove the reversed decision from the active projection';
  END IF;

  PERFORM sw_police.record_service_credit_decision(
    v_unresolved_decision_id,v_personnel_id,v_appointment_id,v_career_id,
    'unresolved',12,14,NULL,NULL,'fixture-policy','test-v1','fixture-decision-unresolved',
    'fixture-authority','fixture-evidence-unresolved','bp07-fixture:unresolved',
    'Explicitly unresolved synthetic service interval','bp07-fixture:unresolved'
  );
  IF NOT EXISTS(SELECT 1 FROM sw_police.service_credit_decision_current
                WHERE decision_id=v_unresolved_decision_id
                  AND decision_kind='unresolved' AND credited_service_ticks IS NULL) THEN
    RAISE EXCEPTION 'unresolved service-credit decision was not preserved as unresolved';
  END IF;

  BEGIN
    UPDATE sw_police.service_credit_decision
    SET reason='attempted mutation'
    WHERE decision_id=v_credit_decision_id;
    RAISE EXCEPTION 'service-credit ledger unexpectedly allowed UPDATE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM sw_police.service_credit_decision
    WHERE decision_id=v_credit_decision_id;
    RAISE EXCEPTION 'service-credit ledger unexpectedly allowed DELETE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;

  -- A stale/mismatched calendar identity must be rejected.
  BEGIN
    PERFORM sw_police.retire_career_at_tick(
      v_personnel_id,35,'bp07-wrong-calendar',v_config_version,
      'bp07-fixture:wrong-config','Mismatched calendar must be rejected'
    );
    RAISE EXCEPTION 'mismatched temporal configuration unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%BP37 temporal configuration changed%' THEN
      RAISE;
    END IF;
  END;

  v_retirement_event:=sw_police.retire_career_at_tick(
    v_personnel_id,35,v_config_id,v_config_version,
    'bp07-fixture:retirement','Mandatory retirement at synthetic anniversary'
  );

  IF (SELECT service_state FROM sw_police.personnel_service_engagement
      WHERE appointment_id=v_appointment_id)<>'retired'
     OR (SELECT effective_to_tick FROM sw_police.personnel_service_engagement
      WHERE appointment_id=v_appointment_id)<>35 THEN
    RAISE EXCEPTION 'BP06 engagement did not retire at tick 35';
  END IF;

  IF (SELECT career_status FROM sw_police.career_episode
      WHERE career_id=v_career_id)<>'ended' THEN
    RAISE EXCEPTION 'BP07 career episode was not ended';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.career_event
    WHERE career_id=v_career_id AND event_kind='career_ended'
      AND effective_tick=35 AND event_id=v_retirement_event
  ) THEN
    RAISE EXCEPTION 'append-only career-ended event was not recorded at tick 35';
  END IF;

  IF (SELECT actual_end_tick FROM sw_police.unit_membership
      WHERE position_appointment_id='72000000-0000-4000-8000-000000000007')<>35 THEN
    RAISE EXCEPTION 'BP08 unit membership was not ended at the retirement tick';
  END IF;

  IF sw_police.authorised_post_occupancy_at_tick(v_post_id,35,NULL)<>'vacant'
     OR sw_police.authorised_post_occupancy_at_tick(v_post_id,36,NULL)<>'vacant'
     OR (SELECT post_status FROM sw_police.authorised_post WHERE post_id=v_post_id)<>'vacant' THEN
    RAISE EXCEPTION 'authorised post was not vacated at and after retirement';
  END IF;

  SELECT count(*) INTO v_count FROM sw_police.authorised_post_event
  WHERE post_id=v_post_id AND event_code='vacated' AND effective_tick=35;
  IF v_count<>1 THEN
    RAISE EXCEPTION 'retirement must write exactly one post-vacated event; got %',v_count;
  END IF;

  -- Replaying the same command is idempotent and returns the original event.
  v_repeat_event:=sw_police.retire_career_at_tick(
    v_personnel_id,35,v_config_id,v_config_version,
    'bp07-fixture:retirement','Mandatory retirement at synthetic anniversary'
  );
  IF v_repeat_event<>v_retirement_event THEN
    RAISE EXCEPTION 'retirement replay did not return the original event';
  END IF;

  SELECT count(*) INTO v_count FROM sw_core.simulation_event
  WHERE idempotency_key='SW-BP07:RETIREMENT:bp07-fixture:retirement';
  IF v_count<>1 THEN
    RAISE EXCEPTION 'retirement replay duplicated the retirement event';
  END IF;

  -- A late/wrong-boundary call must fail even after the successful transaction.
  BEGIN
    PERFORM sw_police.retire_career_at_tick(
      v_personnel_id,34,v_config_id,v_config_version,
      'bp07-fixture:late','Late retirement must be rejected'
    );
    RAISE EXCEPTION 'late retirement unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%exact committed 35-year anniversary tick%' THEN
      RAISE;
    END IF;
  END;

  v_chief_retirement_event:=sw_police.retire_career_at_tick(
    v_chief_personnel_id,35,v_config_id,v_config_version,
    'bp07-fixture:chief-retirement','Mandatory retirement of the Police Chief at the 35-year boundary'
  );

  IF (SELECT service_state FROM sw_police.personnel_service_engagement
      WHERE appointment_id=v_chief_appointment_id)<>'retired'
     OR (SELECT effective_to_tick FROM sw_police.personnel_service_engagement
      WHERE appointment_id=v_chief_appointment_id)<>35
     OR (SELECT career_status FROM sw_police.career_episode
      WHERE career_id=v_chief_career_id)<>'ended'
     OR sw_police.authorised_post_occupancy_at_tick(v_chief_post_id,35,NULL)<>'vacant'
     OR (SELECT post_status FROM sw_police.authorised_post WHERE post_id=v_chief_post_id)<>'vacant' THEN
    RAISE EXCEPTION 'Police Chief was not retired and the canonical Chief post was not vacated at tick 35';
  END IF;

  -- Complete the BP05 terminal-term record, then open a real successor cycle
  -- at the exact exclusive retirement boundary with a newly serving candidate.
  PERFORM sw_police.record_chief_term_event(
    v_chief_term_id,'term_ended_retirement',v_chief_personnel_id::text,
    'bp07-fixture:chief-term-retirement',
    'Mandatory retirement ended the Chief term at its exclusive boundary',
    'bp07-fixture:chief-term-retirement'
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='BP07_FIXTURE_CREATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),35,'person','bp07-fixture:successor-person',
    jsonb_build_object('fixture',true,'role','Chief succession candidate'),
    'bp07-fixture:successor-person'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('Fixture','Chief Successor',35,'bp07-fixture:successor-person',v_event_id)
  RETURNING person_id INTO v_successor_person_id;

  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_successor_person_id,1,1,35,v_event_id,false,false,true);

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),35,'person',v_successor_person_id,
    'bp07-fixture:successor-appointment',
    jsonb_build_object('standing','established','personnel_category','sworn_officer'),
    'bp07-fixture:successor-appointment'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES (
    v_successor_personnel_id,v_successor_person_id,'SW-TEST-SUCCESSOR',
    'established','active','sworn_officer',v_supervisor_id,35,
    'BP07 Chief succession fixture',v_event_id
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),35,'person',v_successor_person_id,
    'bp07-fixture:successor-career',
    jsonb_build_object('fixture',true),'bp07-fixture:successor-career'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,
    started_tick,start_event_id
  ) VALUES (
    v_successor_career_id,NULL,v_successor_personnel_id,1,'established','active',35,v_event_id
  );

  SELECT rank_order INTO STRICT v_successor_rank_order
  FROM sw_police.rank_definition WHERE rank_code='CHIEF_SUPERINTENDENT';
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),35,'person',v_successor_person_id,
    'bp07-fixture:successor-rank',
    jsonb_build_object('rank_code','CHIEF_SUPERINTENDENT','assignment_type','substantive'),
    'bp07-fixture:successor-rank'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,effective_to_tick,source_event_id,decision_ref,idempotency_key
  ) VALUES (
    gen_random_uuid(),v_successor_career_id,v_successor_personnel_id,
    'CHIEF_SUPERINTENDENT','substantive',35,NULL,v_event_id,
    'BP07 Chief succession fixture','BP07-CHIEF-SUCCESSOR-RANK'
  );

  v_successor_shortlist:=jsonb_build_array(jsonb_build_object(
    'personnel_id',v_successor_personnel_id::text,
    'service_number','SW-TEST-SUCCESSOR',
    'rank_order',v_successor_rank_order,
    'service_year',1
  ));
  PERFORM sw_police.record_chief_selection_cycle(
    v_successor_cycle_id,v_chief_term_id,'highest_rank_below_30_years',
    NULL,v_successor_shortlist,'bp07-fixture:chief-retirement-cycle'
  );
  PERFORM sw_police.record_chief_interview_assessment(
    v_successor_assessment_id,v_successor_cycle_id,v_successor_personnel_id,
    'SWPS:BP05:PLAYER-INTERVIEW',v_successor_metrics,
    'bp07-fixture:chief-retirement-interview'
  );

  INSERT INTO sw_test.bp07_chief_retirement_successor_fixture(
    fixture_id,target_tick,outgoing_term_id,cycle_id,successor_personnel_id
  ) VALUES (
    'BP07-CHIEF-RETIREMENT-SUCCESSOR',35,v_chief_term_id,
    v_successor_cycle_id,v_successor_personnel_id
  );

  RAISE NOTICE 'BP07 retirement and BP05 successor-cycle fixture passed: retiring Chief %, successor %',
    v_chief_personnel_id,v_successor_personnel_id;
END
$test$;
