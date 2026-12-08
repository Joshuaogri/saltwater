\set ON_ERROR_STOP on
DO $bp07_player_decline$
DECLARE
  v_fixture sw_test.bp07_npc_post_concurrency_fixture%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_player_id uuid:=gen_random_uuid();
  v_principal_id uuid:=gen_random_uuid();
  v_session_id uuid:=gen_random_uuid();
  v_policy text;
  v_current_rank text;
  v_target_rank text;
  v_tick bigint;
  v_decision uuid;
  v_post_before text;
  v_post_after text;
BEGIN
  -- Bind a disposable player identity to an established NPC officer. This
  -- mirrors the canonical player/person binding without creating a duplicate
  -- personnel career or mutating the NPC's existing rank history.
  SELECT * INTO STRICT v_fixture
  FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY';
  SELECT * INTO STRICT v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=v_fixture.retry_personnel_id;
  SELECT * INTO STRICT v_career
  FROM sw_police.career_episode
  WHERE personnel_id=v_personnel.personnel_id AND career_status='active'
  ORDER BY episode_no DESC LIMIT 1;

  INSERT INTO sw_player.profile(player_id,display_name)
  VALUES(v_player_id,'BP07 Promotion Decline Test Player');
  INSERT INTO sw_auth.principal(
    principal_id,issuer,subject,principal_kind,status,person_id
  ) VALUES(
    v_principal_id,'saltwater-test','bp07-promotion-decline-player',
    'player','active',v_personnel.person_id
  );
  INSERT INTO sw_player.identity_binding(
    principal_id,player_id,person_id,source_code
  ) VALUES(
    v_principal_id,v_player_id,v_personnel.person_id,'accepted_recruit_career'
  );

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT policy_version INTO v_policy FROM sw_auth.policy_version WHERE active;
  IF NOT FOUND THEN
    v_policy:='BP07-PLAYER-DECLINE-TEST-v1';
    INSERT INTO sw_auth.policy_version(policy_version,description,active)
    VALUES(v_policy,'Disposable player promotion-decline acceptance policy',true);
  END IF;

  SELECT rank_code INTO STRICT v_current_rank
  FROM sw_police.career_current_rank
  WHERE career_id=v_career.career_id AND assignment_type='substantive';
  SELECT rd.rank_code INTO STRICT v_target_rank
  FROM sw_police.rank_definition rd
  JOIN sw_police.rank_definition current_rank ON current_rank.rank_code=v_current_rank
  WHERE rd.rank_order>current_rank.rank_order
  ORDER BY rd.rank_order LIMIT 1;

  INSERT INTO sw_auth.session(
    session_id,principal_id,credential_digest,status,issued_at,expires_at,
    active_person_id,policy_version
  ) VALUES(
    v_session_id,v_principal_id,gen_random_bytes(32),'active',
    clock_timestamp(),clock_timestamp()+interval '1 hour',
    v_personnel.person_id,v_policy
  );

  SELECT post_id INTO v_post_before
  FROM sw_police.career_current_post WHERE career_id=v_career.career_id;
  v_decision:=sw_police.record_player_promotion_decline(
    v_session_id,v_target_rank,v_policy,'player:self',
    'I decline this promotion offer; I wish to remain in my current role.',
    'BP07:PLAYER-DECLINE:ACCEPTANCE','bp07-player-decline-acceptance-0001'
  );

  IF sw_police.record_player_promotion_decline(
    v_session_id,v_target_rank,v_policy,'player:self',
    'I decline this promotion offer; I wish to remain in my current role.',
    'BP07:PLAYER-DECLINE:ACCEPTANCE','bp07-player-decline-acceptance-0001'
  )<>v_decision THEN
    RAISE EXCEPTION 'player promotion decline replay did not return the original decision';
  END IF;

  SELECT post_id INTO v_post_after
  FROM sw_police.career_current_post WHERE career_id=v_career.career_id;
  IF (SELECT count(*) FROM sw_police.career_promotion_decision
      WHERE promotion_decision_id=v_decision
        AND player_id=v_player_id
        AND decision_code='player_declined'
        AND authority_ref='player:self')<>1
     OR (SELECT count(*) FROM sw_police.career_current_rank
         WHERE career_id=v_career.career_id AND rank_code=v_current_rank)<>1
     OR v_post_after IS DISTINCT FROM v_post_before
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.career_episode
       WHERE career_id=v_career.career_id AND career_status='active'
     )
     OR NOT EXISTS(
       SELECT 1 FROM sw_core.simulation_event
       WHERE idempotency_key='bp07-player-decline-acceptance-0001'
         AND attributes->>'no_adverse_inference'='true'
         AND attributes->>'career_continues'='true'
         AND attributes->>'rank_or_post_changed'='false'
     ) THEN
    RAISE EXCEPTION 'player decline changed rank/post/career or failed to record no-adverse-inference outcome';
  END IF;

  IF NOT has_function_privilege(
       'sw_game_command',
       'sw_police.record_player_promotion_decline(uuid,text,text,text,text,text,text)',
       'EXECUTE')
     OR has_function_privilege(
       'sw_game_readonly',
       'sw_police.record_player_promotion_decline(uuid,text,text,text,text,text,text)',
       'EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.career_promotion_decision','INSERT') THEN
    RAISE EXCEPTION 'player decline command or decision ledger privileges are incorrectly scoped';
  END IF;
END
$bp07_player_decline$;

SELECT 'BP07 player promotion decline, idempotent replay, no adverse inference and unchanged career/rank/post passed' AS result;
