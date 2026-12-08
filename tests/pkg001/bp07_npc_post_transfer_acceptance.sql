-- CAREER-042 integrated post-abolition acceptance extends the controlled transfer path.
-- CAREER-038 asserts deterministic view-backed rank/post projections at the same effective tick.
\set ON_ERROR_STOP on
DO $bp07_npc_transfer$
DECLARE
  v_fixture sw_test.bp07_npc_post_concurrency_fixture%ROWTYPE;
  v_old sw_police.career_post_appointment%ROWTYPE;
  v_new sw_police.career_post_appointment%ROWTYPE;
  v_destination text;
  v_abolition_destination text;
  v_tick bigint;
  v_new_id uuid;
  v_replay uuid;
  v_successor_personnel uuid;
  v_successor_appointment uuid;
  v_abolished_appointment uuid;
  v_abolition_replay uuid;
  v_abolition_rejected boolean;
  v_rank_projection_first text;
  v_rank_projection_second text;
  v_post_projection_first text;
  v_post_projection_second text;
  v_projection_views integer;
  v_rank_count_before integer;
BEGIN
  SELECT * INTO STRICT v_fixture FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY';
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  -- The preceding post-vacating acceptance already vacated the retry NPC.
  -- Select the still-active winner of the competing-claim test as this transfer source.
  SELECT cpa.* INTO STRICT v_old
  FROM sw_police.career_post_appointment cpa
  JOIN sw_police.career_current_post cp
    ON cp.position_appointment_id=cpa.position_appointment_id
  WHERE cpa.personnel_id IN (
    v_fixture.compete_personnel_a,v_fixture.compete_personnel_b
  )
  ORDER BY cpa.position_appointment_id
  LIMIT 1;

  SELECT count(*)::integer INTO v_rank_count_before
  FROM sw_police.career_rank_assignment WHERE career_id=v_old.career_id;

  -- Move from Patrol into Traffic: different operational unit and compatible
  -- constable-level sworn position, so both unit membership histories are exercised.
  SELECT ap.post_id INTO STRICT v_destination
  FROM sw_police.authorised_post ap
  WHERE ap.position_id='SWPS-POS-TRAFFIC'
    AND ap.component_id='SWPS-UNIT-TRAFFIC'
    AND ap.post_status='vacant'
    AND ap.authorised_tick<=v_tick+1
    AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,v_tick+1,NULL)='vacant'
  ORDER BY ap.post_id LIMIT 1;

  v_new_id:=sw_police.transfer_npc_between_authorised_posts(
    v_old.position_appointment_id,v_destination,v_tick+1,
    'test:bp07-npc-transfer','test:bp07-npc-transfer-authority',
    'Disposable acceptance: NPC transfers to another authorised Patrol post',
    'BP07:NPC-TRANSFER:ACCEPTANCE','bp07-npc-transfer-acceptance-0001'
  );
  v_replay:=sw_police.transfer_npc_between_authorised_posts(
    v_old.position_appointment_id,v_destination,v_tick+1,
    'test:bp07-npc-transfer','test:bp07-npc-transfer-authority',
    'Disposable acceptance: NPC transfers to another authorised Patrol post',
    'BP07:NPC-TRANSFER:ACCEPTANCE','bp07-npc-transfer-acceptance-0001'
  );
  IF v_new_id<>v_replay THEN RAISE EXCEPTION 'NPC transfer exact replay returned a different appointment'; END IF;

  SELECT * INTO STRICT v_new FROM sw_police.career_post_appointment
  WHERE position_appointment_id=v_new_id;
  IF v_new.career_id<>v_old.career_id OR v_new.personnel_id<>v_old.personnel_id
     OR v_new.post_id<>v_destination OR v_new.position_id<>'SWPS-POS-TRAFFIC' OR v_new.effective_from_tick<>v_tick+1
     OR v_new.appointment_type<>'substantive' THEN
    RAISE EXCEPTION 'NPC transfer destination appointment does not preserve career/personnel or effective date';
  END IF;
  IF (SELECT count(*) FROM sw_police.unit_membership oldm
      JOIN sw_police.unit_membership newm
        ON newm.position_appointment_id=v_new_id
      WHERE oldm.position_appointment_id=v_old.position_appointment_id
        AND oldm.unit_id='SWPS-UNIT-PATROL'
        AND newm.unit_id='SWPS-UNIT-TRAFFIC'
        AND oldm.unit_id<>newm.unit_id)<>1
     OR (SELECT count(*) FROM sw_core.simulation_event se
         JOIN sw_core.event_type et ON et.event_type_id=se.event_type_id
         WHERE se.idempotency_key='bp07-npc-transfer-acceptance-0001'
           AND et.event_code='CAREER_POST_TRANSFERRED')<>1 THEN
    RAISE EXCEPTION 'NPC transfer must record the distinct transfer event and hand over between different units';
  END IF;

  IF (SELECT count(*) FROM sw_police.career_event
      WHERE event_kind='post_vacated'
        AND source_ref='BP07:post-vacated:'||v_old.position_appointment_id::text
        AND effective_tick=v_tick+1)<>1
     OR (SELECT count(*) FROM sw_police.career_post_appointment
         WHERE idempotency_key='bp07-npc-transfer-acceptance-0001:APPOINT')<>1
     OR (SELECT count(*) FROM sw_police.unit_membership
         WHERE position_appointment_id=v_old.position_appointment_id
           AND actual_end_tick=v_tick)<>1
     OR (SELECT count(*) FROM sw_police.unit_membership
         WHERE position_appointment_id=v_new_id
           AND effective_from_tick=v_tick+1)<>1 THEN
    RAISE EXCEPTION 'NPC transfer must close old membership and create destination membership exactly once';
  END IF;

  IF (SELECT count(*) FROM sw_police.career_rank_assignment
      WHERE career_id=v_old.career_id)<>v_rank_count_before THEN
    RAISE EXCEPTION 'NPC transfer unexpectedly added or removed rank-history records';
  END IF;
  IF (SELECT count(*) FROM sw_police.career_current_rank
      WHERE career_id=v_old.career_id)<>1 THEN
    RAISE EXCEPTION 'NPC transfer must preserve exactly one substantive current rank';
  END IF;

  UPDATE sw_runtime.state SET world_tick=v_tick+1
  WHERE singleton=1 AND world_tick=v_tick;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not advance disposable runtime to transfer boundary'; END IF;

  IF NOT EXISTS (SELECT 1 FROM sw_police.career_current_post
                 WHERE career_id=v_old.career_id
                   AND position_appointment_id=v_new_id)
     OR sw_police.authorised_post_occupancy_at_tick(v_old.post_id,v_tick+1,NULL)<>'vacant'
     OR sw_police.authorised_post_occupancy_at_tick(v_destination,v_tick+1,NULL)<>'filled' THEN
    RAISE EXCEPTION 'NPC transfer must atomically switch current post and both post occupancy projections';
  END IF;

  -- A later NPC must be able to occupy the vacated source post. The
  -- concurrency fixture leaves exactly one of its two competing NPCs unappointed.
  SELECT candidate.personnel_id INTO STRICT v_successor_personnel
  FROM (VALUES (v_fixture.compete_personnel_a),(v_fixture.compete_personnel_b)) candidate(personnel_id)
  WHERE NOT EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment prior
    WHERE prior.personnel_id=candidate.personnel_id
      AND prior.appointment_type='substantive'
      AND prior.effective_from_tick<=v_tick+1
      AND (prior.effective_to_tick IS NULL OR prior.effective_to_tick>=v_tick+1)
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.career_event vacated
        WHERE vacated.event_kind='post_vacated'
          AND vacated.source_ref='BP07:post-vacated:'||prior.position_appointment_id::text
          AND vacated.effective_tick<=v_tick+1
      )
  )
  ORDER BY candidate.personnel_id LIMIT 1;

  v_successor_appointment:=sw_police.appoint_npc_to_authorised_post(
    v_successor_personnel,v_old.post_id,'substantive',v_tick+1,
    'test:bp07-post-successor','test:bp07-post-successor-authority',
    'Disposable acceptance: successor occupies the vacated Patrol post',
    'BP07:NPC-TRANSFER:SOURCE-SUCCESSOR',
    'bp07-npc-transfer-source-successor-0001'
  );
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE position_appointment_id=v_successor_appointment
      AND post_id=v_old.post_id AND personnel_id=v_successor_personnel
  ) OR sw_police.authorised_post_occupancy_at_tick(v_old.post_id,v_tick+1,NULL)<>'filled' THEN
    RAISE EXCEPTION 'a vacated source post must accept a successor at the effective tick';
  END IF;

  IF has_function_privilege(
       'sw_game_readonly',
       'sw_police.transfer_npc_between_authorised_posts(uuid,text,bigint,text,text,text,text,text)',
       'EXECUTE')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_police.transfer_npc_between_authorised_posts(uuid,text,bigint,text,text,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'NPC transfer writer privileges are incorrectly scoped';
  END IF;

  -- CAREER-042: move the incumbent to another same-position vacancy before
  -- abolishing the now-vacant authorised post. Rank and career are retained.
  SELECT ap.post_id INTO STRICT v_abolition_destination
  FROM sw_police.authorised_post ap
  WHERE ap.position_id='SWPS-POS-TRAFFIC'
    AND ap.component_id='SWPS-UNIT-TRAFFIC'
    AND ap.post_id<>v_destination
    AND ap.post_status='vacant'
    AND ap.authorised_tick<=v_tick+2
    AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,v_tick+2,NULL)='vacant'
  ORDER BY ap.post_id LIMIT 1;

  v_abolished_appointment:=sw_police.abolish_occupied_npc_authorised_post(
    v_new_id,v_abolition_destination,v_tick+2,
    'test:bp07-post-abolition','test:bp07-post-abolition-authority',
    'Disposable acceptance: transfer the incumbent before abolishing the occupied authorised post',
    'BP07:NPC-POST-ABOLITION:ACCEPTANCE','bp07-npc-post-abolition-acceptance-0001'
  );
  v_abolition_replay:=sw_police.abolish_occupied_npc_authorised_post(
    v_new_id,v_abolition_destination,v_tick+2,
    'test:bp07-post-abolition','test:bp07-post-abolition-authority',
    'Disposable acceptance: transfer the incumbent before abolishing the occupied authorised post',
    'BP07:NPC-POST-ABOLITION:ACCEPTANCE','bp07-npc-post-abolition-acceptance-0001'
  );
  UPDATE sw_runtime.state SET world_tick=v_tick+2
  WHERE singleton=1 AND world_tick=v_tick+1;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not advance to occupied-post abolition boundary'; END IF;
  IF v_abolished_appointment<>v_abolition_replay
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.career_current_post
       WHERE career_id=v_old.career_id
         AND position_appointment_id=v_abolished_appointment
         AND post_id=v_abolition_destination
     )
     OR (SELECT post_status FROM sw_police.authorised_post WHERE post_id=v_destination)<>'abolished'
     OR sw_police.authorised_post_occupancy_at_tick(v_destination,v_tick+2,NULL)<>'abolished'
     OR sw_police.authorised_post_occupancy_at_tick(v_abolition_destination,v_tick+2,NULL)<>'filled'
     OR (SELECT count(*) FROM sw_police.authorised_post_event
         WHERE post_id=v_destination AND event_code='abolished'
           AND source_ref='BP07:NPC-POST-ABOLITION:ACCEPTANCE:ABOLISHED')<>1
     OR (SELECT count(*) FROM sw_police.career_current_rank
         WHERE career_id=v_old.career_id)<>1
     OR EXISTS(
       SELECT 1 FROM sw_police.unit_membership
       WHERE position_appointment_id=v_new_id AND actual_end_tick IS NULL
     )
     OR (SELECT count(*) FROM sw_police.unit_membership
         WHERE position_appointment_id=v_abolished_appointment
           AND unit_id='SWPS-UNIT-TRAFFIC'
           AND effective_from_tick=v_tick+2)<>1 THEN
    RAISE EXCEPTION 'CAREER-042 occupied-post abolition did not preserve rank/career and hand over BP08 membership';
  END IF;

  -- CAREER-038: both current projections are ordinary views over append-only
  -- rank/post history. There is no mutable cache to rebuild; each read recomputes
  -- from the source ledger, and repeated reads at the same tick must be identical.
  SELECT count(*) INTO v_projection_views
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='sw_police'
    AND c.relname IN ('career_current_rank','career_current_post')
    AND c.relkind='v';
  IF v_projection_views<>2
     OR position('career_rank_assignment' IN pg_get_viewdef('sw_police.career_current_rank'::regclass,true))=0
     OR position('career_post_appointment' IN pg_get_viewdef('sw_police.career_current_post'::regclass,true))=0
     OR position('career_event' IN pg_get_viewdef('sw_police.career_current_post'::regclass,true))=0 THEN
    RAISE EXCEPTION 'career projections are not rebuildable view-backed reads over immutable source history';
  END IF;
  SELECT rank_code||':'||assignment_type||':'||effective_from_tick::text
  INTO STRICT v_rank_projection_first
  FROM sw_police.career_current_rank WHERE career_id=v_old.career_id;
  SELECT rank_code||':'||assignment_type||':'||effective_from_tick::text
  INTO STRICT v_rank_projection_second
  FROM sw_police.career_current_rank WHERE career_id=v_old.career_id;
  SELECT post_id||':'||effective_from_tick::text
  INTO STRICT v_post_projection_first
  FROM sw_police.career_current_post WHERE career_id=v_old.career_id;
  SELECT post_id||':'||effective_from_tick::text
  INTO STRICT v_post_projection_second
  FROM sw_police.career_current_post WHERE career_id=v_old.career_id;
  IF v_rank_projection_first<>v_rank_projection_second
     OR v_post_projection_first<>v_post_projection_second
     OR v_post_projection_first<>(v_abolition_destination||':'||(v_tick+2)::text) THEN
    RAISE EXCEPTION 'view-backed career projections are not deterministic after immutable rank/post event history changes';
  END IF;

  v_abolition_rejected:=false;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_fixture.retry_personnel_id,v_destination,'substantive',v_tick+3,
      'test:bp07-post-abolition-negative','test:bp07-post-abolition-authority',
      'An abolished post must never accept another appointment',
      'BP07:NPC-POST-ABOLITION:NEGATIVE','bp07-npc-post-abolition-negative-0001'
    );
    RAISE EXCEPTION 'abolished authorised post accepted a new NPC appointment';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='abolished authorised post accepted a new NPC appointment' THEN RAISE; END IF;
    v_abolition_rejected:=true;
  END;
  IF NOT v_abolition_rejected THEN
    RAISE EXCEPTION 'abolished authorised post was not protected against a new appointment';
  END IF;
END
$bp07_npc_transfer$;
SELECT 'BP07 NPC transfer, exact replay, immutable career/rank continuity and BP08 unit membership handover passed' AS result;
