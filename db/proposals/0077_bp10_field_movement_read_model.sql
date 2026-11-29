-- BP10 bounded movement history projection; direct event-table access remains denied.
BEGIN;
CREATE FUNCTION sw_police.current_field_activity_movements(
  p_field_activity_id uuid,
  p_limit integer DEFAULT 50
)
RETURNS TABLE(
  movement_event_id bigint,
  field_activity_id uuid,
  sequence_no integer,
  from_location_ref text,
  to_location_ref text,
  effective_tick bigint,
  actor_ref text,
  authority_ref text,
  reason text,
  source_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
  SELECT me.movement_event_id,me.field_activity_id,me.sequence_no,
         me.from_location_ref,me.to_location_ref,me.effective_tick,
         me.actor_ref,me.authority_ref,me.reason,me.source_ref
  FROM sw_police.field_activity_movement_event AS me
  JOIN sw_police.field_activity AS fa USING(field_activity_id)
  WHERE me.field_activity_id=p_field_activity_id
    AND fa.status IN ('en_route','on_scene','completed')
  ORDER BY me.sequence_no DESC
  LIMIT CASE WHEN p_limit BETWEEN 1 AND 100 THEN p_limit ELSE 50 END;
$bp10$;
REVOKE ALL ON FUNCTION sw_police.current_field_activity_movements(uuid,integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.current_field_activity_movements(uuid,integer)
  TO sw_game_readonly,sw_game_command;
COMMIT;
