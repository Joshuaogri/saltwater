\set ON_ERROR_STOP on
BEGIN;
CREATE SCHEMA IF NOT EXISTS sw_test;
CREATE TABLE IF NOT EXISTS sw_test.bp05_chief_cycle_concurrency_fixture (
  fixture_id text PRIMARY KEY,
  target_tick bigint NOT NULL,
  term_id uuid NOT NULL,
  cycle_id uuid NOT NULL,
  candidate_personnel_id uuid NOT NULL,
  service_number text NOT NULL,
  rank_order integer NOT NULL,
  service_year integer NOT NULL,
  cycle_source_ref text NOT NULL,
  assessment_id uuid NOT NULL,
  metrics jsonb NOT NULL,
  assessment_source_ref text NOT NULL
);
TRUNCATE sw_test.bp05_chief_cycle_concurrency_fixture;

DO $setup$
DECLARE
  v_tick bigint;
  v_boundary bigint;
  v_supervisor_person integer;
  v_person integer;
  v_personnel uuid:=gen_random_uuid();
  v_career uuid:=gen_random_uuid();
  v_candidate_person integer;
  v_candidate_personnel uuid:=gen_random_uuid();
  v_candidate_career uuid:=gen_random_uuid();
  v_candidate_service_number text:='BP05-CONCURRENCY-CANDIDATE';
  v_candidate_rank_order integer;
  v_appointment uuid:=gen_random_uuid();
  v_term uuid:=gen_random_uuid();
  v_cycle uuid:=gen_random_uuid();
  v_assessment uuid:=gen_random_uuid();
  v_chief_post text;
  v_event bigint;
  v_event_type smallint;
  v_config_id text;
  v_config_version integer;
  v_service_number text:='BP05-CONCURRENCY-CHIEF';
  v_rank_order integer;
  v_metrics jsonb:=jsonb_build_object(
    'leadership_and_command',80,
    'operational_performance',82,
    'integrity_and_professional_conduct',78,
    'decision_making',81,
    'staff_development_and_welfare',79,
    'strategic_and_administrative_performance',83
  );
  v_shortlist jsonb;
  v_state integer;
