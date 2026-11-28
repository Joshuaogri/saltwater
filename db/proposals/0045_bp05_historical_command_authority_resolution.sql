-- BP05 historical command-authority resolution.
-- Resolve service, career, substantive rank, post occupancy and reporting links
-- from their effective-tick records. Current-state projections are not used to
-- answer questions about earlier simulation ticks.
BEGIN;

CREATE FUNCTION sw_police.personnel_service_at_tick(p_personnel_id uuid,p_tick bigint)
RETURNS TABLE (
  appointment_id uuid,
  personnel_category text,
  service_state text,
  service_start_tick bigint,
  service_end_tick bigint
)
LANGUAGE sql STABLE
AS $bp05$
  SELECT e.appointment_id,e.personnel_category,state_at_tick.new_state,
         e.effective_from_tick,e.effective_to_tick
  FROM sw_police.personnel_service_engagement e
  JOIN LATERAL (
    SELECT se.new_state
    FROM sw_police.personnel_service_event se
    WHERE se.appointment_id=e.appointment_id
      AND se.effective_tick<=p_tick
      AND se.event_kind IN ('appointed','service_state_changed','appointment_rescinded')
      AND se.new_state IS NOT NULL
    ORDER BY se.effective_tick DESC,se.service_event_id DESC
    LIMIT 1
  ) state_at_tick ON true
  WHERE p_tick>=0
    AND e.personnel_id=p_personnel_id
    AND e.is_primary
    AND e.effective_from_tick<=p_tick
    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_tick)
  ORDER BY e.effective_from_tick DESC,e.appointment_id
  LIMIT 1
$bp05$;

CREATE OR REPLACE FUNCTION sw_police.command_succession_candidates_at_tick(
  p_command_post_id text,p_tick bigint
)
RETURNS TABLE (
  candidate_personnel_id uuid,
  candidate_source_post_id text,
  source_career_appointment_id uuid,
  substantive_rank_code text,
  substantive_rank_order smallint
)
LANGUAGE plpgsql STABLE
AS $bp05$
DECLARE
  v_position_code text;
BEGIN
  IF p_tick<0 THEN
    RAISE EXCEPTION 'succession query tick must be non-negative';
  END IF;
  SELECT d.position_code INTO v_position_code
  FROM sw_police.authorised_post p
  JOIN sw_police.position_definition d USING(position_id)
  WHERE p.post_id=p_command_post_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown command post %',p_command_post_id;
  END IF;
  IF v_position_code='CHIEF_OF_POLICE' THEN
    RETURN;
  END IF;

  RETURN QUERY
  WITH eligible AS (
    SELECT DISTINCT ON (cpa.personnel_id)
      cpa.personnel_id,cpa.post_id,cpa.position_appointment_id,
      r.rank_code,r.rank_order
    FROM sw_police.position_reporting_relationship rel
    JOIN sw_police.career_post_appointment cpa
      ON cpa.post_id=rel.subordinate_post_id
     AND cpa.appointment_type='substantive'
     AND cpa.effective_from_tick<=p_tick
     AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_tick)
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,p_tick) service_at_tick
      ON service_at_tick.personnel_category='sworn_officer'
     AND service_at_tick.service_state='active'
    JOIN LATERAL (
      SELECT ce.resulting_status
      FROM sw_police.career_event ce
      WHERE ce.career_id=cpa.career_id
        AND ce.effective_tick<=p_tick
        AND ce.resulting_status IS NOT NULL
      ORDER BY ce.effective_tick DESC,ce.career_event_id DESC
      LIMIT 1
    ) career_at_tick ON career_at_tick.resulting_status='active'
    JOIN LATERAL (
      SELECT ra.rank_code
      FROM sw_police.career_rank_assignment ra
      WHERE ra.career_id=cpa.career_id
        AND ra.personnel_id=cpa.personnel_id
        AND ra.assignment_type='substantive'
        AND ra.effective_from_tick<=p_tick
        AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_tick)
      ORDER BY ra.effective_from_tick DESC,ra.rank_assignment_id DESC
      LIMIT 1
    ) rank_at_tick ON true
    JOIN sw_police.rank_definition r ON r.rank_code=rank_at_tick.rank_code
    JOIN sw_police.authorised_post target_post ON target_post.post_id=p_command_post_id
    JOIN sw_police.position_definition target_position
      ON target_position.position_id=target_post.position_id
    WHERE rel.supervisor_post_id=p_command_post_id
      AND rel.relationship_type='direct_line_management'
      AND rel.effective_from_tick<=p_tick
      AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=p_tick)
      AND r.rank_order BETWEEN target_position.minimum_rank_order AND target_position.maximum_rank_order
    ORDER BY cpa.personnel_id,cpa.effective_from_tick DESC,cpa.position_appointment_id DESC
  )
  SELECT e.personnel_id,e.post_id,e.position_appointment_id,
         e.rank_code,e.rank_order
  FROM eligible e
  ORDER BY e.rank_order DESC,e.personnel_id ASC;
