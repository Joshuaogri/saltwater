\set ON_ERROR_STOP on
DO $bp07_comparative_tie$
DECLARE
  v_fixture sw_test.bp07_npc_post_concurrency_fixture%ROWTYPE;
  v_tick bigint;
  v_rank text;
  v_people uuid[];
  v_person uuid;
  v_career uuid;
  v_target_rank text;
  v_snapshot uuid;
  v_snapshots uuid[]:='{}';
  v_candidate_refs jsonb:='[]'::jsonb;
  v_panel_record uuid;
  v_rejected boolean:=false;
  v_rank_count integer;
  v_decision_count integer;
  v_i integer:=0;
BEGIN
  SELECT * INTO STRICT v_fixture FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY';
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present;

  SELECT current_rank.rank_code INTO STRICT v_rank
  FROM unnest(ARRAY[
    v_fixture.retry_personnel_id,
    v_fixture.compete_personnel_a,
    v_fixture.compete_personnel_b
  ]) candidate(personnel_id)
  JOIN sw_police.career_current_rank current_rank
    ON current_rank.personnel_id=candidate.personnel_id
   AND current_rank.assignment_type='substantive'
  WHERE NOT EXISTS (
    SELECT 1 FROM sw_police.career_promotion_decision d
    WHERE d.personnel_id=candidate.personnel_id
      AND d.decision_tick>=v_tick-1
  )
  GROUP BY current_rank.rank_code
  HAVING count(*)>=2
  ORDER BY count(*) DESC,current_rank.rank_code
  LIMIT 1;

  SELECT array_agg(personnel_id ORDER BY personnel_id) INTO STRICT v_people
  FROM (
    SELECT candidate.personnel_id
    FROM unnest(ARRAY[
      v_fixture.retry_personnel_id,
      v_fixture.compete_personnel_a,
      v_fixture.compete_personnel_b
    ]) candidate(personnel_id)
    JOIN sw_police.career_current_rank current_rank
      ON current_rank.personnel_id=candidate.personnel_id
     AND current_rank.assignment_type='substantive'
     AND current_rank.rank_code=v_rank
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_police.career_promotion_decision d
      WHERE d.personnel_id=candidate.personnel_id
        AND d.decision_tick>=v_tick-1
    )
    ORDER BY candidate.personnel_id
    LIMIT 2
  ) tied;
  IF cardinality(v_people)<>2 THEN
    RAISE EXCEPTION 'tie acceptance requires two NPC candidates under the same published rank criteria';
  END IF;

  SELECT count(*) INTO v_rank_count
  FROM sw_police.career_rank_assignment
  WHERE personnel_id=ANY(v_people);

  FOREACH v_person IN ARRAY v_people LOOP
    v_i:=v_i+1;
    SELECT career_id INTO STRICT v_career
    FROM sw_police.career_episode
    WHERE personnel_id=v_person AND player_id IS NULL AND career_status='active';
    SELECT rd.rank_code INTO STRICT v_target_rank
    FROM sw_police.rank_definition rd
    JOIN sw_police.career_current_rank cr
      ON cr.rank_code=v_rank AND cr.career_id=v_career
    WHERE rd.rank_order>(
      SELECT rank_order FROM sw_police.rank_definition WHERE rank_code=v_rank
    )
    ORDER BY rd.rank_order LIMIT 1;

    v_snapshot:=sw_police.record_npc_eligibility_snapshot(
      v_person,v_target_rank,NULL,v_tick,'BP07-PROMOTION-POLICY-v1',
      '[{"criterion_code":"published_eligibility_gate","outcome":"met",
         "evidence_refs":["BP07:TIE:SHARED-PUBLISHED-CRITERIA"],
         "reason":"Candidates meet the same published gate; the Board records no invented comparative score."}]'::jsonb,
      'simulation:board-of-promotions','BP07:BOARD-OF-PROMOTIONS',
      'Equal under the published criteria; tie is deferred rather than broken by an invented rule',
      'BP07:TIE:ELIGIBILITY:'||v_person::text,
      'bp07-tie-eligibility-'||v_person::text
    );
    v_snapshots:=array_append(v_snapshots,v_snapshot);
    v_candidate_refs:=v_candidate_refs||jsonb_build_array('personnel:'||v_person::text);
  END LOOP;

  v_panel_record:=sw_police.record_career_promotion_panel_record(
    v_snapshots[1],'comparative_tie_deferred',
    jsonb_build_object(
      'tie_id','BP07:TIE:'||v_snapshots[1]::text,
      'eligibility_snapshot_ids',to_jsonb(v_snapshots),
      'candidate_refs',v_candidate_refs,
      'policy_version_ref','BP07-PROMOTION-POLICY-v1',
      'published_criteria_refs',jsonb_build_array('BP07:POLICY:PUBLISHED-CRITERIA:v1'),
      'status','deferred',
      'outcome','no_candidate_selected',
      'automatic_scoring',false,
      'automatic_tie_break',false,
      'reason','No material distinction exists under the published criteria. Defer both candidates until new evidence or a newly approved prospective criterion exists.'
    ),
    'simulation:board-of-promotions','BP07:BOARD-OF-PROMOTIONS',
    'A genuine tie is deferred; no age, service length, quota, random choice or invented score is used',
    'BP07:TIE:DEFERRED:'||v_snapshots[1]::text,
    'bp07-tie-deferred-'||v_snapshots[1]::text
  );

  -- An unresolved tie must be rejected before the general Board-proceeding gate;
  -- this proves no approval can bypass the published-criteria deferral.
  BEGIN
    PERFORM sw_police.record_npc_promotion_board_decision(
      v_snapshots[1],'approved','BP07-PROMOTION-POLICY-v1',v_tick+1,
      'simulation:board-of-promotions','BP07:BOARD-OF-PROMOTIONS',
      'Attempted approval while published-criteria tie remains deferred',
      'BP07:TIE:ILLEGAL-APPROVAL:'||v_snapshots[1]::text,
      'bp07-tie-illegal-approval-'||v_snapshots[1]::text
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%tie remains unresolved%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'promotion approval bypassed the unresolved comparative tie deferral';
  END IF;

  SELECT count(*) INTO v_decision_count
  FROM sw_police.career_promotion_decision
  WHERE eligibility_snapshot_id=ANY(v_snapshots);
  IF v_decision_count<>0
     OR (SELECT count(*) FROM sw_police.career_rank_assignment
         WHERE personnel_id=ANY(v_people))<>v_rank_count THEN
    RAISE EXCEPTION 'tie deferral created a promotion decision or changed substantive rank';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.career_promotion_panel_record
    WHERE panel_record_id=v_panel_record
      AND record_type='comparative_tie_deferred'
      AND record_content->>'status'='deferred'
      AND record_content->>'automatic_scoring'='false'
      AND record_content->>'automatic_tie_break'='false'
  ) THEN
    RAISE EXCEPTION 'comparative tie deferral evidence was not recorded';
  END IF;
END
$bp07_comparative_tie$;

SELECT 'BP07 published-criteria tie is deferred, no automatic tie-break or rank change occurs, and approval is blocked until a new eligibility snapshot' AS result;
