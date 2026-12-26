-- BP30 narrow reader: enumerate only currently effective decisions for one actor/action/scope.
-- The game-command role still receives no direct governance-table access.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_governance.governance_decision') IS NULL
     OR to_regclass('sw_governance.authority_grant') IS NULL
     OR to_regclass('sw_governance.authority_grant_event') IS NULL
     OR to_regrole('sw_game_command') IS NULL
     OR to_regrole('sw_game_readonly') IS NULL THEN
    RAISE EXCEPTION 'BP30 0007 prerequisites are missing';
  END IF;
END
$preflight$;

CREATE FUNCTION sw_governance.bp30_authorised_decision_refs(
  p_actor_ref text,
  p_action text,
  p_scope_kind text,
  p_scope_ref text,
  p_tick bigint
)
RETURNS TABLE(decision_id text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30$
  SELECT d.decision_id
  FROM sw_governance.governance_decision d
  JOIN sw_governance.authority_grant g
    ON g.authority_grant_id=d.authority_grant_id
  WHERE p_actor_ref IS NOT NULL AND length(trim(p_actor_ref))>0
    AND p_action IS NOT NULL AND length(trim(p_action))>0
    AND p_scope_kind IS NOT NULL AND length(trim(p_scope_kind))>0
    AND p_scope_ref IS NOT NULL AND length(trim(p_scope_ref))>0
    AND p_tick>=0
    AND d.decision_status IN ('approved','approved_with_conditions')
    AND d.approver_ref=p_actor_ref
    AND d.decision_class=p_action
    AND d.scope_kind=p_scope_kind
    AND d.scope_ref=p_scope_ref
    AND d.effective_tick<=p_tick
    AND (d.expires_tick IS NULL OR p_tick<d.expires_tick)
    AND g.recipient_ref=d.approver_ref
    AND g.permitted_action=p_action
    AND g.scope_kind=p_scope_kind
    AND g.scope_ref=p_scope_ref
    AND g.effective_from_tick<=p_tick
    AND (g.effective_to_tick IS NULL OR p_tick<g.effective_to_tick)
    AND NOT EXISTS (
      SELECT 1 FROM sw_governance.authority_grant_event e
      WHERE e.authority_grant_id=g.authority_grant_id
        AND e.effective_tick<=p_tick
        AND e.event_kind IN ('suspended','revoked')
        AND NOT EXISTS (
          SELECT 1 FROM sw_governance.authority_grant_event r
          WHERE r.authority_grant_id=e.authority_grant_id
            AND r.effective_tick>e.effective_tick
            AND r.effective_tick<=p_tick
            AND r.event_kind='reactivated'
        )
    )
  ORDER BY d.effective_tick DESC,d.decision_id
$bp30$;

ALTER FUNCTION sw_governance.bp30_authorised_decision_refs(text,text,text,text,bigint)
  OWNER TO sw_governance_owner;
REVOKE ALL ON FUNCTION sw_governance.bp30_authorised_decision_refs(text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.bp30_authorised_decision_refs(text,text,text,text,bigint)
  TO sw_game_command;

COMMIT;
