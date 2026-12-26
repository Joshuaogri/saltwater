BEGIN;
SET LOCAL ROLE sw_police_owner;
CREATE FUNCTION sw_police.acknowledge_dispatch_route_update(
 p_update_id uuid,p_actor_ref text,p_authority_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(acknowledgement_id uuid,event_id bigint,replayed boolean)
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp10_ack_compat$
 SELECT * FROM sw_police.acknowledge_dispatch_route_update(
  p_update_id,p_actor_ref,p_authority_ref,
  'BP11:route-update-ack:'||p_update_id::text,
  p_idempotency_key,p_effective_tick
 )
$bp10_ack_compat$;
REVOKE ALL ON FUNCTION sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint)
 TO sw_game_command;
COMMIT;
