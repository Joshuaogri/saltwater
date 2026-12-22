-- BP07 exact-boundary mandatory retirement coordinated with BP06 service history.
-- Only BP37-resolved, uninterrupted 35-year service readings may call this writer.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CAREER_ENDED','Police career ended through a recorded career transition')
ON CONFLICT(event_code) DO NOTHING;

-- An append-only career_ended event closes every post appointment in that
-- career at its effective tick without mutating immutable appointment rows.
CREATE OR REPLACE FUNCTION sw_police.authorised_post_occupancy_at_tick(
  p_post_id text,p_tick bigint,p_exclude_appointment_id uuid DEFAULT NULL
) RETURNS text
LANGUAGE sql STABLE
AS $bp07$
  SELECT CASE
    WHEN p.post_status IN ('frozen','abolished') THEN p.post_status
    WHEN EXISTS (
      SELECT 1
      FROM sw_police.career_post_appointment cpa
      WHERE cpa.post_id=p.post_id
        AND cpa.position_appointment_id IS DISTINCT FROM p_exclude_appointment_id
        AND cpa.effective_from_tick<=p_tick
        AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_tick)
        AND NOT EXISTS (
          SELECT 1 FROM sw_police.career_event ended
          WHERE ended.career_id=cpa.career_id
            AND ended.event_kind='career_ended'
            AND ended.effective_tick<=p_tick
        )
    ) THEN 'filled'
    ELSE 'vacant'
  END
  FROM sw_police.authorised_post p
  WHERE p.post_id=p_post_id
$bp07$;

