-- BP08 capability qualification readiness and BP42-protected unit roster reader.
-- BP06 qualification evidence is consumed directly; no qualification matrix or roster data is seeded.
BEGIN;

CREATE TABLE sw_police.unit_capability_qualification_requirement (
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  capability_code text NOT NULL,
  qualification_ref text NOT NULL
    CHECK(qualification_ref ~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'),
  minimum_qualified_members integer NOT NULL CHECK(minimum_qualified_members>0),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  approval_ref text NOT NULL CHECK(length(btrim(approval_ref)) BETWEEN 5 AND 200),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 5 AND 200),
  PRIMARY KEY(unit_id,capability_code,qualification_ref,effective_from_tick),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick)
);

CREATE INDEX unit_capability_qualification_current_idx
  ON sw_police.unit_capability_qualification_requirement
  (unit_id,capability_code,effective_from_tick DESC);

CREATE FUNCTION sw_police.guard_unit_capability_qualification_requirement()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_profile u
    WHERE u.unit_id=NEW.unit_id
      AND NEW.capability_code=ANY(u.capability_codes)
  ) THEN
    RAISE EXCEPTION 'qualification requirement capability is not declared by the unit';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement prior
    WHERE prior.unit_id=NEW.unit_id
      AND prior.capability_code=NEW.capability_code
      AND prior.qualification_ref=NEW.qualification_ref
      AND prior.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
      AND coalesce(prior.effective_to_tick,9223372036854775807)>=NEW.effective_from_tick
  ) THEN
    RAISE EXCEPTION 'unit capability qualification requirement intervals cannot overlap';
  END IF;
  RETURN NEW;
END
$bp08$;

CREATE TRIGGER unit_capability_qualification_requirement_guard
BEFORE INSERT ON sw_police.unit_capability_qualification_requirement
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_unit_capability_qualification_requirement();

CREATE FUNCTION sw_police.reject_unit_capability_requirement_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
  RAISE EXCEPTION 'unit capability qualification requirements are append-only; add a new effective-dated policy record';
END
$bp08$;

CREATE TRIGGER unit_capability_qualification_requirement_immutable
BEFORE UPDATE OR DELETE ON sw_police.unit_capability_qualification_requirement
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_unit_capability_requirement_mutation();

CREATE VIEW sw_police.unit_capability_qualification_readiness AS
WITH runtime AS (
  SELECT world_tick FROM sw_runtime.state WHERE singleton=1
),
active_requirements AS (
  SELECT r.*,runtime.world_tick
  FROM sw_police.unit_capability_qualification_requirement r
  CROSS JOIN runtime
  WHERE r.effective_from_tick<=runtime.world_tick
    AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=runtime.world_tick)
),
requirement_evidence AS (
  SELECT r.unit_id,r.capability_code,r.qualification_ref,
         r.minimum_qualified_members,
         count(DISTINCT um.personnel_id)::integer AS qualified_member_count
  FROM active_requirements r
  LEFT JOIN sw_police.unit_membership um
    ON um.unit_id=r.unit_id
   AND um.membership_type IN ('primary','attachment','temporary_task_group')
   AND um.effective_from_tick<=r.world_tick
   AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=r.world_tick)
   AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=r.world_tick)
   AND sw_police.authorised_post_component_owner_at(um.post_id,r.world_tick)=r.unit_id
  LEFT JOIN sw_police.personnel_service_current service
    ON service.personnel_id=um.personnel_id
   AND service.service_state IN ('active','probationary')
  LEFT JOIN sw_police.personnel person
    ON person.personnel_id=um.personnel_id
   AND NOT sw_auth.is_player_person_bound(person.person_id)
  LEFT JOIN sw_police.career_episode career
    ON career.personnel_id=um.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  LEFT JOIN LATERAL (
    SELECT q.qualification_record_id
    FROM sw_police.personnel_qualification_reference q
    WHERE q.personnel_id=um.personnel_id
      AND q.qualification_ref=r.qualification_ref
      AND q.verification_status='verified'
      AND q.effective_from_tick<=r.world_tick
      AND (q.valid_to_tick IS NULL OR q.valid_to_tick>=r.world_tick)
    ORDER BY q.effective_from_tick DESC,q.qualification_record_id DESC
    LIMIT 1
  ) evidence ON true
  WHERE um.personnel_id IS NULL
     OR (service.personnel_id IS NOT NULL AND person.personnel_id IS NOT NULL
         AND career.personnel_id IS NOT NULL AND evidence.qualification_record_id IS NOT NULL)
  GROUP BY r.unit_id,r.capability_code,r.qualification_ref,r.minimum_qualified_members
),
capability_summary AS (
  SELECT unit_id,capability_code,
         count(*)::integer AS requirement_count,
         count(*) FILTER(WHERE qualified_member_count>=minimum_qualified_members)::integer
           AS satisfied_requirement_count,
         sum(greatest(minimum_qualified_members-qualified_member_count,0))::integer
           AS qualified_member_shortfall
  FROM requirement_evidence
  GROUP BY unit_id,capability_code
)
SELECT u.unit_id,capability.capability_code,
       coalesce(s.requirement_count,0)::integer AS requirement_count,
       coalesce(s.satisfied_requirement_count,0)::integer AS satisfied_requirement_count,
       coalesce(s.qualified_member_shortfall,0)::integer AS qualified_member_shortfall,
       CASE
         WHEN s.requirement_count IS NULL THEN 'unknown'
         WHEN s.satisfied_requirement_count=s.requirement_count THEN 'verified'
         ELSE 'gap'
       END AS qualification_readiness,
       CASE
         WHEN s.requirement_count IS NULL THEN 'qualification_policy_not_configured'
         WHEN s.satisfied_requirement_count=s.requirement_count THEN 'all_requirements_satisfied'
         ELSE 'verified_qualified_members_below_policy_minimum'
       END AS readiness_reason,
       runtime.world_tick AS readiness_tick
