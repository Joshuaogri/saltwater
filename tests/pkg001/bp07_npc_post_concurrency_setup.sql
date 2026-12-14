\set ON_ERROR_STOP on
BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_test;
CREATE TABLE sw_test.bp07_npc_post_concurrency_fixture (
  fixture_id text PRIMARY KEY,
  effective_tick bigint NOT NULL,
  retry_personnel_id uuid NOT NULL,
  retry_post_id text NOT NULL,
  compete_personnel_a uuid NOT NULL,
  compete_personnel_b uuid NOT NULL,
  compete_post_id text NOT NULL
);

DO $setup$
DECLARE
  v_person_created smallint;
  v_population_changed smallint;
  v_personnel_appointed smallint;
  v_career_opened smallint;
  v_rank_assigned smallint;
  v_tick bigint;
  v_runtime_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_person_id integer;
  v_personnel_id uuid;
  v_career_id uuid;
  v_event_id bigint;
  v_authority_principal_id uuid := gen_random_uuid();
  v_person_ids integer[]:=ARRAY[]::integer[];
  v_people uuid[]:=ARRAY[]::uuid[];
  v_careers uuid[]:=ARRAY[]::uuid[];
  v_posts text[];
  v_i integer;
BEGIN
  -- Earlier acceptance suites deliberately pause the disposable simulation.
  -- Resume it through the canonical state transition; never reopen or re-close bootstrap.
  SELECT state,player_present,bootstrap_open,world_tick
  INTO v_runtime_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state
  WHERE singleton=1;
  IF v_tick IS NULL THEN
    RAISE EXCEPTION 'NPC post concurrency fixture requires the runtime singleton';
  END IF;
  IF v_bootstrap_open THEN
    -- Some earlier acceptance scripts reset the disposable singleton to its
    -- pristine state. Re-enter ready state, close bootstrap at tick zero, then start.
    IF v_runtime_state=0 AND v_tick=0 THEN
      UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
      v_runtime_state:=1;
    END IF;
    IF v_runtime_state=1 AND v_tick=0 THEN
      UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
      v_bootstrap_open:=false;
    ELSE
      RAISE EXCEPTION 'NPC post concurrency fixture cannot close bootstrap outside ready state at tick zero; state %, tick %',
        v_runtime_state,v_tick;
    END IF;
  END IF;
  IF v_runtime_state=3 THEN
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_runtime_state=2 AND NOT v_player_present THEN
    UPDATE sw_runtime.state SET player_present=true WHERE singleton=1;
  ELSIF v_runtime_state=1 THEN
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_runtime_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'NPC post concurrency fixture requires a resumable runtime state; state %, player_present %, tick %',
      v_runtime_state,v_player_present,v_tick;
  END IF;

  INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
  VALUES (v_authority_principal_id,'saltwater-test','bp07-npc-post-concurrency-fixture','administrator','active');
  INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by)
  VALUES (v_authority_principal_id,'recruitment_approver',v_authority_principal_id);

  -- Test-only no-extra-qualification policies for the synthetic Patrol/Traffic
  -- concurrency fixtures. These rows are disposable and do not alter the opening
  -- policy, where both positions remain not_configured and fail closed.
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_policy
    WHERE position_id='SWPS-POS-PATROL'
      AND effective_from_tick<=v_tick
      AND (effective_to_tick IS NULL OR effective_to_tick>=v_tick)
  ) THEN
    INSERT INTO sw_police.position_qualification_policy(
      position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
    ) VALUES (
      'SWPS-POS-PATROL','not_required',v_tick,'BP07:DISPOSABLE-POST-CONCURRENCY',
      'BP07:TEST:QUALPOLICY:PATROL',
      'Disposable post-concurrency fixture only; not an opening staffing policy.'
    );
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_policy
    WHERE position_id='SWPS-POS-TRAFFIC'
      AND effective_from_tick<=v_tick
      AND (effective_to_tick IS NULL OR effective_to_tick>=v_tick)
  ) THEN
    INSERT INTO sw_police.position_qualification_policy(
      position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
    ) VALUES (
      'SWPS-POS-TRAFFIC','not_required',v_tick,'BP07:DISPOSABLE-POST-CONCURRENCY',
      'BP07:TEST:QUALPOLICY:TRAFFIC',
      'Disposable post-transfer fixture only; not an opening staffing policy.'
    );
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

  -- Build three disposable but canonical NPC identities at the current tick.
  -- These fixtures are deliberately created after the other BP05 tests so they
  -- cannot contaminate earlier establishment, succession or reorganisation tests.
  FOR v_i IN 1..3 LOOP
    v_personnel_id:=gen_random_uuid();

    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
    ) VALUES (
      v_person_created,clock_timestamp(),v_tick,'person',
      'BP07:NPC-POST-CONCURRENCY:PERSON:'||v_i,
      jsonb_build_object('disposable_fixture',true),
      'BP07:NPC-POST-CONCURRENCY:PERSON:'||v_i
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
    VALUES ('Concurrency','NPC-'||v_i,v_tick,
      'BP07:NPC-POST-CONCURRENCY:PERSON:'||v_i,v_event_id)
    RETURNING person_id INTO v_person_id;

    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_population_changed,clock_timestamp(),v_tick,'person',v_person_id,
      'BP07:NPC-POST-CONCURRENCY:POP:'||v_person_id,
      jsonb_build_object('life_status',1,'scope_status',0),
      'BP07:NPC-POST-CONCURRENCY:POP:'||v_person_id
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO sw_people.population_state(
      person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service
    ) VALUES (v_person_id,1,0,v_tick,v_event_id,false);

    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_personnel_appointed,clock_timestamp(),v_tick,'person',v_person_id,
      'BP07:NPC-POST-CONCURRENCY:APPOINT:'||v_person_id,
      jsonb_build_object('standing','established','personnel_category','sworn_officer',
        'authorised_by_principal_id',v_authority_principal_id),
      'BP07:NPC-POST-CONCURRENCY:APPOINT:'||v_person_id
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO sw_police.personnel(
      personnel_id,person_id,service_number,service_standing,service_status,
      personnel_category,supervisor_person_id,appointment_tick,
      appointment_source,appointment_event_id
    ) VALUES (
      v_personnel_id,v_person_id,'BP07-NPC-CONC-'||v_i,
      'established','active','sworn_officer',NULL,v_tick,
      'BP07 disposable NPC concurrency fixture',v_event_id
    );

    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_career_opened,clock_timestamp(),v_tick,'person',v_person_id,
      'BP07:NPC-POST-CONCURRENCY:CAREER:'||v_personnel_id::text,
      jsonb_build_object('npc_fixture',true,'personnel_id',v_personnel_id),
      'BP07:NPC-POST-CONCURRENCY:CAREER:'||v_personnel_id::text
    ) RETURNING event_id INTO v_event_id;

    v_career_id:=gen_random_uuid();
    INSERT INTO sw_police.career_episode(
      career_id,player_id,personnel_id,episode_no,career_stage,career_status,
      started_tick,start_event_id
    ) VALUES (
      v_career_id,NULL,v_personnel_id,1,'established','active',v_tick,v_event_id
    );

    v_person_ids:=array_append(v_person_ids,v_person_id);
    v_people:=array_append(v_people,v_personnel_id);
    v_careers:=array_append(v_careers,v_career_id);
  END LOOP;

  FOR v_i IN 1..3 LOOP
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_rank_assigned,clock_timestamp(),v_tick,'person',v_person_ids[v_i],
      'BP07:NPC-POST-CONCURRENCY:RANK:'||v_people[v_i]::text,
      jsonb_build_object('rank_code','CONSTABLE','assignment_type','substantive'),
      'BP07:NPC-POST-CONCURRENCY:RANK:'||v_people[v_i]::text
    ) RETURNING event_id INTO v_event_id;

    INSERT INTO sw_police.career_rank_assignment(
      rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
      effective_from_tick,source_event_id,decision_ref,authorised_by_principal_id,idempotency_key
    ) VALUES (
      gen_random_uuid(),v_careers[v_i],v_people[v_i],'CONSTABLE','substantive',
      v_tick,v_event_id,'BP07:NPC-POST-CONCURRENCY:DISPOSABLE-AUTHORITY',NULL,
      'BP07-NPC-POST-CONC-RANK-'||v_i
    );
  END LOOP;

  SELECT array_agg(post_id ORDER BY post_id)
  INTO v_posts
  FROM (
    SELECT ap.post_id
    FROM sw_police.authorised_post ap
    JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
    WHERE pd.position_id='SWPS-POS-PATROL'
      AND ap.post_status='vacant'
      AND ap.authorised_tick<=v_tick
      AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,v_tick,NULL)='vacant'
    ORDER BY ap.post_id
    LIMIT 2
  ) vacant;
  IF coalesce(cardinality(v_posts),0)<>2 THEN
    RAISE EXCEPTION 'NPC concurrency fixture requires two vacant Patrol Officer authorised posts; found %',
      coalesce(cardinality(v_posts),0);
  END IF;

  INSERT INTO sw_test.bp07_npc_post_concurrency_fixture(
    fixture_id,effective_tick,retry_personnel_id,retry_post_id,
    compete_personnel_a,compete_personnel_b,compete_post_id
  ) VALUES (
    'BP07-NPC-POST-CONCURRENCY',v_tick,v_people[1],v_posts[1],
    v_people[2],v_people[3],v_posts[2]
  )
  ON CONFLICT (fixture_id) DO UPDATE SET
    effective_tick=EXCLUDED.effective_tick,
    retry_personnel_id=EXCLUDED.retry_personnel_id,
    retry_post_id=EXCLUDED.retry_post_id,
    compete_personnel_a=EXCLUDED.compete_personnel_a,
    compete_personnel_b=EXCLUDED.compete_personnel_b,
    compete_post_id=EXCLUDED.compete_post_id;
END
$setup$;

COMMIT;
