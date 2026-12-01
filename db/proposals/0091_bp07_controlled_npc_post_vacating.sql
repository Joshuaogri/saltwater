-- BP07 controlled NPC post-vacating and BP08 membership lifecycle.
-- Ends an NPC's current post at the next simulation tick without ending the
-- career, changing substantive rank, or mutating immutable appointment history.
-- Disposable/source proposal only; never deploy to production Neon without approval.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CAREER_POST_VACATED','NPC career post appointment vacated at an effective simulation tick')
ON CONFLICT(event_code) DO NOTHING;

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
        AND NOT EXISTS (
          SELECT 1 FROM sw_police.career_event vacated
          WHERE vacated.event_kind='post_vacated'
            AND vacated.source_ref='BP07:post-vacated:'||cpa.position_appointment_id::text
            AND vacated.effective_tick<=p_tick
        )
    ) THEN 'filled'
    ELSE 'vacant'
  END
  FROM sw_police.authorised_post p
  WHERE p.post_id=p_post_id
$bp07$;

CREATE OR REPLACE VIEW sw_police.career_current_post AS
SELECT DISTINCT ON (cpa.career_id)
       cpa.career_id,cpa.personnel_id,cpa.post_id,cpa.position_id,
       cpa.appointment_type,cpa.effective_from_tick,cpa.source_event_id,cpa.authority_ref
FROM sw_police.career_post_appointment cpa
CROSS JOIN sw_runtime.state runtime
WHERE runtime.singleton=true
  AND cpa.effective_from_tick<=runtime.world_tick
  AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=runtime.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_police.career_event ended
    WHERE ended.career_id=cpa.career_id AND ended.event_kind='career_ended'
      AND ended.effective_tick<=runtime.world_tick
  )
  AND NOT EXISTS (
    SELECT 1 FROM sw_police.career_event vacated
    WHERE vacated.event_kind='post_vacated'
      AND vacated.source_ref='BP07:post-vacated:'||cpa.position_appointment_id::text
      AND vacated.effective_tick<=runtime.world_tick
  )
ORDER BY cpa.career_id,cpa.effective_from_tick DESC,cpa.position_appointment_id;

CREATE OR REPLACE VIEW sw_police.unit_establishment AS
SELECT u.unit_id,c.official_name,
       count(p.post_id)::integer AS authorised_posts,
       count(p.post_id) FILTER (
         WHERE sw_police.authorised_post_occupancy_at_tick(p.post_id,runtime.world_tick,NULL)='vacant'
       )::integer AS vacant_posts,
       count(p.post_id) FILTER (
         WHERE sw_police.authorised_post_occupancy_at_tick(p.post_id,runtime.world_tick,NULL)='filled'
       )::integer AS filled_posts
FROM sw_police.unit_profile u
JOIN sw_police.current_organisation_component c ON c.component_id=u.unit_id
CROSS JOIN sw_runtime.state runtime
LEFT JOIN sw_police.authorised_post p ON p.component_id=u.unit_id
WHERE runtime.singleton=true
GROUP BY u.unit_id,c.official_name,runtime.world_tick;

