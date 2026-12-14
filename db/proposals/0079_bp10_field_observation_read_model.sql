-- BP10 bounded, read-only field observation history projection.
BEGIN;

CREATE FUNCTION sw_police.field_activity_observation_history(
  p_field_activity_id uuid,
  p_limit integer DEFAULT 50
) RETURNS TABLE(
  observation_id uuid,
  field_activity_id uuid,
  observation_type text,
  description text,
  subject_ref text,
  location_ref text,
  observed_tick bigint,
  actor_ref text,
  authority_ref text,
  reason text,
  source_ref text,
  source_event_id bigint
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
  SELECT o.observation_id,o.field_activity_id,o.observation_type,
         o.description,o.subject_ref,o.location_ref,o.observed_tick,
         o.actor_ref,o.authority_ref,o.reason,o.source_ref,o.source_event_id
  FROM sw_police.field_activity_observation o
  WHERE o.field_activity_id=p_field_activity_id
  ORDER BY o.observed_tick DESC,o.observation_id DESC
  LIMIT CASE WHEN p_limit BETWEEN 1 AND 100 THEN p_limit ELSE 50 END
$bp10$;

REVOKE ALL ON FUNCTION sw_police.field_activity_observation_history(uuid,integer)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.field_activity_observation_history(uuid,integer)
  TO sw_game_readonly,sw_game_command;

COMMIT;
