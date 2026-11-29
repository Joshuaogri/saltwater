-- BP06 temporal personnel supervision readers backed by BP05 post reporting and BP07 occupancy.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.personnel_supervision_links_at_tick(p_tick bigint)
RETURNS SETOF sw_police.personnel_supervision_link
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp06$
  SELECT l.*
  FROM sw_police.personnel_supervision_link l
  WHERE p_tick>=0
    AND l.effective_from_tick<=p_tick
    AND (l.effective_to_tick IS NULL OR l.effective_to_tick>=p_tick)
  ORDER BY l.effective_from_tick,l.supervision_link_id
$bp06$;

CREATE OR REPLACE FUNCTION sw_police.personnel_reporting_at_tick(p_tick bigint)
RETURNS TABLE(
  relationship_id text,
  relationship_type text,
  relationship_scope text,
  subordinate_post_id text,
  supervisor_post_id text,
  supervisee_personnel_id uuid,
  supervisor_personnel_id uuid,
  supervisee_appointment_id uuid,
  supervisor_appointment_id uuid,
  effective_from_tick bigint,
  effective_to_tick bigint
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp06$
  SELECT r.relationship_id,r.relationship_type,r.relationship_scope,
         r.subordinate_post_id,r.supervisor_post_id,
         subordinate.personnel_id,supervisor.personnel_id,
         subordinate.position_appointment_id,supervisor.position_appointment_id,
         r.effective_from_tick,r.effective_to_tick
  FROM sw_police.position_reporting_at_tick(p_tick) r
  JOIN sw_police.career_post_appointment subordinate
    ON subordinate.post_id=r.subordinate_post_id
   AND subordinate.effective_from_tick<=p_tick
   AND (subordinate.effective_to_tick IS NULL OR subordinate.effective_to_tick>=p_tick)
  JOIN sw_police.personnel_service_engagement subordinate_service
    ON subordinate_service.personnel_id=subordinate.personnel_id
   AND subordinate_service.is_primary
   AND subordinate_service.effective_from_tick<=p_tick
   AND (subordinate_service.effective_to_tick IS NULL OR subordinate_service.effective_to_tick>=p_tick)
  LEFT JOIN sw_police.career_post_appointment supervisor
    ON supervisor.post_id=r.supervisor_post_id
   AND supervisor.effective_from_tick<=p_tick
   AND (supervisor.effective_to_tick IS NULL OR supervisor.effective_to_tick>=p_tick)
  LEFT JOIN sw_police.personnel_service_engagement supervisor_service
    ON supervisor_service.personnel_id=supervisor.personnel_id
   AND supervisor_service.is_primary
   AND supervisor_service.effective_from_tick<=p_tick
   AND (supervisor_service.effective_to_tick IS NULL OR supervisor_service.effective_to_tick>=p_tick)
  WHERE p_tick>=0
    AND (supervisor.position_appointment_id IS NULL OR supervisor_service.appointment_id IS NOT NULL)
  ORDER BY r.relationship_id,subordinate.position_appointment_id
$bp06$;

CREATE OR REPLACE VIEW sw_police.personnel_supervision_current AS
SELECT l.*
FROM sw_runtime.state runtime
CROSS JOIN LATERAL sw_police.personnel_supervision_links_at_tick(runtime.world_tick) l
WHERE runtime.singleton=1;

CREATE OR REPLACE VIEW sw_police.personnel_reporting_current AS
SELECT r.*
FROM sw_runtime.state runtime
CROSS JOIN LATERAL sw_police.personnel_reporting_at_tick(runtime.world_tick) r
WHERE runtime.singleton=1;

REVOKE ALL ON FUNCTION sw_police.personnel_supervision_links_at_tick(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.personnel_reporting_at_tick(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.personnel_supervision_links_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.personnel_reporting_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.personnel_supervision_current,sw_police.personnel_reporting_current
  TO sw_game_readonly,sw_game_command;

COMMIT;