BEGIN
  SELECT world_tick,state INTO v_tick,v_state
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_state=0 THEN UPDATE sw_runtime.state SET state=1 WHERE singleton=1; END IF;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET player_present=true WHERE singleton=1 AND NOT player_present;
  UPDATE sw_runtime.state SET state=2 WHERE singleton=1 AND state=1;
  SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
  v_boundary:=v_tick+1;

  -- This fixture needs its own ten-tick synthetic year. Earlier BP07
  -- acceptance activates a different one-day-year calendar, so do not inherit it.
  PERFORM sw_runtime.register_temporal_configuration(
      'bp05-concurrency-calendar',1,
      jsonb_build_object(
        'format','saltwater.temporal-configuration',
        'format_version',1,
        'configuration_id','bp05-concurrency-calendar',
        'configuration_version',1,
        'epoch_tick',0,
        'ticks_per_day',1,
        'calendar',jsonb_build_object(
          'calendar_id','bp05-concurrency-calendar',
          'version',1,
          'epoch_year',1,
          'month_cycle',jsonb_build_array(jsonb_build_array(10)),
          'weekday_names',jsonb_build_array(),
          'weekday_epoch_index',NULL
        ),
        'timezone',jsonb_build_object(
          'timezone_id','UTC',
          'version',1,
          'initial_offset_ticks',0,
          'transitions',jsonb_build_array()
        )
      ),
      'system:bp05-concurrency','BP05 concurrency fixture','BP05:CONCURRENCY:TEMPORAL'
    );
  PERFORM sw_runtime.activate_temporal_configuration(
    'bp05-concurrency-calendar',1,v_tick,'BP05:CONCURRENCY:TEMPORAL-ACTIVATE',
    'system:bp05-concurrency','BP05 concurrency fixture'
  );
  SELECT configuration_id,configuration_version
    INTO STRICT v_config_id,v_config_version
  FROM sw_runtime.active_temporal_configuration WHERE singleton=1;

  SELECT post_id INTO STRICT v_chief_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-CHIEF' AND component_id='SWPS-DIV-EXEC'
  ORDER BY slot_no,post_id LIMIT 1;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',
    'BP05-CONCURRENCY:SUPERVISOR',jsonb_build_object('fixture',true),
    'BP05-CONCURRENCY:SUPERVISOR') RETURNING event_id INTO v_event;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('Concurrency','Supervisor',v_tick,'BP05-CONCURRENCY:SUPERVISOR',v_event)
  RETURNING person_id INTO v_supervisor_person;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_supervisor_person,
    'BP05-CONCURRENCY:SUPERVISOR-POP',jsonb_build_object('life_status',1,'scope_status',1),
    'BP05-CONCURRENCY:SUPERVISOR-POP') RETURNING event_id INTO v_event;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service
  ) VALUES (v_supervisor_person,1,0,v_tick,v_event,false);

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',
    'BP05-CONCURRENCY:CHIEF-PERSON',jsonb_build_object('fixture',true),
    'BP05-CONCURRENCY:CHIEF-PERSON') RETURNING event_id INTO v_event;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('Concurrency','Chief',v_tick,'BP05-CONCURRENCY:CHIEF-PERSON',v_event)
  RETURNING person_id INTO v_person;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_person,
    'BP05-CONCURRENCY:CHIEF-POP',jsonb_build_object('life_status',1,'scope_status',1),
    'BP05-CONCURRENCY:CHIEF-POP') RETURNING event_id INTO v_event;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service
  ) VALUES (v_person,1,0,v_tick,v_event,false);

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_person,
    'BP05-CONCURRENCY:CHIEF-APPOINTMENT',jsonb_build_object('standing','established','personnel_category','sworn_officer'),
    'BP05-CONCURRENCY:CHIEF-APPOINTMENT') RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES (
    v_personnel,v_person,v_service_number,'established','active','sworn_officer',
    v_supervisor_person,v_tick,'BP05 concurrency Chief fixture',v_event
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_person,
    'BP05-CONCURRENCY:CHIEF-CAREER',jsonb_build_object('fixture',true),
    'BP05-CONCURRENCY:CHIEF-CAREER') RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,started_tick,start_event_id
  ) VALUES (v_career,NULL,v_personnel,1,'established','active',v_tick,v_event);

  SELECT rank_order INTO STRICT v_rank_order
  FROM sw_police.rank_definition WHERE rank_code='CHIEF_SUPERINTENDENT';
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_person,
    'BP05-CONCURRENCY:CHIEF-RANK',jsonb_build_object('rank_code','CHIEF_SUPERINTENDENT'),
    'BP05-CONCURRENCY:CHIEF-RANK') RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,effective_to_tick,source_event_id,decision_ref,idempotency_key
  ) VALUES (gen_random_uuid(),v_career,v_personnel,'CHIEF_SUPERINTENDENT','substantive',
    v_tick,NULL,v_event,'BP05 concurrency Chief fixture','BP05-CONCURRENCY:CHIEF-RANK');

  -- A distinct unassigned serving officer is the frozen succession candidate.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',
    'BP05-CONCURRENCY:CANDIDATE-PERSON',jsonb_build_object('fixture',true),
    'BP05-CONCURRENCY:CANDIDATE-PERSON') RETURNING event_id INTO v_event;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES ('Concurrency','Candidate',v_tick,'BP05-CONCURRENCY:CANDIDATE-PERSON',v_event)
  RETURNING person_id INTO v_candidate_person;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_candidate_person,
    'BP05-CONCURRENCY:CANDIDATE-POP',jsonb_build_object('life_status',1,'scope_status',1),
    'BP05-CONCURRENCY:CANDIDATE-POP') RETURNING event_id INTO v_event;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service
  ) VALUES (v_candidate_person,1,0,v_tick,v_event,false);

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_candidate_person,
    'BP05-CONCURRENCY:CANDIDATE-APPOINTMENT',
    jsonb_build_object('standing','established','personnel_category','sworn_officer'),
    'BP05-CONCURRENCY:CANDIDATE-APPOINTMENT') RETURNING event_id INTO v_event;
  INSERT INTO sw_police.personnel(
    personnel_id,person_id,service_number,service_standing,service_status,
    personnel_category,supervisor_person_id,appointment_tick,appointment_source,appointment_event_id
  ) VALUES (
    v_candidate_personnel,v_candidate_person,v_candidate_service_number,
    'established','active','sworn_officer',v_supervisor_person,v_tick,
    'BP05 concurrency candidate fixture',v_event
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_candidate_person,
    'BP05-CONCURRENCY:CANDIDATE-CAREER',jsonb_build_object('fixture',true),
    'BP05-CONCURRENCY:CANDIDATE-CAREER') RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_episode(
    career_id,player_id,personnel_id,episode_no,career_stage,career_status,started_tick,start_event_id
  ) VALUES (
    v_candidate_career,NULL,v_candidate_personnel,1,'established','active',v_tick,v_event
  );

  SELECT rank_order INTO STRICT v_candidate_rank_order
  FROM sw_police.rank_definition WHERE rank_code='CHIEF_SUPERINTENDENT';
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_candidate_person,
    'BP05-CONCURRENCY:CANDIDATE-RANK',jsonb_build_object('rank_code','CHIEF_SUPERINTENDENT'),
    'BP05-CONCURRENCY:CANDIDATE-RANK') RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,effective_to_tick,source_event_id,decision_ref,idempotency_key
  ) VALUES (
    gen_random_uuid(),v_candidate_career,v_candidate_personnel,'CHIEF_SUPERINTENDENT',
    'substantive',v_tick,NULL,v_event,'BP05 concurrency candidate fixture',
    'BP05-CONCURRENCY:CANDIDATE-RANK'
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (v_event_type,clock_timestamp(),v_tick,'personnel',
    'BP05-CONCURRENCY:CHIEF-POST',jsonb_build_object('personnel_id',v_personnel,'post_id',v_chief_post),
    'BP05-CONCURRENCY:CHIEF-POST') RETURNING event_id INTO v_event;
  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,effective_to_tick,source_event_id,authority_ref,idempotency_key
  ) VALUES (
    v_appointment,v_career,v_personnel,v_chief_post,'SWPS-POS-CHIEF',
    'substantive',v_tick,v_tick,v_event,'BP05 concurrency Chief fixture','BP05-CONCURRENCY:CHIEF-POST'
  );

  INSERT INTO sw_police.chief_term(
    term_id,personnel_id,position_appointment_id,post_id,term_number,renewal_of_term_id,
    starts_at_tick,ends_at_tick_exclusive,temporal_configuration_id,temporal_configuration_version,
    source_event_id,source_ref
  ) VALUES (
    v_term,v_personnel,v_appointment,v_chief_post,
    (SELECT COALESCE(max(term_number),0)+1 FROM sw_police.chief_term WHERE post_id=v_chief_post),
    NULL,v_tick,v_boundary,v_config_id,v_config_version,v_event,'BP05-CONCURRENCY:CHIEF-TERM'
  );

  PERFORM sw_police.record_chief_term_event(
    v_term,'renewal_offered',v_personnel::text,
    'BP05-CONCURRENCY:CHIEF-OFFER','Concurrency fixture offer','BP05-CONCURRENCY:CHIEF-OFFER'
  );
  PERFORM sw_police.record_chief_term_event(
    v_term,'renewal_rejected',v_personnel::text,
    'BP05-CONCURRENCY:CHIEF-REJECT','Concurrency fixture rejection','BP05-CONCURRENCY:CHIEF-REJECT'
  );
  UPDATE sw_runtime.state SET world_tick=v_boundary WHERE singleton=1 AND world_tick=v_tick;

  v_shortlist:=jsonb_build_array(jsonb_build_object(
    'personnel_id',v_candidate_personnel::text,'service_number',v_candidate_service_number,
    'rank_order',v_candidate_rank_order,'service_year',1
  ));
  INSERT INTO sw_test.bp05_chief_cycle_concurrency_fixture(
    fixture_id,target_tick,term_id,cycle_id,candidate_personnel_id,service_number,
    rank_order,service_year,cycle_source_ref,assessment_id,metrics,assessment_source_ref
  ) VALUES (
    'BP05-CHIEF-CYCLE-CONCURRENCY',v_boundary,v_term,v_cycle,v_candidate_personnel,v_candidate_service_number,
    v_candidate_rank_order,1,'BP05-CONCURRENCY:CHIEF-CYCLE',v_assessment,v_metrics,
    'BP05-CONCURRENCY:CHIEF-INTERVIEW'
  );
END
$setup$;
COMMIT;
