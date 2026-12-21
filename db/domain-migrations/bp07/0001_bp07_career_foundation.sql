-- BP07 career episode foundation and idempotent opening cohort materialisation.
-- Uses only installed BP05/BP06 contracts. No rank, post, promotion or authority is fabricated.
BEGIN;

CREATE TABLE sw_police.career_episode (
  career_episode_id uuid PRIMARY KEY,
  career_id uuid NOT NULL UNIQUE,
  personnel_id uuid NOT NULL UNIQUE REFERENCES sw_police.personnel(personnel_id),
  player_id uuid,
  career_track text NOT NULL CHECK (career_track IN ('sworn','reserve','civilian')),
  career_state text NOT NULL DEFAULT 'active' CHECK
    (career_state IN ('active','on_leave','suspended','retired','separated','closed')),
  career_status text NOT NULL DEFAULT 'active' CHECK
    (career_status IN ('active','on_leave','suspended','retired','separated','closed')),
  career_stage text NOT NULL DEFAULT 'established' CHECK
    (career_stage IN ('recruit','probationary','established','senior','command','closed')),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick >= 0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (effective_to_tick IS NULL OR effective_to_tick >= effective_from_tick)
);
CREATE INDEX career_episode_state_track_idx ON sw_police.career_episode(career_state,career_track);

CREATE TABLE sw_police.career_event (
  career_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  career_episode_id uuid NOT NULL REFERENCES sw_police.career_episode(career_episode_id),
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  event_kind text NOT NULL CHECK (event_kind IN
    ('opening_career_created','promotion_recorded','transfer_recorded','retirement_recorded',
     'separation_recorded','career_reopened','career_corrected','succession_handover_recorded','rank_changed')),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  event_id bigint,
  resulting_stage text NOT NULL,
  resulting_status text NOT NULL,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  authority_ref text,
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX career_event_history_idx ON sw_police.career_event(career_episode_id,career_event_id);

CREATE TABLE sw_police.career_rank_assignment (
  career_rank_assignment_id uuid PRIMARY KEY,
  career_episode_id uuid NOT NULL REFERENCES sw_police.career_episode(career_episode_id),
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  rank_assignment_id uuid NOT NULL UNIQUE,
  rank_code text NOT NULL REFERENCES sw_police.rank_definition(rank_code),
  assignment_type text NOT NULL CHECK (assignment_type IN ('substantive','acting')),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick >= 0),
  effective_to_tick bigint,
  source_event_id bigint,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  authority_ref text NOT NULL CHECK (length(btrim(authority_ref)) BETWEEN 1 AND 200),
  decision_ref text NOT NULL DEFAULT 'BP07:CAREER-DECISION',
  idempotency_key text NOT NULL UNIQUE,
  CHECK (effective_to_tick IS NULL OR effective_to_tick >= effective_from_tick)
);
CREATE UNIQUE INDEX career_one_current_rank_assignment ON sw_police.career_rank_assignment(career_episode_id)
  WHERE effective_to_tick IS NULL;

CREATE TABLE sw_police.career_post_appointment (
  career_post_appointment_id uuid PRIMARY KEY,
  career_episode_id uuid NOT NULL REFERENCES sw_police.career_episode(career_episode_id),
  post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick >= 0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  authority_ref text NOT NULL CHECK (length(btrim(authority_ref)) BETWEEN 1 AND 200),
  CHECK (effective_to_tick IS NULL OR effective_to_tick >= effective_from_tick)
);
CREATE UNIQUE INDEX career_one_current_post_per_episode ON sw_police.career_post_appointment(career_episode_id)
  WHERE effective_to_tick IS NULL;
CREATE UNIQUE INDEX career_one_current_occupant_per_post ON sw_police.career_post_appointment(post_id)
  WHERE effective_to_tick IS NULL;

CREATE FUNCTION sw_police.reject_career_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
BEGIN
  RAISE EXCEPTION '% is append-only; record a superseding event instead',TG_TABLE_NAME;
