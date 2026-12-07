-- BP06 minimal, BP42-authorised reference to final BP31 conduct outcomes.
-- Pending complaints and allegations are deliberately absent until BP31 records a finding.
BEGIN;

CREATE FUNCTION sw_police.personnel_conduct_outcome_at_tick(
  p_session_id uuid,
  p_person_id integer,
  p_tick bigint
)
RETURNS TABLE(
  person_id integer,
  allegation_id text,
  finding_id text,
  outcome text,
  effective_tick bigint,
  authority_ref text,
  standard_ref text,
  source_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_professional_standards,sw_auth,sw_runtime
AS $bp06_conduct$
  WITH decision AS (
    SELECT
      count(*) FILTER(WHERE g.effect='allow')>0 AS has_allow,
      count(*) FILTER(WHERE g.effect='deny')>0 AS has_deny
    FROM sw_auth.matching_permission_grants(
      p_session_id,
      'read_personnel_conduct_outcome',
      'personnel/'||p_person_id::text||'/conduct',
      'personnel_management',
      statement_timestamp()
    ) g
  ),
  current_tick AS (
    SELECT world_tick FROM sw_runtime.state WHERE singleton=1
  )
  SELECT a.subject_person_id,a.allegation_id,f.finding_id,f.outcome,
         f.effective_tick,f.authority_ref,f.standard_ref,f.source_ref
  FROM sw_professional_standards.final_finding f
  JOIN sw_professional_standards.allegation a USING(allegation_id)
  CROSS JOIN decision d
  CROSS JOIN current_tick t
  WHERE p_session_id IS NOT NULL
    AND p_person_id IS NOT NULL
    AND p_tick>=0 AND p_tick=t.world_tick
    AND d.has_allow AND NOT d.has_deny
    AND a.subject_person_id=p_person_id
    AND f.effective_tick<=p_tick
  ORDER BY f.effective_tick,f.finding_id
$bp06_conduct$;

REVOKE ALL ON FUNCTION sw_police.personnel_conduct_outcome_at_tick(uuid,integer,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.personnel_conduct_outcome_at_tick(uuid,integer,bigint)
  TO sw_game_command;

COMMIT;