CREATE FUNCTION sw_police.vacate_npc_authorised_post(
  p_position_appointment_id uuid,
  p_effective_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_appointment sw_police.career_post_appointment%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_existing sw_core.simulation_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_person_id integer;
  v_service_count integer;
BEGIN
  IF p_position_appointment_id IS NULL
     OR p_effective_tick IS NULL OR p_effective_tick<1
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'NPC post-vacating requires an appointment, next-tick effective date and complete bounded provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp07:npc-post-vacate:'||p_idempotency_key,0)
  );

  SELECT * INTO v_existing FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.event_type_id<>(SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_POST_VACATED')
       OR v_existing.attributes->>'position_appointment_id'<>p_position_appointment_id::text
       OR v_existing.attributes->>'effective_tick'<>p_effective_tick::text
       OR v_existing.attributes->>'actor_ref'<>p_actor_ref
       OR v_existing.attributes->>'authority_ref'<>p_authority_ref
       OR v_existing.attributes->>'reason'<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'NPC post-vacating idempotency key conflicts with a different request';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM sw_police.career_event
      WHERE event_id=v_existing.event_id AND event_kind='post_vacated'
        AND source_ref='BP07:post-vacated:'||p_position_appointment_id::text
    ) THEN
      RAISE EXCEPTION 'NPC post-vacating replay found incomplete career history';
    END IF;
    RETURN v_existing.event_id;
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=true FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC post-vacating requires a running, player-present simulation';
  END IF;
  IF p_effective_tick<>v_runtime.world_tick+1 THEN
    RAISE EXCEPTION 'NPC post-vacating must take effect at the next simulation tick';
  END IF;

  SELECT * INTO v_appointment
  FROM sw_police.career_post_appointment
  WHERE position_appointment_id=p_position_appointment_id
  FOR UPDATE;
  IF NOT FOUND OR v_appointment.effective_from_tick>v_runtime.world_tick
     OR v_appointment.effective_to_tick IS NOT NULL THEN
    RAISE EXCEPTION 'NPC post-vacating requires one currently active, open post appointment';
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=v_appointment.personnel_id FOR UPDATE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'established' THEN
    RAISE EXCEPTION 'NPC post-vacating requires active established BP06 personnel';
  END IF;
  v_person_id:=v_personnel.person_id;
  IF EXISTS (SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=v_person_id) THEN
    RAISE EXCEPTION 'player-bound identities cannot use the NPC post-vacating pathway';
  END IF;

  SELECT * INTO v_career
  FROM sw_police.career_episode
  WHERE career_id=v_appointment.career_id
    AND personnel_id=v_appointment.personnel_id
    AND player_id IS NULL AND career_status='active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NPC post-vacating requires the matching active non-player career';
  END IF;

  SELECT count(*) INTO v_service_count
  FROM sw_police.personnel_service_engagement e
  WHERE e.personnel_id=v_appointment.personnel_id
    AND e.is_primary AND e.personnel_category=v_personnel.personnel_category
    AND e.service_state='active'
    AND e.effective_from_tick<=p_effective_tick
    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_effective_tick);
  IF v_service_count<>1 THEN
    RAISE EXCEPTION 'NPC post-vacating requires exactly one active primary BP06 service engagement at the effective tick';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.career_event
    WHERE event_kind='post_vacated'
      AND source_ref='BP07:post-vacated:'||p_position_appointment_id::text
  ) THEN
    RAISE EXCEPTION 'this NPC post appointment has already been vacated';
  END IF;

  PERFORM 1 FROM sw_police.authorised_post
  WHERE post_id=v_appointment.post_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'the appointment authorised post no longer exists'; END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_POST_VACATED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_authorised_post_vacating',
      'personnel_id',v_appointment.personnel_id,
      'career_id',v_appointment.career_id,
      'position_appointment_id',p_position_appointment_id,
      'post_id',v_appointment.post_id,
      'effective_tick',p_effective_tick,
      'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,
      'reason',p_reason,
      'player_controlled',false
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,prior_stage,resulting_stage,
    prior_status,resulting_status,effective_tick,actor_ref,authority_ref,
    source_ref,reason
  ) VALUES (
    v_event_id,v_appointment.career_id,v_appointment.personnel_id,'post_vacated',
    v_career.career_stage,v_career.career_stage,
    v_career.career_status,v_career.career_status,
    p_effective_tick,p_actor_ref,p_authority_ref,
    'BP07:post-vacated:'||p_position_appointment_id::text,p_reason
  );

  -- BP08 membership intervals are inclusive: close on the preceding tick.
  -- The immutable BP07 appointment remains intact as historical evidence.
  UPDATE sw_police.unit_membership
  SET actual_end_tick=least(
    p_effective_tick-1,coalesce(planned_end_tick,p_effective_tick-1)
  )
  WHERE position_appointment_id=p_position_appointment_id
    AND actual_end_tick IS NULL
    AND effective_from_tick<p_effective_tick;

  INSERT INTO sw_police.authorised_post_event(
    post_id,event_code,prior_status,new_status,effective_tick,
    source_ref,actor_ref,reason
  ) VALUES (
    v_appointment.post_id,'vacated','filled','vacant',p_effective_tick,
    'BP07:post-vacated:'||p_position_appointment_id::text,
    p_actor_ref,p_reason
  );

  RETURN v_event_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.vacate_npc_authorised_post(uuid,bigint,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.vacate_npc_authorised_post(uuid,bigint,text,text,text,text,text)
  TO sw_game_command;

COMMIT;
