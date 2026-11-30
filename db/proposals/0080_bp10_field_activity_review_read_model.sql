-- BP10 bounded single-activity review projection, including completed activities.
BEGIN;
CREATE FUNCTION sw_police.field_activity_review(p_field_activity_id uuid)
RETURNS TABLE(
  field_activity_id uuid, deployment_id uuid, unit_id text,
  activity_type text, status text, started_tick bigint, arrived_tick bigint,
  completed_tick bigint, start_location_ref text, arrival_location_ref text,
  actor_ref text, authority_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
  SELECT fa.field_activity_id,fa.deployment_id,d.unit_id,fa.activity_type,
         fa.status,fa.started_tick,fa.arrived_tick,fa.completed_tick,
         fa.start_location_ref,fa.arrival_location_ref,fa.actor_ref,fa.authority_ref
  FROM sw_police.field_activity fa
  JOIN sw_police.unit_deployment d USING(deployment_id)
  WHERE fa.field_activity_id=p_field_activity_id
    AND fa.status IN ('en_route','on_scene','completed','cancelled','handed_over','unable')
  LIMIT 1
$bp10$;
REVOKE ALL ON FUNCTION sw_police.field_activity_review(uuid)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.field_activity_review(uuid)
  TO sw_game_readonly,sw_game_command;
COMMIT;
