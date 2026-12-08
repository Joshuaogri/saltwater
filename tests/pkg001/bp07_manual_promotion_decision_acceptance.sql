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
  v_authority text;
  v_board_record uuid;
  v_board_content jsonb;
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

  -- The NPC Director convenes the five-member Board and records its validated
  -- proceeding in the existing confidential BP42 panel ledger.
  v_authority:='BP07:BOARD:AUTH:'||gen_random_uuid()::text;
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES(
    v_authority||':GRANT','npc-director:governance','simulation:board-of-promotions',
    'BP07_PROMOTION_BOARD_DECIDE','BP07_PROMOTION_BOARD_DECIDE',
    'promotion_board','SW-BP07-BOARD-001',v_tick,v_authority,v_authority||':GRANT'
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES(
    v_authority,'BP07_PROMOTION_BOARD_DECIDE','approved','npc-director:policy',
    'simulation:board-of-promotions',v_authority||':GRANT',
    'promotion_board','SW-BP07-BOARD-001',v_tick,
    'NPC Director authority for the five-member promotion Board proceeding',
    v_authority||':SOURCE',v_authority||':IDEMPOTENCY'
  );

  v_board_content:=jsonb_build_object(
    'record_type','board_proceeding',
    'eligibility_snapshot_id',v_snapshot,
    'candidate_personnel_id',v_personnel,
    'candidate_ref','npc:personnel:'||v_personnel::text,
    'board_ref','SW-BP07-BOARD-001',
    'meeting_ref','SW-BP07-MEETING-001',
    'policy_version_ref','BP07-PROMOTION-POLICY-v1',
    'assessment_start_tick',v_tick+1,
    'meeting_tick',v_tick+1,
    'chair_ref','npc:board-chair',
    'voting_members',jsonb_build_array(
      'npc:board-chair','npc:board-member-1','npc:board-member-2',
      'npc:board-member-3','npc:board-member-4'
    ),
    'member_appointments',jsonb_build_array(
      jsonb_build_object('member_ref','npc:board-chair','substantive_rank_order',8,
        'police_chief_rank_order',9,'appointment_start_tick',greatest(0,v_tick-1),
        'appointment_end_tick',v_tick+100,'renewal_count',0,'unit_ref','command',
        'expertise',jsonb_build_array('command','professional'),'serving',true,'substantive',true),
      jsonb_build_object('member_ref','npc:board-member-1','substantive_rank_order',7,
        'police_chief_rank_order',9,'appointment_start_tick',greatest(0,v_tick-1),
        'appointment_end_tick',v_tick+100,'renewal_count',0,'unit_ref','operations-a',
        'expertise',jsonb_build_array('operational'),'serving',true,'substantive',true),
      jsonb_build_object('member_ref','npc:board-member-2','substantive_rank_order',7,
        'police_chief_rank_order',9,'appointment_start_tick',greatest(0,v_tick-1),
        'appointment_end_tick',v_tick+100,'renewal_count',0,'unit_ref','professional-a',
        'expertise',jsonb_build_array('professional'),'serving',true,'substantive',true),
      jsonb_build_object('member_ref','npc:board-member-3','substantive_rank_order',6,
        'police_chief_rank_order',9,'appointment_start_tick',greatest(0,v_tick-1),
        'appointment_end_tick',v_tick+100,'renewal_count',0,'unit_ref','operations-b',
        'expertise',jsonb_build_array('operational'),'serving',true,'substantive',true),
      jsonb_build_object('member_ref','npc:board-member-4','substantive_rank_order',6,
        'police_chief_rank_order',9,'appointment_start_tick',greatest(0,v_tick-1),
        'appointment_end_tick',v_tick+100,'renewal_count',1,'unit_ref','command-b',
        'expertise',jsonb_build_array('command'),'serving',true,'substantive',true)
    ),
    'secretary_ref','npc:board-secretary',
    'adviser_refs',jsonb_build_array('npc:legal-adviser'),
    'attendance_refs',jsonb_build_array(
      'npc:board-chair','npc:board-member-1','npc:board-member-2',
      'npc:board-member-3','npc:board-member-4'
    ),
    'conflicts','[]'::jsonb,
    'recused_refs','[]'::jsonb,
    'quorum',5,
    'criteria',jsonb_build_array(jsonb_build_object(
      'criterion_code','board_assessment',
      'policy_version_ref','BP07-PROMOTION-POLICY-v1',
      'published_tick',v_tick,
      'description','Evidence-backed Board assessment under the published policy'
    )),
    'candidate_decisions',jsonb_build_array(jsonb_build_object(
      'candidate_ref','npc:personnel:'||v_personnel::text,
      'decision','approved',
      'reasons_by_criterion',jsonb_build_object(
        'board_assessment','The Board finds the candidate meets the published criterion on verified evidence'
      ),
      'evidence_refs',jsonb_build_array('BP07:MANUAL-BOARD:FIXTURE')
    )),
    'candidate_fairness_records',jsonb_build_array(jsonb_build_object(
      'candidate_ref','npc:personnel:'||v_personnel::text,
      'personnel_id',v_personnel,
      'mandatory_gates_met',true,
      'notice_tick',v_tick,
      'representation_deadline_tick',v_tick+1,
      'response_status','submitted',
      'representation_refs',jsonb_build_array('BP07:MANUAL-BOARD:REPRESENTATION'),
      'factual_correction_refs',jsonb_build_array(),
      'accessibility_arrangement_ref',NULL,
      'evidence',jsonb_build_array(jsonb_build_object(
        'evidence_ref','BP07:MANUAL-BOARD:FIXTURE','source_owner','BP31',
        'verified',true,'final',true,'relevant',true,'permitted_for_promotion',true,
        'protected_or_irrelevant_personal_data',false
      ))
    )),
    'votes',jsonb_build_array(jsonb_build_object(
      'candidate_ref','npc:personnel:'||v_personnel::text,
      'member_votes',jsonb_build_object(
        'npc:board-chair','approve','npc:board-member-1','approve',
        'npc:board-member-2','approve','npc:board-member-3','not_approve',
        'npc:board-member-4','approve'
      )
    )),
    'npc_response_silence_is_consent',false,
    'automatic_scoring',false,
    'automatic_quota',false,
    'chair_casting_vote',false
  );

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_career_promotion_panel_record(
      v_snapshot,'board_proceeding',
      v_board_content||jsonb_build_object('voting_members',jsonb_build_array('npc:board-chair')),
      'simulation:board-of-promotions',v_authority,
      'Invalid four-member Board composition must be rejected',
      'BP07:MANUAL-BOARD:INVALID','bp07-manual-board-invalid-0001'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'BP07 accepted a Board proceeding without five distinct voting members';
  END IF;

  v_board_record:=sw_police.record_career_promotion_panel_record(
    v_snapshot,'board_proceeding',v_board_content,
    'simulation:board-of-promotions',v_authority,
    'Five-member NPC Board with quorum, published criteria, fairness record and reasoned vote',
    'BP07:MANUAL-BOARD:PROCEEDING','bp07-manual-board-proceeding-0001'
  );

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_npc_promotion_board_decision(
      v_snapshot,'approved','BP07-PROMOTION-POLICY-v1',v_tick+1,
      'simulation:board-of-promotions',v_authority,
      'A promotion decision without a validated Board proceeding must be rejected',
      'BP07:MANUAL-PROMOTION:NO-BOARD','bp07-manual-promotion-no-board-0001'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'BP07 allowed an NPC promotion decision without a validated Board proceeding';
  END IF;

  v_decision:=sw_police.record_npc_promotion_board_decision(
    v_snapshot,'approved','BP07-PROMOTION-POLICY-v1',v_tick+1,
    'simulation:board-of-promotions',v_authority,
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
