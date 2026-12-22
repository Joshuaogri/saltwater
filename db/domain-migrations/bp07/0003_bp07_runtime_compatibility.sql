-- BP07 runtime compatibility columns for the existing career/Chief/retirement services.
-- This adds canonical runtime aliases without changing any opening personnel facts.
BEGIN;

ALTER TABLE sw_police.career_episode
  ADD COLUMN career_id uuid,
  ADD COLUMN started_tick bigint,
  ADD COLUMN career_stage text,
  ADD COLUMN career_status text,
  ADD COLUMN player_id uuid;

UPDATE sw_police.career_episode
SET career_id=career_episode_id,
    started_tick=effective_from_tick,
    career_stage='established',
    career_status=CASE WHEN career_state='active' THEN 'active' ELSE 'closed' END,
    player_id=NULL;

ALTER TABLE sw_police.career_episode
  ALTER COLUMN career_id SET NOT NULL,
  ALTER COLUMN started_tick SET NOT NULL,
  ALTER COLUMN career_stage SET NOT NULL,
  ALTER COLUMN career_status SET NOT NULL,
  ADD CONSTRAINT career_episode_career_id_unique UNIQUE(career_id),
  ADD CONSTRAINT career_episode_stage_check CHECK(career_stage IN ('recruit','established')),
  ADD CONSTRAINT career_episode_status_check CHECK(career_status IN ('active','ended','closed')),
  ADD CONSTRAINT career_episode_started_tick_check CHECK(started_tick>=0);

ALTER TABLE sw_police.career_event
  DROP CONSTRAINT career_event_event_kind_check,
  ADD COLUMN career_id uuid,
  ADD COLUMN personnel_id uuid,
  ADD COLUMN event_id bigint,
  ADD COLUMN resulting_stage text,
  ADD COLUMN resulting_status text;

DROP TRIGGER career_event_immutable ON sw_police.career_event;
UPDATE sw_police.career_event ev
SET career_id=c.career_id,
    personnel_id=c.personnel_id,
    resulting_stage=c.career_stage,
    resulting_status=c.career_status
FROM sw_police.career_episode c
WHERE c.career_episode_id=ev.career_episode_id;
CREATE TRIGGER career_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_career_history_mutation();

ALTER TABLE sw_police.career_event
  ALTER COLUMN career_id SET NOT NULL,
  ALTER COLUMN personnel_id SET NOT NULL,
  ALTER COLUMN resulting_stage SET NOT NULL,
  ALTER COLUMN resulting_status SET NOT NULL,
  ADD CONSTRAINT career_event_career_id_fk FOREIGN KEY(career_id) REFERENCES sw_police.career_episode(career_id),
  ADD CONSTRAINT career_event_personnel_fk FOREIGN KEY(personnel_id) REFERENCES sw_police.personnel(personnel_id),
  ADD CONSTRAINT career_event_stage_check CHECK(resulting_stage IN ('recruit','established')),
  ADD CONSTRAINT career_event_status_check CHECK(resulting_status IN ('active','ended','closed')),
  ADD CONSTRAINT career_event_kind_check CHECK(event_kind IN (
    'opening_career_created','career_opened','career_ended','post_vacated','post_appointed',
    'rank_changed','acting_rank_appointed','promotion_recorded','transfer_recorded',
    'retirement_recorded','separation_recorded','career_reopened','career_corrected',
    'succession_handover_recorded'
  )),
  ADD CONSTRAINT career_event_core_event_unique UNIQUE(event_id);

CREATE INDEX career_event_runtime_history_idx
  ON sw_police.career_event(career_id,effective_tick,career_event_id);

ALTER TABLE sw_police.career_rank_assignment
  ADD COLUMN rank_assignment_id uuid,
  ADD COLUMN career_id uuid,
  ADD COLUMN personnel_id uuid,
  ADD COLUMN assignment_type text,
  ADD COLUMN source_event_id bigint,
  ADD COLUMN decision_ref text,
  ADD COLUMN idempotency_key text;

UPDATE sw_police.career_rank_assignment ra
SET rank_assignment_id=ra.career_rank_assignment_id,
    career_id=c.career_id,
    personnel_id=c.personnel_id,
    assignment_type='substantive',
    decision_ref=ra.authority_ref,
    idempotency_key=ra.source_ref
FROM sw_police.career_episode c
WHERE c.career_episode_id=ra.career_episode_id;

