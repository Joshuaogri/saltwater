-- BP08 downstream temporal-reader integration for BP05 effective-dated ownership.
-- The immutable authorised_post.component_id remains the opening baseline only.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.create_unit_membership_from_post()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08$
DECLARE
  v_unit_id text;
BEGIN
  SELECT p.component_id INTO v_unit_id
  FROM sw_police.authorised_post p
  WHERE p.post_id=NEW.post_id;

  -- BP05 post ownership is independent of reusable position-definition ownership.
  v_unit_id:=sw_police.authorised_post_component_owner_at(
    NEW.post_id,NEW.effective_from_tick
  );

  IF v_unit_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM sw_police.unit_profile u
    JOIN sw_police.organisation_component c ON c.component_id=u.unit_id
    WHERE u.unit_id=v_unit_id AND c.component_type='unit'
  ) THEN
    INSERT INTO sw_police.unit_membership(
      membership_id,personnel_id,unit_id,post_id,position_appointment_id,
      membership_type,effective_from_tick,planned_end_tick,source_ref
    ) VALUES (
      gen_random_uuid(),NEW.personnel_id,v_unit_id,NEW.post_id,
      NEW.position_appointment_id,
      CASE WHEN NEW.appointment_type='substantive' THEN 'primary' ELSE 'attachment' END,
      NEW.effective_from_tick,NEW.effective_to_tick,
      'BP08:career-post:'||NEW.position_appointment_id::text
    );
  END IF;
  RETURN NEW;
END
$bp08$;

CREATE OR REPLACE VIEW sw_police.unit_establishment AS
SELECT u.unit_id,c.official_name,
       count(p.post_id)::integer AS authorised_posts,
       count(p.post_id) FILTER(WHERE p.post_status='vacant')::integer AS vacant_posts,
       count(p.post_id) FILTER(WHERE p.post_status='filled')::integer AS filled_posts
FROM sw_police.unit_profile u
JOIN sw_police.current_organisation_component c ON c.component_id=u.unit_id
CROSS JOIN LATERAL (
  SELECT world_tick FROM sw_runtime.state WHERE singleton=1
) runtime
LEFT JOIN sw_police.authorised_post p
  ON sw_police.authorised_post_component_owner_at(p.post_id,runtime.world_tick)=u.unit_id
GROUP BY u.unit_id,c.official_name;

CREATE OR REPLACE VIEW sw_police.unit_readiness AS
SELECT u.unit_id,c.official_name,u.unit_type_code,u.functional_domain,u.dispatchable,
       u.minimum_crew_size,u.target_crew_size,u.maximum_crew_size,
       coalesce(m.active_members,0)::integer AS active_members,
       s.operational_status,
       (u.lifecycle_state='active' AND u.dispatchable
         AND s.operational_status='available'
         AND coalesce(m.active_members,0)>=u.minimum_crew_size) AS staffing_eligible,
       (u.lifecycle_state='active' AND u.dispatchable
         AND s.operational_status='available'
         AND coalesce(m.active_members,0)>=u.minimum_crew_size
         AND coalesce(r.resources_ready,false)) AS dispatch_eligible,
       CASE
         WHEN u.lifecycle_state<>'active' THEN 'unit_not_active'
         WHEN NOT u.dispatchable THEN 'not_a_dispatch_unit'
         WHEN s.operational_status<>'available' THEN 'unit_not_verified_available'
         WHEN coalesce(m.active_members,0)<u.minimum_crew_size THEN 'below_minimum_crew'
         WHEN coalesce(r.resources_ready,false)=false THEN 'resource_shortage_or_unverified'
         ELSE 'ready'
       END AS readiness_reason,
       coalesce(r.resources_ready,false) AS resources_ready
FROM sw_police.unit_profile u
JOIN sw_police.current_organisation_component c ON c.component_id=u.unit_id
JOIN sw_police.unit_current_status s USING(unit_id)
CROSS JOIN LATERAL (
  SELECT world_tick FROM sw_runtime.state WHERE singleton=1
) runtime
LEFT JOIN LATERAL (
  SELECT count(*) AS active_members
  FROM sw_police.unit_membership um
  JOIN sw_police.personnel_service_current p ON p.personnel_id=um.personnel_id
  WHERE sw_police.authorised_post_component_owner_at(um.post_id,runtime.world_tick)=u.unit_id
    AND um.effective_from_tick<=runtime.world_tick
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=runtime.world_tick)
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=runtime.world_tick)
    AND p.service_state IN ('active','probationary')
) m ON true
LEFT JOIN sw_police.unit_resource_readiness r USING(unit_id);

COMMIT;
