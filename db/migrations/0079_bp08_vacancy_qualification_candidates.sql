-- BP08 post-specific qualification evidence for rank-fit NPC vacancy candidates (migration 0079).
-- Qualification policy and outcomes remain BP06/BP32-owned; this is a read-only projection.
BEGIN;

CREATE FUNCTION sw_police.unit_vacancy_qualification_candidates_at_tick(p_tick bigint)
RETURNS TABLE (
  unit_id text,
  post_id text,
  position_code text,
  personnel_id uuid,
  career_id uuid,
  substantive_rank_code text,
  rank_order smallint,
  rank_fit_state text,
  qualification_requirement_count integer,
  verified_qualification_count integer,
  qualification_shortfall integer,
  qualification_state text
)
LANGUAGE plpgsql STABLE
AS $bp08$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 vacancy qualification projection requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT candidate.unit_id,candidate.post_id,candidate.position_code,
         candidate.personnel_id,candidate.career_id,
         candidate.substantive_rank_code,candidate.rank_order,candidate.rank_fit_state,
         evidence.requirement_count,evidence.verified_count,
         evidence.requirement_count-evidence.verified_count,
         CASE
           WHEN evidence.requirement_count=0 THEN 'not_configured'
           WHEN evidence.verified_count=evidence.requirement_count THEN 'verified'
           ELSE 'qualification_gap'
         END::text
  FROM sw_police.unit_vacancy_rank_fit_candidates_at_tick(p_tick) candidate
  JOIN sw_police.authorised_post post ON post.post_id=candidate.post_id
  JOIN sw_police.position_definition position
    ON position.position_id=post.position_id
  CROSS JOIN LATERAL (
    SELECT count(requirement.qualification_ref)::integer AS requirement_count,
           count(requirement.qualification_ref) FILTER (
             WHERE qualification.verification_status='verified'
               AND (qualification.valid_to_tick IS NULL
                    OR qualification.valid_to_tick>=p_tick)
           )::integer AS verified_count
    FROM sw_police.position_qualification_requirement requirement
    LEFT JOIN LATERAL (
      SELECT outcome.verification_status,outcome.valid_to_tick
      FROM sw_police.personnel_qualification_reference outcome
      WHERE outcome.personnel_id=candidate.personnel_id
        AND outcome.qualification_ref=requirement.qualification_ref
        AND outcome.effective_from_tick<=p_tick
      ORDER BY outcome.effective_from_tick DESC,outcome.qualification_record_id DESC
      LIMIT 1
    ) qualification ON true
    WHERE requirement.position_id=position.position_id
      AND requirement.effective_from_tick<=p_tick
      AND (requirement.effective_to_tick IS NULL
           OR requirement.effective_to_tick>=p_tick)
  ) evidence
  ORDER BY candidate.unit_id,candidate.post_id,candidate.rank_order,candidate.personnel_id;
END
$bp08$;

COMMENT ON FUNCTION sw_police.unit_vacancy_qualification_candidates_at_tick(bigint) IS
  'Read-only BP08 candidate projection combining rank fit with effective position-specific qualification evidence. not_configured is not a pass; qualification_gap includes missing, unverified, suspended, revoked or expired outcomes. It does not select or appoint NPCs.';

COMMIT;
