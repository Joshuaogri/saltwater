\set ON_ERROR_STOP on
-- Runs after BP07 NPC post concurrency setup and acceptance on disposable PostgreSQL.
-- Exercises immutable rank closure, exact replay and a subsequent higher-rank row.
DO $bp07_rank_transition$
DECLARE
  v_fixture sw_test.bp07_npc_post_concurrency_fixture%ROWTYPE;
  v_rank_id uuid;
  v_personnel_id uuid;
  v_career_id uuid;
  v_person_id integer;
  v_position_appointment_id uuid;
  v_post_id text;
  v_position_id text;
  v_next_rank text;
  v_next_order smallint;
  v_event_id bigint;
  v_result uuid;
  v_rejected boolean:=false;
BEGIN
  SELECT * INTO STRICT v_fixture
  FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY';

  SELECT cra.rank_assignment_id,cra.personnel_id,cra.career_id,p.person_id
    INTO STRICT v_rank_id,v_personnel_id,v_career_id,v_person_id
  FROM sw_police.career_rank_assignment cra
  JOIN sw_police.personnel p ON p.personnel_id=cra.personnel_id
  WHERE cra.personnel_id=v_fixture.retry_personnel_id
    AND cra.assignment_type='substantive'
    AND cra.effective_to_tick IS NULL;

  -- Capture the existing authorised position independently of rank history.
  SELECT position_appointment_id,post_id,position_id
    INTO STRICT v_position_appointment_id,v_post_id,v_position_id
  FROM sw_police.career_current_post
  WHERE career_id=v_career_id;

  SELECT rd.rank_code,rd.rank_order INTO STRICT v_next_rank,v_next_order
  FROM sw_police.rank_definition rd
  JOIN sw_police.rank_definition current_rank ON current_rank.rank_code=(
    SELECT rank_code FROM sw_police.career_rank_assignment
    WHERE rank_assignment_id=v_rank_id
  )
  WHERE rd.rank_order>current_rank.rank_order
  ORDER BY rd.rank_order
  LIMIT 1;

  v_result:=sw_police.close_npc_substantive_rank(
    v_rank_id,v_fixture.effective_tick+1,
    'test:bp07-rank-transition','test:bp07-rank-authority',
    'BP07 disposable rank transition acceptance',
    'BP07:NPC-RANK-CLOSE:ACCEPTANCE',
    'End the fixture Constable rank at the next simulation tick',
    'bp07-npc-rank-close-acceptance-0001'
  );
  IF v_result<>v_rank_id THEN
    RAISE EXCEPTION 'rank closure writer returned a different assignment identity';
  END IF;
  IF sw_police.close_npc_substantive_rank(
    v_rank_id,v_fixture.effective_tick+1,
    'test:bp07-rank-transition','test:bp07-rank-authority',
    'BP07 disposable rank transition acceptance',
    'BP07:NPC-RANK-CLOSE:ACCEPTANCE',
    'End the fixture Constable rank at the next simulation tick',
    'bp07-npc-rank-close-acceptance-0001'
  )<>v_rank_id THEN
    RAISE EXCEPTION 'rank closure idempotent replay failed';
  END IF;

  IF (SELECT count(*) FROM sw_police.career_rank_assignment
      WHERE rank_assignment_id=v_rank_id AND effective_to_tick IS NULL)<>1
     OR (SELECT count(*) FROM sw_police.career_rank_assignment_closure
         WHERE rank_assignment_id=v_rank_id AND effective_to_tick=v_fixture.effective_tick+1)<>1 THEN
    RAISE EXCEPTION 'rank closure must preserve the original immutable rank row and add one closure record';
  END IF;

  BEGIN
    PERFORM sw_police.close_npc_substantive_rank(
      v_rank_id,v_fixture.effective_tick+2,
      'test:bp07-rank-transition','test:bp07-rank-authority',
      'Conflicting second closure','BP07:NPC-RANK-CLOSE:SECOND',
      'Must be rejected','bp07-npc-rank-close-second-0001'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'second closure of the same rank assignment was accepted';
  END IF;

  -- A later rank can now be appended without mutating the former assignment.
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED'),
    clock_timestamp(),v_fixture.effective_tick,'person',v_person_id,
    'BP07:NPC-RANK-TRANSITION:NEXT',
    jsonb_build_object('rank_code',v_next_rank,'assignment_type','substantive','fixture',true),
    'BP07:NPC-RANK-TRANSITION:NEXT'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_rank_assignment(
    rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
    effective_from_tick,source_event_id,decision_ref,idempotency_key
  ) VALUES (
    gen_random_uuid(),v_career_id,v_personnel_id,v_next_rank,'substantive',
    v_fixture.effective_tick+1,v_event_id,
    'BP07 disposable rank transition fixture; not a live promotion decision',
    'BP07:NPC-RANK-TRANSITION:NEXT'
  );

  UPDATE sw_runtime.state
  SET world_tick=v_fixture.effective_tick+1
  WHERE singleton=1 AND world_tick=v_fixture.effective_tick;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'could not advance disposable simulation tick to the new rank boundary';
  END IF;

  IF (SELECT count(*) FROM sw_police.career_current_rank
      WHERE career_id=v_career_id AND rank_code=v_next_rank)<>1
     OR (SELECT count(*) FROM sw_police.career_current_rank
         WHERE career_id=v_career_id AND rank_code='CONSTABLE')<>0 THEN
    RAISE EXCEPTION 'current-rank reader did not switch at the exclusive closure boundary';
  END IF;

  -- A substantive-rank transition must not silently transfer or rewrite the
  -- separately authorised position appointment.
  IF (SELECT count(*) FROM sw_police.career_current_post
      WHERE career_id=v_career_id
        AND position_appointment_id=v_position_appointment_id
        AND post_id=v_post_id AND position_id=v_position_id)<>1
     OR (SELECT count(*) FROM sw_police.career_post_appointment
         WHERE position_appointment_id=v_position_appointment_id
           AND career_id=v_career_id AND post_id=v_post_id
           AND position_id=v_position_id)<>1 THEN
    RAISE EXCEPTION 'substantive-rank transition unexpectedly changed the independently authorised post/position';
  END IF;

  IF has_function_privilege(
      'sw_game_readonly',
      'sw_police.close_npc_substantive_rank(uuid,bigint,text,text,text,text,text,text)',
      'EXECUTE')
     OR NOT has_function_privilege(
      'sw_game_command',
      'sw_police.close_npc_substantive_rank(uuid,bigint,text,text,text,text,text,text)',
      'EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.career_rank_assignment_closure','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.career_rank_assignment_closure','UPDATE') THEN
    RAISE EXCEPTION 'rank closure writer or append-only ledger privileges are not correctly scoped';
  END IF;
END
$bp07_rank_transition$;

SELECT 'BP07 immutable NPC substantive-rank closure, replay, history and next-rank boundary passed' AS result;