CREATE FUNCTION sw_police.retire_career_at_tick(
  p_personnel_id uuid,
  p_expected_retirement_tick bigint,
  p_temporal_configuration_id text,
  p_temporal_configuration_version integer,
  p_source_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core,sw_people
AS $bp07$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_active_time sw_runtime.active_temporal_configuration%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_existing_attributes jsonb;
  v_post record;
  v_service_result integer;
  v_idempotency_key text;
BEGIN
  IF p_personnel_id IS NULL
     OR p_expected_retirement_tick IS NULL OR p_expected_retirement_tick<0
     OR p_temporal_configuration_id IS NULL
     OR length(btrim(p_temporal_configuration_id)) NOT BETWEEN 2 AND 80
     OR p_temporal_configuration_version IS NULL OR p_temporal_configuration_version<1
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 160
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'person, exact retirement tick, temporal configuration and bounded provenance are required';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'mandatory retirement requires the running, player-present game';
  END IF;
  IF v_runtime.world_tick<>p_expected_retirement_tick THEN
    RAISE EXCEPTION 'retirement must execute at the exact committed 35-year anniversary tick';
  END IF;

  SELECT * INTO STRICT v_active_time
  FROM sw_runtime.active_temporal_configuration
  WHERE singleton=1 FOR SHARE;
  IF v_active_time.configuration_id<>p_temporal_configuration_id
     OR v_active_time.configuration_version<>p_temporal_configuration_version THEN
    RAISE EXCEPTION 'BP37 temporal configuration changed after retirement was calculated';
  END IF;

  v_idempotency_key:='SW-BP07:RETIREMENT:'||p_source_ref;
  SELECT event_id,attributes INTO v_event_id,v_existing_attributes
  FROM sw_core.simulation_event
  WHERE idempotency_key=v_idempotency_key;
  IF FOUND THEN
    IF v_existing_attributes->>'personnel_id' IS DISTINCT FROM p_personnel_id::text
       OR v_existing_attributes->>'retirement_tick' IS DISTINCT FROM p_expected_retirement_tick::text
       OR v_existing_attributes->>'temporal_configuration_id' IS DISTINCT FROM p_temporal_configuration_id
       OR v_existing_attributes->>'temporal_configuration_version' IS DISTINCT FROM p_temporal_configuration_version::text
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.career_episode ce
         WHERE ce.personnel_id=p_personnel_id AND ce.career_status='ended'
       )
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.personnel_service_engagement se
         WHERE se.personnel_id=p_personnel_id AND se.is_primary
           AND se.service_state='retired' AND se.effective_to_tick=p_expected_retirement_tick
       ) THEN
      RAISE EXCEPTION 'retirement idempotency key is already associated with different or incomplete state';
    END IF;
    RETURN v_event_id;
  END IF;

  SELECT * INTO v_engagement
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=p_personnel_id AND is_primary
    AND personnel_category='sworn_officer'
    AND service_state IN ('active','probationary','leave','notice')
    AND effective_from_tick<=v_runtime.world_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=v_runtime.world_tick)
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'no eligible primary sworn-service engagement exists for retirement';
  END IF;

  SELECT * INTO v_career
  FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id AND career_status='active'
  ORDER BY started_tick DESC,career_id
  LIMIT 1
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'no active BP07 career episode exists for retirement';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.career_episode
    WHERE personnel_id=p_personnel_id AND career_status='active'
      AND career_id<>v_career.career_id
  ) THEN
    RAISE EXCEPTION 'multiple active BP07 career episodes prevent retirement';
  END IF;

  v_service_result:=sw_police.transition_personnel_service_engagement(
    v_engagement.appointment_id,'retired',p_source_ref||':service',
    'system:bp07-retirement',p_reason
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_ENDED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'personnel',p_source_ref,
    jsonb_build_object(
      'personnel_id',p_personnel_id,
      'career_id',v_career.career_id,
      'appointment_id',v_engagement.appointment_id,
      'retirement_tick',v_runtime.world_tick,
      'temporal_configuration_id',p_temporal_configuration_id,
      'temporal_configuration_version',p_temporal_configuration_version,
      'reason',p_reason
    ),
    v_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  UPDATE sw_police.career_episode
  SET career_status='ended'
  WHERE career_id=v_career.career_id AND career_status='active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP07 career episode changed before retirement could be recorded';
  END IF;

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,prior_stage,resulting_stage,
    prior_status,resulting_status,effective_tick,actor_ref,authority_ref,
    source_ref,reason
  ) VALUES (
    v_event_id,v_career.career_id,p_personnel_id,'career_ended',
    v_career.career_stage,v_career.career_stage,
    'active','ended',v_runtime.world_tick,'system:bp07-retirement',
    'BP07:mandatory-35-year-retirement',p_source_ref||':career',p_reason
  );

  -- End the BP08 unit membership created from each immutable post appointment.
  -- Without this, a retired NPC would still occupy an active unit-membership slot.
  UPDATE sw_police.unit_membership
  SET actual_end_tick=v_runtime.world_tick
  WHERE personnel_id=p_personnel_id
    AND actual_end_tick IS NULL
    AND position_appointment_id IN (
      SELECT position_appointment_id
      FROM sw_police.career_post_appointment
      WHERE career_id=v_career.career_id
    );

  -- The immutable career_ended event is the effective end boundary for every
  -- appointment in this career. Reconcile all filled posts only after it exists.
  FOR v_post IN
    SELECT p.post_id
    FROM sw_police.authorised_post p
    WHERE p.post_status='filled'
      AND EXISTS (
        SELECT 1 FROM sw_police.career_post_appointment cpa
        WHERE cpa.career_id=v_career.career_id
          AND cpa.post_id=p.post_id
      )
      AND sw_police.authorised_post_occupancy_at_tick(
        p.post_id,v_runtime.world_tick,NULL
      )='vacant'
    FOR UPDATE OF p
  LOOP
    UPDATE sw_police.authorised_post
    SET post_status='vacant'
    WHERE post_id=v_post.post_id AND post_status='filled';
    INSERT INTO sw_police.authorised_post_event(
      post_id,event_code,prior_status,new_status,effective_tick,
      source_ref,actor_ref,reason
    ) VALUES (
      v_post.post_id,'vacated','filled','vacant',v_runtime.world_tick,
      p_source_ref||':post-vacated:'||v_post.post_id,
      'system:bp07-retirement',
      'Authorised post vacated at the exact mandatory retirement boundary'
    );
  END LOOP;

  RETURN v_event_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.retire_career_at_tick(uuid,bigint,text,integer,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.retire_career_at_tick(uuid,bigint,text,integer,text,text) TO sw_game_command;

COMMENT ON FUNCTION sw_police.retire_career_at_tick(uuid,bigint,text,integer,text,text) IS
  'Atomically ends BP06 sworn service and BP07 career at the exact BP37-verified 35-year anniversary tick. Caller must supply the active temporal configuration; unresolved service-credit histories must not call this function.';

COMMIT;
