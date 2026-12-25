BEGIN;
CREATE FUNCTION sw_police.current_field_activities(p_limit integer DEFAULT 50)
RETURNS TABLE(
  field_activity_id uuid, deployment_id uuid, unit_id text,
  activity_type text, status text, started_tick bigint, arrived_tick bigint,
  start_location_ref text, arrival_location_ref text, actor_ref text, authority_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
  SELECT fa.field_activity_id, fa.deployment_id, d.unit_id, fa.activity_type,
         fa.status, fa.started_tick, fa.arrived_tick, fa.start_location_ref,
         fa.arrival_location_ref, fa.actor_ref, fa.authority_ref
  FROM sw_police.field_activity AS fa
  JOIN sw_police.unit_deployment AS d USING(deployment_id)
  WHERE fa.status IN ('en_route','on_scene')
  ORDER BY fa.started_tick,fa.field_activity_id
  LIMIT CASE WHEN p_limit BETWEEN 1 AND 100 THEN p_limit ELSE 50 END;
$bp10$;
REVOKE ALL ON FUNCTION sw_police.current_field_activities(integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.current_field_activities(integer)
  TO sw_game_readonly,sw_game_command;
COMMIT;
