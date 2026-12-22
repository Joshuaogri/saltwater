-- BP08 unit capability qualification requirements and current readiness projection.
-- Additive, policy-neutral infrastructure: no unit qualification matrix is seeded.
-- BP05/BP32-approved requirements must be supplied before any capability is treated as verified.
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
  LEFT JOIN sw_police.personnel_service_current p
    ON p.personnel_id=um.personnel_id
   AND p.service_state IN ('active','probationary')
  LEFT JOIN sw_police.personnel_qualification_current q
    ON q.personnel_id=um.personnel_id
   AND q.qualification_ref=r.qualification_ref
   AND q.verification_status='verified'
   AND q.currently_valid
  WHERE um.personnel_id IS NULL OR (p.personnel_id IS NOT NULL AND q.personnel_id IS NOT NULL)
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

REVOKE ALL ON sw_police.unit_capability_qualification_requirement
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_capability_qualification_requirement
  TO sw_game_readonly,sw_game_command;
REVOKE ALL ON sw_police.unit_capability_qualification_readiness FROM PUBLIC;
GRANT SELECT ON sw_police.unit_capability_qualification_readiness
  TO sw_game_readonly,sw_game_command;

COMMIT;
