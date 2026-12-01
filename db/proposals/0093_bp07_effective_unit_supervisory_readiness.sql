-- BP07 effective-tick staffing and rank-qualified supervision readiness.
-- Disposable/source proposal only; never deploy to production Neon without approval.
BEGIN;

CREATE OR REPLACE VIEW sw_police.unit_current_status AS
SELECT u.unit_id,
       coalesce(s.status,'unavailable') AS operational_status,
       s.effective_tick AS status_effective_tick,
       s.source_ref AS status_source_ref
FROM sw_police.unit_profile u
CROSS JOIN sw_runtime.state runtime
LEFT JOIN LATERAL (
  SELECT status,effective_tick,source_ref
  FROM sw_police.unit_status_event e
  WHERE e.unit_id=u.unit_id
    AND e.effective_tick<=runtime.world_tick
  ORDER BY effective_tick DESC,unit_status_event_id DESC
  LIMIT 1
) s ON true
WHERE runtime.singleton=1;

CREATE OR REPLACE VIEW sw_police.unit_resource_readiness AS
SELECT req.unit_id,
       bool_and(coalesce(av.available_quantity,0)>=req.minimum_quantity) AS resources_ready,
       count(*)::integer AS requirement_count,
       count(*) FILTER(WHERE coalesce(av.available_quantity,0)>=req.minimum_quantity)::integer AS satisfied_requirements
FROM sw_police.unit_resource_requirement req
CROSS JOIN sw_runtime.state runtime
LEFT JOIN LATERAL (
  SELECT count(*)::integer AS available_quantity
  FROM sw_police.resource_allocation ra
  JOIN sw_police.resource_asset a USING(asset_id)
  WHERE ra.unit_id=req.unit_id
    AND a.resource_model_id=req.resource_model_id
    AND ra.status='active'
    AND ra.effective_from_tick<=runtime.world_tick
    AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=runtime.world_tick)
    AND a.lifecycle_state='allocated'
    AND a.serviceability_state='serviceable'
) av ON true
WHERE req.required_for_dispatch
  AND runtime.singleton=1
GROUP BY req.unit_id;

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
         AND coalesce(r.resources_ready,false)) AS dispatch_eligible,
       CASE
         WHEN u.lifecycle_state<>'active' THEN 'unit_not_active'
         WHEN NOT u.dispatchable THEN 'not_a_dispatch_unit'
         WHEN s.operational_status<>'available' THEN 'unit_not_verified_available'
         WHEN coalesce(m.active_members,0)<u.minimum_crew_size THEN 'below_minimum_crew'
         WHEN coalesce(m.supervisory_members,0)<1 THEN 'supervisor_not_present'
         WHEN coalesce(r.resources_ready,false)=false THEN 'resource_shortage_or_unverified'
         ELSE 'ready'
       END AS readiness_reason,
       coalesce(r.resources_ready,false) AS resources_ready,
       coalesce(m.supervisory_members,0)::integer AS supervisory_members,
       (NOT u.dispatchable OR coalesce(m.supervisory_members,0)>=1) AS supervision_eligible,
       runtime.world_tick AS readiness_tick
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
  JOIN sw_police.career_current_post cp
    ON cp.position_appointment_id=um.position_appointment_id
   AND cp.personnel_id=um.personnel_id
   AND cp.post_id=um.post_id
  LEFT JOIN sw_police.career_episode ce
    ON ce.personnel_id=um.personnel_id AND ce.career_status='active'
  LEFT JOIN sw_police.career_current_rank cr
    ON cr.career_id=ce.career_id AND cr.personnel_id=um.personnel_id
  LEFT JOIN sw_police.rank_definition rd ON rd.rank_code=cr.rank_code
  WHERE um.unit_id=u.unit_id
    AND um.membership_type='primary'
    AND um.effective_from_tick<=runtime.world_tick
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=runtime.world_tick)
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=runtime.world_tick)
    AND sw_police.authorised_post_component_owner_at(um.post_id,runtime.world_tick)=u.unit_id
    AND p.service_state IN ('active','probationary')
) m ON true
LEFT JOIN sw_police.unit_resource_readiness r USING(unit_id)
WHERE runtime.singleton=1;

COMMIT;
