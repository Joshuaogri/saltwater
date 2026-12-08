\set ON_ERROR_STOP on
DO $bp07_manual_promotion$
DECLARE
  v_fixture sw_test.bp07_npc_post_concurrency_fixture%ROWTYPE;
  v_personnel uuid;
  v_career uuid;
  v_current_rank text;
  v_target_rank text;
  v_target_order smallint;
  v_tick bigint;
  v_snapshot uuid;
  v_decision uuid;
  v_rejected boolean:=false;
  v_count integer;
  v_post_before text;
  v_post_after text;
  v_position_id text;
  v_person_id integer;
  v_event_type smallint;
  v_event_id bigint;
BEGIN
  SELECT * INTO STRICT v_fixture
  FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY';
  SELECT candidate.personnel_id INTO STRICT v_personnel
  FROM unnest(ARRAY[
    v_fixture.retry_personnel_id,
    v_fixture.compete_personnel_a,
    v_fixture.compete_personnel_b
  ]) AS candidate(personnel_id)
  WHERE EXISTS(
    SELECT 1 FROM sw_police.career_current_post current_post
    WHERE current_post.personnel_id=candidate.personnel_id
  )
  ORDER BY candidate.personnel_id
  LIMIT 1;
  SELECT post_id INTO STRICT v_post_before
  FROM sw_police.career_current_post WHERE personnel_id=v_personnel;
  SELECT position_id INTO STRICT v_position_id
  FROM sw_police.career_current_post WHERE personnel_id=v_personnel;
  SELECT person_id INTO STRICT v_person_id
  FROM sw_police.personnel WHERE personnel_id=v_personnel;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT career_id INTO STRICT v_career
  FROM sw_police.career_episode
  WHERE personnel_id=v_personnel AND player_id IS NULL AND career_status='active';
  SELECT rank_code INTO STRICT v_current_rank
  FROM sw_police.career_current_rank
  WHERE career_id=v_career AND assignment_type='substantive';
  SELECT rd.rank_code,rd.rank_order INTO STRICT v_target_rank,v_target_order
  FROM sw_police.rank_definition rd
  JOIN sw_police.rank_definition current_rank ON current_rank.rank_code=v_current_rank
  WHERE rd.rank_order>current_rank.rank_order
  ORDER BY rd.rank_order LIMIT 1;

  v_snapshot:=sw_police.record_npc_eligibility_snapshot(
    v_personnel,v_target_rank,NULL,v_tick,'BP07-PROMOTION-POLICY-v1',
    '[{"criterion_code":"board_assessment","outcome":"not_assessed",
       "evidence_refs":["BP07:MANUAL-BOARD:FIXTURE"],
       "reason":"The Board makes an explicit manual decision; no automatic score or threshold is inferred."}]'::jsonb,
    'simulation:board-of-promotions','BP07:BOARD-OF-PROMOTIONS',
    'Disposable manual Board decision fixture',
    'BP07:MANUAL-PROMOTION:ELIGIBILITY','bp07-manual-promotion-eligibility-0001'
  );

  BEGIN
    PERFORM sw_police.record_npc_promotion_board_decision(
      v_snapshot,'approved','BP07-PROMOTION-POLICY-v2',v_tick+1,
      'simulation:board-of-promotions','BP07:BOARD-OF-PROMOTIONS',
      'Mismatched policy version must be rejected',
      'BP07:MANUAL-PROMOTION:BAD-POLICY','bp07-manual-promotion-bad-policy-0001'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'promotion decision accepted a policy version different from its eligibility snapshot';
  END IF;

  v_decision:=sw_police.record_npc_promotion_board_decision(
    v_snapshot,'approved','BP07-PROMOTION-POLICY-v1',v_tick+1,
    'simulation:board-of-promotions','BP07:BOARD-OF-PROMOTIONS',
    'Board manually approves rank-only promotion; authorised post appointment remains separate',
    'BP07:MANUAL-PROMOTION:APPROVED','bp07-manual-promotion-approved-0001'
  );
  IF sw_police.record_npc_promotion_board_decision(
    v_snapshot,'approved','BP07-PROMOTION-POLICY-v1',v_tick+1,
    'simulation:board-of-promotions','BP07:BOARD-OF-PROMOTIONS',
    'Board manually approves rank-only promotion; authorised post appointment remains separate',
    'BP07:MANUAL-PROMOTION:APPROVED','bp07-manual-promotion-approved-0001'
  )<>v_decision THEN
    RAISE EXCEPTION 'manual promotion decision replay did not return the original decision';
  END IF;

  IF (SELECT count(*) FROM sw_police.career_current_rank
      WHERE career_id=v_career AND rank_code=v_current_rank)<>1
     OR (SELECT count(*) FROM sw_police.career_rank_assignment
         WHERE career_id=v_career AND rank_code=v_target_rank
           AND effective_from_tick=v_tick+1)<>1
     OR (SELECT count(*) FROM sw_police.career_promotion_decision
         WHERE promotion_decision_id=v_decision
           AND decision_code='approved'
           AND policy_version_ref='BP07-PROMOTION-POLICY-v1'
           AND effective_tick=v_tick+1)<>1 THEN
    RAISE EXCEPTION 'approved promotion was not recorded as a future-effective rank-only decision';
  END IF;

  SELECT post_id INTO STRICT v_post_after
  FROM sw_police.career_current_post WHERE personnel_id=v_personnel;
  IF v_post_after<>v_post_before OR EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE personnel_id=v_personnel AND effective_to_tick IS NULL
      AND effective_from_tick=v_tick+1
  ) THEN
    RAISE EXCEPTION 'rank-only promotion changed the existing post or created a new appointment';
  END IF;

  -- The separate post leg still requires a genuinely vacant authorised
  -- post. Attempting to bundle this promotion with the already occupied post
  -- must fail; the rank-only decision above remains valid.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_tick,'person',v_person_id,
    'BP07:MANUAL-PROMOTION:OCCUPIED-POST:EVENT',
    jsonb_build_object('fixture',true,'promotion_decision_id',v_decision),
    'BP07:MANUAL-PROMOTION:OCCUPIED-POST:EVENT'
  ) RETURNING event_id INTO v_event_id;
  v_rejected:=false;
  BEGIN
    INSERT INTO sw_police.career_post_appointment(
      position_appointment_id,career_id,personnel_id,post_id,position_id,
      appointment_type,effective_from_tick,source_event_id,authority_ref,idempotency_key
    ) VALUES(
      gen_random_uuid(),v_career,v_personnel,v_post_before,v_position_id,
      'substantive',v_tick,v_event_id,'BP07:BOARD-OF-PROMOTIONS',
      'BP07-MANUAL-PROMOTION-OCCUPIED-POST'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'bundled post appointment was allowed to claim an occupied authorised post';
  END IF;

  UPDATE sw_runtime.state SET world_tick=v_tick+1
  WHERE singleton=1 AND world_tick=v_tick;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not advance disposable tick to promotion effective boundary'; END IF;

  SELECT count(*) INTO v_count
  FROM sw_police.career_current_rank
  WHERE career_id=v_career AND rank_code=v_target_rank;
  IF v_count<>1 OR EXISTS(
    SELECT 1 FROM sw_police.career_current_rank
    WHERE career_id=v_career AND rank_code=v_current_rank
  ) THEN
    RAISE EXCEPTION 'current-rank reader did not apply the approved promotion at its future effective tick';
  END IF;

  IF has_function_privilege(
       'sw_game_readonly',
       'sw_police.record_npc_promotion_board_decision(uuid,text,text,bigint,text,text,text,text,text)',
       'EXECUTE')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_police.record_npc_promotion_board_decision(uuid,text,text,bigint,text,text,text,text,text)',
       'EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.career_promotion_decision','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.career_promotion_decision','UPDATE') THEN
    RAISE EXCEPTION 'manual promotion decision function and append-only table privileges are incorrect';
  END IF;
END
$bp07_manual_promotion$;

SELECT 'BP07 manual Board approval, policy-version lock, rank-only promotion and future-effective rank transition passed' AS result;
