\set ON_ERROR_STOP on
DO $bp07_npc_post_vacate$
DECLARE
  v_fixture sw_test.bp07_npc_post_concurrency_fixture%ROWTYPE;
  v_appointment sw_police.career_post_appointment%ROWTYPE;
  v_event_id bigint;
  v_replay bigint;
  v_tick bigint;
  v_rejected boolean:=false;
BEGIN
  SELECT * INTO STRICT v_fixture
  FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY';

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=true;
  SELECT * INTO STRICT v_appointment
  FROM sw_police.career_post_appointment
  WHERE idempotency_key='bp07-npc-post-concurrency-retry-0001';

  v_event_id:=sw_police.vacate_npc_authorised_post(
    v_appointment.position_appointment_id,v_tick+1,
    'test:bp07-post-vacate','test:bp07-post-vacate-authority',
    'Disposable acceptance: NPC transfers out of this post',
    'BP07:NPC-POST-VACATE:ACCEPTANCE',
    'bp07-npc-post-vacate-acceptance-0001'
  );
  v_replay:=sw_police.vacate_npc_authorised_post(
    v_appointment.position_appointment_id,v_tick+1,
    'test:bp07-post-vacate','test:bp07-post-vacate-authority',
    'Disposable acceptance: NPC transfers out of this post',
    'BP07:NPC-POST-VACATE:ACCEPTANCE',
    'bp07-npc-post-vacate-acceptance-0001'
  );
  IF v_event_id<>v_replay THEN
    RAISE EXCEPTION 'NPC post-vacating exact replay returned a different event';
  END IF;

  IF (SELECT count(*) FROM sw_police.career_event
      WHERE event_id=v_event_id AND event_kind='post_vacated'
        AND effective_tick=v_tick+1)<>1
     OR (SELECT count(*) FROM sw_core.simulation_event
         WHERE idempotency_key='bp07-npc-post-vacate-acceptance-0001')<>1
     OR (SELECT count(*) FROM sw_police.unit_membership
         WHERE position_appointment_id=v_appointment.position_appointment_id
           AND actual_end_tick=v_tick)<>1
     OR (SELECT count(*) FROM sw_police.career_post_appointment
         WHERE position_appointment_id=v_appointment.position_appointment_id
           AND effective_to_tick IS NULL)<>1 THEN
    RAISE EXCEPTION 'NPC post-vacating must append history, end unit membership and preserve immutable appointment';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.career_current_post
    WHERE career_id=v_appointment.career_id
      AND position_id=v_appointment.position_id
  ) THEN
    RAISE EXCEPTION 'future post-vacating must not take effect before its effective tick';
  END IF;

  UPDATE sw_runtime.state SET world_tick=v_tick+1
  WHERE singleton=true AND world_tick=v_tick;
  IF NOT FOUND THEN RAISE EXCEPTION 'could not advance disposable runtime to post-vacating boundary'; END IF;

  IF EXISTS (SELECT 1 FROM sw_police.career_current_post
             WHERE career_id=v_appointment.career_id)
     OR sw_police.authorised_post_occupancy_at_tick(
       v_appointment.post_id,v_tick+1,NULL
     )<>'vacant'
     OR (SELECT count(*) FROM sw_police.unit_membership
         WHERE position_appointment_id=v_appointment.position_appointment_id
           AND actual_end_tick>=v_tick+1)<>0 THEN
    RAISE EXCEPTION 'post, career-current-post or unit membership did not vacate at the effective boundary';
  END IF;

  IF (SELECT count(*) FROM sw_police.career_current_rank
      WHERE career_id=v_appointment.career_id)<>1 THEN
    RAISE EXCEPTION 'post-vacating must preserve the NPC substantive rank';
  END IF;

  BEGIN
    PERFORM sw_police.vacate_npc_authorised_post(
      v_appointment.position_appointment_id,v_tick+2,
      'test:bp07-post-vacate','test:bp07-post-vacate-authority',
      'Conflicting second vacating attempt','BP07:NPC-POST-VACATE:SECOND',
      'bp07-npc-post-vacate-second-0001'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'second post-vacating event was accepted'; END IF;

  IF has_function_privilege(
       'sw_game_readonly',
       'sw_police.vacate_npc_authorised_post(uuid,bigint,text,text,text,text,text)',
       'EXECUTE')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_police.vacate_npc_authorised_post(uuid,bigint,text,text,text,text,text)',
       'EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.career_event','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.unit_membership','UPDATE') THEN
    RAISE EXCEPTION 'NPC post-vacating writer and underlying ledger privileges are not correctly scoped';
  END IF;
END
$bp07_npc_post_vacate$;
SELECT 'BP07 controlled NPC post-vacating, exact replay, future boundary, immutable appointment and BP08 membership closure passed' AS result;
