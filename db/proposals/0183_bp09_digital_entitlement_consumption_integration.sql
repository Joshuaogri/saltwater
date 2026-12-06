-- BP09 digital entitlement consumption integration.
-- Adds a shared, read-only authorisation predicate and capacity/expiry projections.
-- Consuming blueprints must call the predicate at their own command boundary.
-- Proposal only; depends on 0166 and is not applied to Neon or tested.
BEGIN;

CREATE VIEW sw_police.digital_resource_capacity_status AS
SELECT c.digital_resource_id,c.resource_code,c.resource_name,c.capacity,c.active,
 s.world_tick,
 count(e.entitlement_id) FILTER (
  WHERE e.entitlement_state IN ('active','suspended')
    AND (e.valid_until_tick IS NULL OR e.valid_until_tick>s.world_tick)
 )::integer AS committed_entitlements,
 greatest(c.capacity-count(e.entitlement_id) FILTER (
  WHERE e.entitlement_state IN ('active','suspended')
    AND (e.valid_until_tick IS NULL OR e.valid_until_tick>s.world_tick)
 ),0)::integer AS remaining_capacity
FROM sw_police.digital_resource_catalog c
CROSS JOIN sw_runtime.state s
LEFT JOIN sw_police.digital_entitlement e
 ON e.digital_resource_id=c.digital_resource_id
WHERE s.singleton=1
GROUP BY c.digital_resource_id,c.resource_code,c.resource_name,c.capacity,c.active,s.world_tick;

CREATE FUNCTION sw_police.digital_entitlement_allows(
 p_resource_code text,
 p_subject_kind text,
 p_subject_ref text,
 p_scope_ref text,
 p_at_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $digital_entitlement_allows$
 SELECT CASE
  WHEN p_resource_code IS NULL OR p_subject_kind IS NULL
    OR p_subject_ref IS NULL OR p_scope_ref IS NULL
    OR p_at_tick IS NULL OR p_at_tick<0 THEN false
  ELSE EXISTS(
   SELECT 1
   FROM sw_police.digital_entitlement_status e
   JOIN sw_police.digital_resource_catalog c
    ON c.digital_resource_id=e.digital_resource_id
   WHERE c.resource_code=p_resource_code
    AND c.active=true
    AND e.subject_kind=p_subject_kind
    AND e.subject_ref=p_subject_ref
    AND e.scope_ref=p_scope_ref
    AND e.effective_status='active'
    AND p_at_tick=(SELECT s.world_tick FROM sw_runtime.state s
      WHERE s.singleton=1 AND s.state=2 AND s.player_present)
    AND e.valid_from_tick<=p_at_tick
    AND (e.valid_until_tick IS NULL OR e.valid_until_tick>p_at_tick)
  )
 END
$digital_entitlement_allows$;

COMMENT ON FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint) IS
 'BP09 shared entitlement check for consuming systems. Requires exact resource, subject and scope match at the current BP37 tick while the simulation is running and the player is present; a caller-supplied tick that differs from trusted world time returns false. No wildcard inheritance or credential disclosure. A true result is not a substitute for BP30 authority, authentication, device security or operational task approval.';
COMMENT ON VIEW sw_police.digital_resource_capacity_status IS
 'Tick-aware digital entitlement seat/capacity projection. Suspended entitlements continue to consume capacity until revoked or expired; future grants reserve capacity.';

REVOKE ALL ON sw_police.digital_resource_capacity_status FROM PUBLIC,sw_game_command;
GRANT SELECT ON sw_police.digital_resource_capacity_status TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint)
 TO sw_game_readonly,sw_game_command;

COMMIT;