END
$bp05$;

CREATE OR REPLACE FUNCTION sw_police.command_succession_candidates(
  p_command_post_id text,p_tick bigint
)
RETURNS TABLE (
  candidate_personnel_id uuid,
  candidate_source_post_id text,
  source_career_appointment_id uuid,
  substantive_rank_code text,
  substantive_rank_order smallint
)
LANGUAGE sql STABLE
AS $bp05$
  SELECT * FROM sw_police.command_succession_candidates_at_tick(p_command_post_id,p_tick)
$bp05$;

CREATE OR REPLACE FUNCTION sw_police.validate_acting_command_appointment()
RETURNS trigger LANGUAGE plpgsql AS $bp05$
DECLARE
  v_position_code text;
  v_best_personnel_id uuid;
  v_source_ok boolean;
  v_authoriser_ok boolean;
BEGIN
  SELECT d.position_code INTO v_position_code
  FROM sw_police.authorised_post p
  JOIN sw_police.position_definition d USING(position_id)
  WHERE p.post_id=NEW.command_post_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown command post %',NEW.command_post_id;
  END IF;
  IF v_position_code='CHIEF_OF_POLICE' THEN
    RAISE EXCEPTION 'Police Chief succession must use the dedicated BP05 Chief selection procedure';
  END IF;

  SELECT c.candidate_personnel_id INTO v_best_personnel_id
  FROM sw_police.command_succession_candidates_at_tick(NEW.command_post_id,NEW.effective_from_tick) c
  ORDER BY c.substantive_rank_order DESC,c.candidate_personnel_id ASC
  LIMIT 1;
  IF v_best_personnel_id IS NULL OR v_best_personnel_id<>NEW.acting_personnel_id THEN
    RAISE EXCEPTION 'acting appointee must be the highest-ranked eligible direct-report candidate at the appointment tick';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM sw_police.career_post_appointment cpa
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,NEW.effective_from_tick) service_at_tick
      ON service_at_tick.personnel_category='sworn_officer'
     AND service_at_tick.service_state='active'
    WHERE cpa.position_appointment_id=NEW.source_career_appointment_id
      AND cpa.personnel_id=NEW.acting_personnel_id
      AND cpa.post_id=NEW.substantive_post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick<=NEW.effective_from_tick
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=NEW.effective_from_tick)
  ) INTO v_source_ok;
  IF NOT v_source_ok THEN
    RAISE EXCEPTION 'acting command appointment must preserve a substantive career post and active service at the appointment tick';
  END IF;

  WITH RECURSIVE supervisors(post_id,path) AS (
    SELECT rel.supervisor_post_id,ARRAY[rel.supervisor_post_id]::text[]
    FROM sw_police.position_reporting_relationship rel
    WHERE rel.subordinate_post_id=NEW.command_post_id
      AND rel.relationship_type='direct_line_management'
      AND rel.effective_from_tick<=NEW.effective_from_tick
      AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=NEW.effective_from_tick)
    UNION ALL
    SELECT rel.supervisor_post_id,s.path||rel.supervisor_post_id
    FROM supervisors s
    JOIN sw_police.position_reporting_relationship rel
      ON rel.subordinate_post_id=s.post_id
     AND rel.relationship_type='direct_line_management'
     AND rel.effective_from_tick<=NEW.effective_from_tick
     AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=NEW.effective_from_tick)
    WHERE NOT rel.supervisor_post_id=ANY(s.path)
  )
  SELECT EXISTS (
    SELECT 1
    FROM supervisors s
    JOIN sw_police.career_post_appointment cpa
      ON cpa.post_id=s.post_id
     AND cpa.appointment_type='substantive'
     AND cpa.effective_from_tick<=NEW.effective_from_tick
     AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=NEW.effective_from_tick)
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,NEW.effective_from_tick) service_at_tick
      ON service_at_tick.personnel_category='sworn_officer'
     AND service_at_tick.service_state='active'
    WHERE s.post_id=NEW.authoriser_post_id
      AND cpa.personnel_id=NEW.authoriser_personnel_id
  ) INTO v_authoriser_ok;
  IF NOT v_authoriser_ok THEN
    RAISE EXCEPTION 'acting command authoriser must be an active substantive holder of a superior post at the appointment tick';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.acting_command_appointment a
    WHERE (a.command_post_id=NEW.command_post_id OR a.acting_personnel_id=NEW.acting_personnel_id)
      AND a.effective_from_tick<NEW.expected_end_tick
      AND a.expected_end_tick>NEW.effective_from_tick
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.acting_command_appointment_event e
        WHERE e.acting_command_appointment_id=a.acting_command_appointment_id
          AND e.event_kind='terminated'
          AND e.effective_tick<=NEW.effective_from_tick
      )
  ) THEN
    RAISE EXCEPTION 'acting command appointment overlaps an existing command assignment';
  END IF;
  RETURN NEW;
END
$bp05$;

COMMIT;