FROM sw_police.unit_profile u
CROSS JOIN LATERAL unnest(u.capability_codes) AS capability(capability_code)
CROSS JOIN runtime
LEFT JOIN capability_summary s
  ON s.unit_id=u.unit_id AND s.capability_code=capability.capability_code;

CREATE OR REPLACE VIEW sw_police.unit_readiness AS
WITH runtime AS (
  SELECT world_tick FROM sw_runtime.state WHERE singleton=1
),
membership_summary AS (
  SELECT um.unit_id,
         count(DISTINCT um.personnel_id)::integer AS active_members,
         count(DISTINCT um.personnel_id) FILTER(WHERE rd.rank_order>=2)::integer
           AS supervisory_members
  FROM sw_police.unit_membership um
  JOIN runtime ON true
  JOIN sw_police.personnel_service_current service
    ON service.personnel_id=um.personnel_id
   AND service.service_state IN ('active','probationary')
  JOIN sw_police.personnel person
    ON person.personnel_id=um.personnel_id
   AND NOT sw_auth.is_player_person_bound(person.person_id)
  JOIN sw_police.career_episode career
    ON career.personnel_id=um.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  LEFT JOIN LATERAL (
    SELECT cra.rank_code
    FROM sw_police.career_rank_assignment cra
    WHERE cra.personnel_id=um.personnel_id
      AND cra.effective_from_tick<=runtime.world_tick
      AND (cra.effective_to_tick IS NULL OR cra.effective_to_tick>=runtime.world_tick)
    ORDER BY cra.effective_from_tick DESC,cra.career_rank_assignment_id DESC
    LIMIT 1
  ) current_rank ON true
  LEFT JOIN sw_police.rank_definition rd ON rd.rank_code=current_rank.rank_code
  WHERE um.membership_type IN ('primary','attachment','temporary_task_group')
    AND um.effective_from_tick<=runtime.world_tick
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=runtime.world_tick)
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=runtime.world_tick)
    AND sw_police.authorised_post_component_owner_at(um.post_id,runtime.world_tick)=um.unit_id
  GROUP BY um.unit_id
),
capability_summary AS (
  SELECT unit_id,
         count(*)::integer AS declared_capability_count,
         count(*) FILTER(WHERE qualification_readiness='verified')::integer AS verified_capability_count,
         CASE
           WHEN count(*)=0 THEN 'unknown'
           WHEN bool_and(qualification_readiness='verified') THEN 'verified'
           WHEN bool_or(qualification_readiness='gap') THEN 'gap'
           ELSE 'unknown'
         END AS capability_qualification_readiness
  FROM sw_police.unit_capability_qualification_readiness
  GROUP BY unit_id
)
SELECT u.unit_id,c.official_name,u.unit_type_code,u.functional_domain,u.dispatchable,
       u.minimum_crew_size,u.target_crew_size,u.maximum_crew_size,
       coalesce(m.active_members,0)::integer AS active_members,
       s.operational_status,
       (u.lifecycle_state='active' AND u.dispatchable
        AND s.operational_status='available'
        AND coalesce(m.active_members,0)>=u.minimum_crew_size
        AND coalesce(m.supervisory_members,0)>=1) AS staffing_eligible,
       (u.lifecycle_state='active' AND u.dispatchable
        AND s.operational_status='available'
        AND coalesce(m.active_members,0)>=u.minimum_crew_size
        AND coalesce(m.supervisory_members,0)>=1
        AND false
        AND coalesce(cap.capability_qualification_readiness,'unknown')='verified') AS dispatch_eligible,
       CASE
         WHEN u.lifecycle_state<>'active' THEN 'unit_not_active'
         WHEN NOT u.dispatchable THEN 'not_a_dispatch_unit'
         WHEN s.operational_status<>'available' THEN 'unit_not_verified_available'
         WHEN coalesce(m.active_members,0)<u.minimum_crew_size THEN 'below_minimum_crew'
         WHEN coalesce(m.supervisory_members,0)<1 THEN 'supervisor_not_present'
         WHEN coalesce(cap.capability_qualification_readiness,'unknown')='gap' THEN 'capability_qualification_gap'
         WHEN coalesce(cap.capability_qualification_readiness,'unknown')='unknown' THEN 'capability_qualification_policy_not_configured'
         ELSE 'resource_readiness_not_integrated'
       END AS readiness_reason,
       false AS resources_ready,
       coalesce(m.supervisory_members,0)::integer AS supervisory_members,
       (NOT u.dispatchable OR coalesce(m.supervisory_members,0)>=1) AS supervision_eligible,
       runtime.world_tick AS readiness_tick,
       coalesce(cap.capability_qualification_readiness,'unknown') AS capability_qualification_readiness,
       coalesce(cap.declared_capability_count,0)::integer AS declared_capability_count,
       coalesce(cap.verified_capability_count,0)::integer AS verified_capability_count