END
$bp07$;
CREATE TRIGGER career_event_immutable BEFORE UPDATE OR DELETE ON sw_police.career_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_career_history_mutation();
CREATE FUNCTION sw_police.close_career_assignment_once()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION '% is append-only; delete is prohibited',TG_TABLE_NAME;
  END IF;
  IF OLD.effective_to_tick IS NOT NULL OR NEW.effective_to_tick IS NULL
     OR NEW.effective_to_tick < OLD.effective_from_tick
     OR (to_jsonb(NEW)-'effective_to_tick') IS DISTINCT FROM (to_jsonb(OLD)-'effective_to_tick') THEN
    RAISE EXCEPTION '% permits only one effective_to_tick closure',TG_TABLE_NAME;
  END IF;
  RETURN NEW;
END
$bp07$;
CREATE TRIGGER career_rank_assignment_close_once BEFORE UPDATE OR DELETE ON sw_police.career_rank_assignment
FOR EACH ROW EXECUTE FUNCTION sw_police.close_career_assignment_once();
CREATE TRIGGER career_post_appointment_close_once BEFORE UPDATE OR DELETE ON sw_police.career_post_appointment
FOR EACH ROW EXECUTE FUNCTION sw_police.close_career_assignment_once();

CREATE FUNCTION sw_police.materialise_opening_careers(p_source_ref text,p_actor_ref text,p_reason text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $function$
DECLARE v_count integer; v_existing integer;
BEGIN
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'opening career provenance is required';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:opening-careers-v1',0));
  SELECT count(*) INTO v_existing FROM sw_police.career_episode;
  IF v_existing>0 THEN
    IF v_existing<>500 OR (SELECT count(*) FROM sw_police.career_event WHERE event_kind='opening_career_created')<>500 THEN
      RAISE EXCEPTION 'partial or inconsistent BP07 opening career population found';
    END IF;
    RETURN v_existing;
  END IF;
  IF (SELECT count(*) FROM sw_police.personnel)<>500
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement
         WHERE is_primary AND service_state='active' AND effective_to_tick IS NULL)<>500 THEN
    RAISE EXCEPTION 'BP06 must contain exactly 500 active primary personnel engagements';
  END IF;
  INSERT INTO sw_police.career_episode(
    career_episode_id,career_id,personnel_id,career_track,career_state,career_status,
    career_stage,effective_from_tick,source_ref
  )
  SELECT md5('saltwater:bp07:career:'||p.personnel_id::text)::uuid,
    md5('saltwater:bp07:career:'||p.personnel_id::text)::uuid,p.personnel_id,
    CASE p.personnel_category WHEN 'reserve' THEN 'reserve'
      WHEN 'sworn_officer' THEN 'sworn' ELSE 'civilian' END,
    'active','active','established',e.effective_from_tick,p_source_ref||':'||p.personnel_id::text
  FROM sw_police.personnel p
  JOIN sw_police.personnel_service_engagement e ON e.personnel_id=p.personnel_id
    AND e.is_primary AND e.service_state='active' AND e.effective_to_tick IS NULL;
  GET DIAGNOSTICS v_count=ROW_COUNT;
  IF v_count<>500 THEN RAISE EXCEPTION 'expected 500 opening career episodes, created %',v_count; END IF;
  INSERT INTO sw_police.career_event(
    career_episode_id,career_id,personnel_id,event_kind,effective_tick,event_id,
    resulting_stage,resulting_status,source_ref,actor_ref,authority_ref,reason
  )
  SELECT c.career_episode_id,c.career_id,c.personnel_id,'opening_career_created',
    c.effective_from_tick,NULL,c.career_stage,c.career_status,
    p_source_ref||':event:'||c.personnel_id::text,p_actor_ref,NULL,p_reason
  FROM sw_police.career_episode c;
  SELECT count(*) INTO v_existing FROM sw_police.career_event WHERE event_kind='opening_career_created';
  IF v_existing<>500 THEN RAISE EXCEPTION 'opening career event count mismatch: %',v_existing; END IF;
  RETURN v_count;
END
$function$;
REVOKE ALL ON FUNCTION sw_police.materialise_opening_careers(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.materialise_opening_careers(text,text,text) TO sw_police_career_owner, sw_game_command;
GRANT SELECT ON sw_police.career_episode,sw_police.career_event,
  sw_police.career_rank_assignment,sw_police.career_post_appointment
  TO sw_game_readonly,sw_game_command;

COMMIT;