ALTER TABLE sw_police.career_rank_assignment
  ALTER COLUMN rank_assignment_id SET NOT NULL,
  ALTER COLUMN career_id SET NOT NULL,
  ALTER COLUMN personnel_id SET NOT NULL,
  ALTER COLUMN assignment_type SET NOT NULL,
  ALTER COLUMN decision_ref SET NOT NULL,
  ALTER COLUMN idempotency_key SET NOT NULL,
  ADD CONSTRAINT career_rank_assignment_rank_id_unique UNIQUE(rank_assignment_id),
  ADD CONSTRAINT career_rank_assignment_idempotency_unique UNIQUE(idempotency_key),
  ADD CONSTRAINT career_rank_assignment_career_fk FOREIGN KEY(career_id) REFERENCES sw_police.career_episode(career_id),
  ADD CONSTRAINT career_rank_assignment_personnel_fk FOREIGN KEY(personnel_id) REFERENCES sw_police.personnel(personnel_id),
  ADD CONSTRAINT career_rank_assignment_type_check CHECK(assignment_type IN ('substantive','acting'));

ALTER TABLE sw_police.career_post_appointment
  ADD COLUMN position_appointment_id uuid,
  ADD COLUMN career_id uuid,
  ADD COLUMN personnel_id uuid,
  ADD COLUMN position_id text,
  ADD COLUMN appointment_type text,
  ADD COLUMN source_event_id bigint,
  ADD COLUMN idempotency_key text;

UPDATE sw_police.career_post_appointment pa
SET position_appointment_id=pa.career_post_appointment_id,
    career_id=c.career_id,
    personnel_id=c.personnel_id,
    position_id=ap.position_id,
    appointment_type='substantive',
    idempotency_key=pa.source_ref
FROM sw_police.career_episode c
JOIN sw_police.authorised_post ap ON true
WHERE c.career_episode_id=pa.career_episode_id
  AND ap.post_id=pa.post_id;

ALTER TABLE sw_police.career_post_appointment
  ALTER COLUMN position_appointment_id SET NOT NULL,
  ALTER COLUMN career_id SET NOT NULL,
  ALTER COLUMN personnel_id SET NOT NULL,
  ALTER COLUMN position_id SET NOT NULL,
  ALTER COLUMN appointment_type SET NOT NULL,
  ALTER COLUMN idempotency_key SET NOT NULL,
  ADD CONSTRAINT career_post_appointment_position_id_unique UNIQUE(position_appointment_id),
  ADD CONSTRAINT career_post_appointment_idempotency_unique UNIQUE(idempotency_key),
  ADD CONSTRAINT career_post_appointment_career_fk FOREIGN KEY(career_id) REFERENCES sw_police.career_episode(career_id),
  ADD CONSTRAINT career_post_appointment_personnel_fk FOREIGN KEY(personnel_id) REFERENCES sw_police.personnel(personnel_id),
  ADD CONSTRAINT career_post_appointment_position_fk FOREIGN KEY(position_id) REFERENCES sw_police.position_definition(position_id),
  ADD CONSTRAINT career_post_appointment_type_check CHECK(appointment_type IN ('substantive','acting','temporary'));

CREATE OR REPLACE FUNCTION sw_police.materialise_opening_careers(p_source_ref text,p_actor_ref text,p_reason text)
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
     OR (SELECT count(*) FROM sw_police.personnel_service_engagement WHERE is_primary AND service_state='active' AND effective_to_tick IS NULL)<>500 THEN
    RAISE EXCEPTION 'BP06 must contain exactly 500 active primary personnel engagements';
  END IF;
  INSERT INTO sw_police.career_episode(
    career_episode_id,career_id,personnel_id,career_track,career_state,
    career_stage,career_status,started_tick,effective_from_tick,player_id,source_ref
  )
  SELECT md5('saltwater:bp07:career:'||p.personnel_id::text)::uuid,
    md5('saltwater:bp07:career:'||p.personnel_id::text)::uuid,p.personnel_id,
    CASE p.personnel_category WHEN 'reserve' THEN 'reserve'
      WHEN 'sworn_officer' THEN 'sworn' ELSE 'civilian' END,
    'active','established','active',e.effective_from_tick,e.effective_from_tick,NULL,
    p_source_ref||':'||p.personnel_id::text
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

COMMIT;
