-- BP08 aggregate capability qualification readiness into the canonical unit gate.
-- Policy-neutral: no capability matrix, thresholds, or NPC qualifications are seeded.
-- Preserve the existing unit_readiness output columns and append the new fields.
BEGIN;

CREATE OR REPLACE VIEW sw_police.unit_readiness AS
SELECT u.unit_id,c.official_name,u.unit_type_code,u.functional_domain,u.dispatchable,
       u.minimum_crew_size,u.target_crew_size,u.maximum_crew_size,
       coalesce(m.active_members,0)::integer AS active_members,
       s.operational_status,
       (u.lifecycle_state='active' AND u.dispatchable
         AND s.operational_status='available'
         AND coalesce(m.active_members,0)>=u.minimum_crew_size
         AND (NOT u.dispatchable OR coalesce(m.supervisory_members,0)>=1)) AS staffing_eligible,
       (u.lifecycle_state='active' AND u.dispatchable
         AND s.operational_status='available'
         AND coalesce(m.active_members,0)>=u.minimum_crew_size
         AND coalesce(m.supervisory_members,0)>=1
         AND coalesce(r.resources_ready,false)
         AND coalesce(capability.qualification_readiness,'unknown')='verified') AS dispatch_eligible,
       CASE
         WHEN u.lifecycle_state<>'active' THEN 'unit_not_active'
         WHEN NOT u.dispatchable THEN 'not_a_dispatch_unit'
         WHEN s.operational_status<>'available' THEN 'unit_not_verified_available'
         WHEN coalesce(m.active_members,0)<u.minimum_crew_size THEN 'below_minimum_crew'
         WHEN coalesce(m.supervisory_members,0)<1 THEN 'supervisor_not_present'
         WHEN coalesce(r.resources_ready,false)=false THEN 'resource_shortage_or_unverified'
         WHEN coalesce(capability.qualification_readiness,'unknown')='gap'
           THEN 'capability_qualification_gap'
         WHEN coalesce(capability.qualification_readiness,'unknown')='unknown'
           THEN 'capability_qualification_unknown'
         ELSE 'ready'
       END AS readiness_reason,
       coalesce(r.resources_ready,false) AS resources_ready,
       coalesce(m.supervisory_members,0)::integer AS supervisory_members,
       (NOT u.dispatchable OR coalesce(m.supervisory_members,0)>=1) AS supervision_eligible,
       runtime.world_tick AS readiness_tick,
       coalesce(capability.qualification_readiness,'unknown') AS capability_qualification_readiness,
       coalesce(capability.capability_count,0)::integer AS declared_capability_count,
       coalesce(capability.verified_capability_count,0)::integer AS verified_capability_count
FROM sw_police.unit_profile u
JOIN sw_police.current_organisation_component c ON c.component_id=u.unit_id
CROSS JOIN sw_runtime.state runtime
JOIN sw_police.unit_current_status s USING(unit_id)
LEFT JOIN LATERAL (
  SELECT count(DISTINCT um.membership_id)::integer AS active_members,
         count(DISTINCT um.membership_id) FILTER (
           WHERE rd.rank_order>=2
             AND rd.rank_group IN ('supervisory','management','executive')
         )::integer AS supervisory_members
  FROM sw_police.unit_membership um
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  LEFT JOIN sw_police.career_episode ce
    ON ce.personnel_id=um.personnel_id AND ce.career_status='active'
  LEFT JOIN sw_police.career_current_rank cr
    ON cr.career_id=ce.career_id AND cr.personnel_id=um.personnel_id
  LEFT JOIN sw_police.rank_definition rd ON rd.rank_code=cr.rank_code
  WHERE um.membership_type IN ('primary','attachment','temporary_task_group')
    AND um.effective_from_tick<=runtime.world_tick
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=runtime.world_tick)
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=runtime.world_tick)
    AND sw_police.authorised_post_component_owner_at(um.post_id,runtime.world_tick)=u.unit_id
    AND p.service_state IN ('active','probationary')
) m ON true
LEFT JOIN sw_police.unit_resource_readiness r USING(unit_id)
LEFT JOIN LATERAL (
  SELECT CASE
           WHEN count(*)=0 THEN 'unknown'
           WHEN bool_or(q.qualification_readiness='gap') THEN 'gap'
           WHEN bool_or(q.qualification_readiness='unknown') THEN 'unknown'
           ELSE 'verified'
         END AS qualification_readiness,
         count(*)::integer AS capability_count,
         count(*) FILTER(WHERE q.qualification_readiness='verified')::integer
           AS verified_capability_count
  FROM sw_police.unit_capability_qualification_readiness q
  WHERE q.unit_id=u.unit_id
) capability ON true
WHERE runtime.singleton=1;

COMMIT;
