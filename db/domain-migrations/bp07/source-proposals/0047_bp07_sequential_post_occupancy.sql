-- BP07 sequential authorised-post occupancy.
-- A post can have successive, non-overlapping appointments on an effective-tick
-- timeline. Current post status is not treated as a timeless vacancy flag.
BEGIN;

CREATE FUNCTION sw_police.authorised_post_occupancy_at_tick(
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
    ) THEN 'filled'
    ELSE 'vacant'
  END
  FROM sw_police.authorised_post p
  WHERE p.post_id=p_post_id
$bp07$;

CREATE OR REPLACE FUNCTION sw_police.record_career_post_appointment()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
DECLARE
  v_career sw_police.career_episode%ROWTYPE;
  v_post sw_police.authorised_post%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_prior sw_police.career_post_appointment%ROWTYPE;
  v_occupancy text;
  v_current_occupancy text;
BEGIN
  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE career_id=NEW.career_id FOR SHARE;
  IF NOT FOUND OR v_career.personnel_id<>NEW.personnel_id OR v_career.career_status<>'active' THEN
    RAISE EXCEPTION 'post appointment requires the matching active career episode';
  END IF;

  SELECT * INTO v_post FROM sw_police.authorised_post
  WHERE post_id=NEW.post_id FOR UPDATE;
  IF NOT FOUND OR v_post.position_id<>NEW.position_id
     OR v_post.post_status IN ('frozen','abolished') THEN
    RAISE EXCEPTION 'post appointment requires a matching available authorised post';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_police.career_post_appointment prior
    WHERE prior.post_id=NEW.post_id
      AND prior.position_appointment_id<>NEW.position_appointment_id
      AND prior.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
      AND (prior.effective_to_tick IS NULL OR prior.effective_to_tick>=NEW.effective_from_tick)
  ) THEN
    RAISE EXCEPTION 'successive post appointments cannot overlap on the same authorised post';
  END IF;

  v_occupancy:=sw_police.authorised_post_occupancy_at_tick(
    NEW.post_id,NEW.effective_from_tick,NEW.position_appointment_id
  );
  IF v_occupancy IS DISTINCT FROM 'vacant' THEN
    RAISE EXCEPTION 'post appointment effective tick must resolve to a vacant authorised post';
  END IF;

  SELECT * INTO v_prior
  FROM sw_police.career_post_appointment prior
  WHERE prior.post_id=NEW.post_id
    AND prior.position_appointment_id<>NEW.position_appointment_id
    AND prior.effective_to_tick IS NOT NULL
    AND prior.effective_to_tick<NEW.effective_from_tick
  ORDER BY prior.effective_to_tick DESC,prior.position_appointment_id DESC
  LIMIT 1;

  IF FOUND THEN
    IF NOT EXISTS (
      SELECT 1 FROM sw_police.authorised_post_event pe
      WHERE pe.source_ref='BP07:post-vacated:'||v_prior.position_appointment_id::text
    ) THEN
      INSERT INTO sw_police.authorised_post_event(
        post_id,event_code,prior_status,new_status,effective_tick,
        source_ref,actor_ref,reason
      ) VALUES (
        NEW.post_id,'vacated','filled','vacant',v_prior.effective_to_tick,
        'BP07:post-vacated:'||v_prior.position_appointment_id::text,
        'domain:career-service','Prior authorised post appointment ended before its successor began'
      );
    END IF;
  ELSIF v_post.post_status='filled' THEN
    RAISE EXCEPTION 'filled post has no recorded prior appointment supporting sequential occupancy';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  v_current_occupancy:=sw_police.authorised_post_occupancy_at_tick(
    NEW.post_id,coalesce(v_runtime.world_tick,0),NULL
  );
  IF v_current_occupancy IN ('vacant','filled') THEN
    UPDATE sw_police.authorised_post SET post_status=v_current_occupancy
    WHERE post_id=NEW.post_id;
  END IF;

  INSERT INTO sw_police.authorised_post_event(
    post_id,event_code,prior_status,new_status,effective_tick,
    source_ref,actor_ref,reason
  ) VALUES (
    NEW.post_id,'filled','vacant','filled',NEW.effective_from_tick,
    'BP07:post-appointment:'||NEW.position_appointment_id::text,
    'domain:career-service','Authorised post occupied by recorded career appointment'
  );

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,resulting_stage,resulting_status,
    effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    NEW.source_event_id,NEW.career_id,NEW.personnel_id,'post_appointed',
    v_career.career_stage,v_career.career_status,NEW.effective_from_tick,
    'domain:career-service',NEW.authority_ref,
    'BP07:post-appointment:'||NEW.position_appointment_id::text,
    'Authorised post appointment recorded'
  );
  RETURN NEW;
END
$bp07$;

COMMIT;
