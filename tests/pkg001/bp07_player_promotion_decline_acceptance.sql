\set ON_ERROR_STOP on
DO $bp07_player_decline$
DECLARE
  v_binding sw_player.identity_binding%ROWTYPE;
  v_principal sw_auth.principal%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_session uuid:=gen_random_uuid();
  v_policy text;
  v_current_rank text;
  v_target_rank text;
  v_tick bigint;
  v_event_type smallint;
  v_event_id bigint;
  v_decision uuid;
  v_post_before text;
  v_post_after text;
BEGIN
  SELECT binding.* INTO STRICT v_binding
  FROM sw_player.identity_binding binding
  JOIN sw_auth.principal principal
    ON principal.principal_id=binding.principal_id
   AND principal.person_id=binding.person_id
  WHERE principal.principal_kind='player' AND principal.status='active'
  ORDER BY binding.bound_at DESC LIMIT 1;
  SELECT * INTO STRICT v_principal
  FROM sw_auth.principal WHERE principal_id=v_binding.principal_id;
  SELECT * INTO STRICT v_personnel
  FROM sw_police.personnel
  WHERE person_id=v_binding.person_id;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT * INTO v_career
  FROM sw_police.career_episode
  WHERE personnel_id=v_personnel.personnel_id
    AND player_id=v_binding.player_id AND career_status='active'
  ORDER BY episode_no DESC LIMIT 1;
  IF NOT FOUND THEN
    SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES(
      v_event_type,clock_timestamp(),v_tick,'person',v_binding.person_id,
      'BP07:PLAYER-DECLINE:FIXTURE:CAREER',
      jsonb_build_object('fixture',true,'player_id',v_binding.player_id,
        'career_stage',CASE WHEN v_personnel.service_standing='recruit' THEN 'recruit' ELSE 'established' END),
      'BP07:PLAYER-DECLINE:FIXTURE:CAREER'
    ) RETURNING event_id INTO v_event_id;
    INSERT INTO sw_police.career_episode(
      career_id,player_id,personnel_id,episode_no,career_stage,career_status,
      started_tick,start_event_id
    ) VALUES(
      gen_random_uuid(),v_binding.player_id,v_personnel.personnel_id,
      coalesce((SELECT max(episode_no)+1 FROM sw_police.career_episode
                WHERE personnel_id=v_personnel.personnel_id),1),
      CASE WHEN v_personnel.service_standing='recruit' THEN 'recruit' ELSE 'established' END,
      'active',v_tick,v_event_id
    ) RETURNING * INTO v_career;
  END IF;
  SELECT policy_version INTO v_policy FROM sw_auth.policy_version WHERE active;
  IF NOT FOUND THEN
    v_policy:='BP07-PLAYER-DECLINE-TEST-v1';
    INSERT INTO sw_auth.policy_version(policy_version,description,active)
    VALUES(v_policy,'Disposable player promotion-decline acceptance policy',true);
  END IF;

  -- A disposable player career may not yet have a substantive rank. Seed the
  -- minimum existing rank only inside this isolated acceptance database.
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.career_current_rank
    WHERE career_id=v_career.career_id AND assignment_type='substantive'
  ) THEN
    SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES(
      v_event_type,clock_timestamp(),v_tick,'person',v_personnel.person_id,
      'BP07:PLAYER-DECLINE:FIXTURE:RANK',
      jsonb_build_object('rank_code','CONSTABLE','assignment_type','substantive','fixture',true),
      'BP07:PLAYER-DECLINE:FIXTURE:RANK'
    ) RETURNING event_id INTO v_event_id;
    INSERT INTO sw_police.career_rank_assignment(
      rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
      effective_from_tick,source_event_id,decision_ref,idempotency_key
    ) VALUES(
      gen_random_uuid(),v_career.career_id,v_personnel.personnel_id,
      'CONSTABLE','substantive',v_tick,v_event_id,
      'Disposable player promotion-decline fixture','BP07-PLAYER-DECLINE-FIXTURE-RANK'
    );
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
    v_session,v_principal.principal_id,gen_random_bytes(32),'active',
    clock_timestamp(),clock_timestamp()+interval '1 hour',
    v_binding.person_id,v_policy
  );

  SELECT post_id INTO v_post_before
  FROM sw_police.career_current_post WHERE career_id=v_career.career_id;
  v_decision:=sw_police.record_player_promotion_decline(
    v_session,v_target_rank,v_policy,'player:self',
    'I decline this promotion offer; I wish to remain in my current role.',
    'BP07:PLAYER-DECLINE:ACCEPTANCE','bp07-player-decline-acceptance-0001'
  );

  IF sw_police.record_player_promotion_decline(
    v_session,v_target_rank,v_policy,'player:self',
    'I decline this promotion offer; I wish to remain in my current role.',
    'BP07:PLAYER-DECLINE:ACCEPTANCE','bp07-player-decline-acceptance-0001'
  )<>v_decision THEN
    RAISE EXCEPTION 'player promotion decline replay did not return the original decision';
  END IF;

  SELECT post_id INTO v_post_after
  FROM sw_police.career_current_post WHERE career_id=v_career.career_id;
  IF (SELECT count(*) FROM sw_police.career_promotion_decision
      WHERE promotion_decision_id=v_decision
        AND player_id=v_binding.player_id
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