FROM sw_police.unit_profile u
JOIN sw_police.current_organisation_component c ON c.component_id=u.unit_id
JOIN sw_police.unit_current_status s USING(unit_id)
CROSS JOIN runtime
LEFT JOIN membership_summary m USING(unit_id)
LEFT JOIN capability_summary cap USING(unit_id);

REVOKE ALL ON sw_police.unit_capability_qualification_requirement
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_capability_qualification_requirement
  TO sw_game_readonly,sw_game_command;
REVOKE ALL ON sw_police.unit_capability_qualification_readiness FROM PUBLIC;
GRANT SELECT ON sw_police.unit_capability_qualification_readiness
  TO sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_readiness TO sw_game_readonly,sw_game_command;

CREATE OR REPLACE FUNCTION sw_police.unit_roster_at_tick(
  p_session_id uuid,
  p_unit_id text,
  p_tick bigint
)
RETURNS TABLE(
  membership_id uuid,
  personnel_id uuid,
  unit_id text,
  post_id text,
  membership_type text,
  effective_from_tick bigint,
  planned_end_tick bigint,
  actual_end_tick bigint,
  source_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_runtime
AS $bp08$
  WITH decision AS (
    SELECT
      count(*) FILTER(WHERE g.effect='allow')>0 AS has_allow,
      count(*) FILTER(WHERE g.effect='deny')>0 AS has_deny
    FROM sw_auth.matching_permission_grants(
      p_session_id,
      'read_unit_roster'::text,
      ('unit/'||p_unit_id)::text,
      'operational_command'::text,
      statement_timestamp()::timestamptz
    ) g
  ),
  current_tick AS (
    SELECT world_tick FROM sw_runtime.state WHERE singleton=1
  )
  SELECT m.membership_id,m.personnel_id,m.unit_id,m.post_id,
         m.membership_type,m.effective_from_tick,m.planned_end_tick,
         m.actual_end_tick,m.source_ref
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current service
    ON service.personnel_id=m.personnel_id
   AND service.service_state IN ('active','probationary')
  JOIN sw_police.personnel person
    ON person.personnel_id=m.personnel_id
   AND NOT sw_auth.is_player_person_bound(person.person_id)
  JOIN sw_police.career_episode career
    ON career.personnel_id=m.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  CROSS JOIN decision d
  CROSS JOIN current_tick t
  WHERE p_session_id IS NOT NULL
    AND p_unit_id IS NOT NULL AND length(btrim(p_unit_id)) BETWEEN 1 AND 120
    AND p_tick>=0 AND p_tick=t.world_tick
    AND d.has_allow AND NOT d.has_deny
    AND m.unit_id=p_unit_id
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_tick)=p_unit_id
    AND m.effective_from_tick<=p_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_tick)
  ORDER BY m.effective_from_tick,m.membership_id
$bp08$;

REVOKE ALL ON FUNCTION sw_police.unit_roster_at_tick(uuid,text,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.unit_roster_at_tick(uuid,text,bigint)
  TO sw_game_command;

COMMIT;
