-- BP02 runtime player road-travel event and permission contract.
-- Independent BP02 domain migration, following 0003_runtime_identity_bridge.
-- Adds one event type and one player permission only: no table, index, clock,
-- geography, person, or gameplay-state data is created by this migration.
-- Apply only to the approved Saltwater runtime branch after explicit approval.
BEGIN;

DO $preflight$
DECLARE
  active_policy_count integer;
  event_metadata_columns integer;
BEGIN
  IF to_regclass('sw_core.event_type') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regclass('sw_auth.permission_grant') IS NULL
     OR to_regclass('sw_auth.policy_version') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL THEN
    RAISE EXCEPTION 'BP02 travel requires the existing event, permission and runtime foundations';
  END IF;

  SELECT count(*) INTO active_policy_count
  FROM sw_auth.policy_version
  WHERE active = true;
  IF active_policy_count <> 1 THEN
    RAISE EXCEPTION 'BP02 travel requires exactly one active BP42 policy version; found %',
      active_policy_count;
  END IF;

  SELECT count(*) INTO event_metadata_columns
  FROM information_schema.columns
  WHERE table_schema='sw_core'
    AND table_name='simulation_event'
    AND column_name IN (
      'correlation_id','idempotency_key','subject_kind','subject_id',
      'source_ref','attributes','world_tick'
    );
  IF event_metadata_columns <> 7 THEN
    RAISE EXCEPTION 'BP02 travel requires the existing typed simulation-event metadata columns';
  END IF;
END
$preflight$;

INSERT INTO sw_core.event_type(event_code, description)
VALUES (
  'PLAYER_ROAD_JOURNEY_STATE_CHANGED',
  'Player road journey started, stopped or completed'
)
ON CONFLICT (event_code) DO NOTHING;

DO $event_type_check$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.event_type
    WHERE event_code='PLAYER_ROAD_JOURNEY_STATE_CHANGED'
      AND description='Player road journey started, paused, resumed, rerouted, stopped or completed'
  ) THEN
    RAISE EXCEPTION 'BP02 travel event code already exists with a conflicting description';
  END IF;
END
$event_type_check$;

INSERT INTO sw_auth.permission_grant(
  action, resource_pattern, purpose, effect,
  principal_kind, policy_version
)
SELECT
  'player.command.travel', 'player:*', 'gameplay', 'allow',
  'player', pv.policy_version
FROM sw_auth.policy_version pv
WHERE pv.active = true
  AND NOT EXISTS (
    SELECT 1
    FROM sw_auth.permission_grant g
    WHERE g.action='player.command.travel'
      AND g.resource_pattern='player:*'
      AND g.purpose='gameplay'
      AND g.effect='allow'
      AND g.principal_kind='player'
      AND g.principal_id IS NULL
      AND g.role_code IS NULL
      AND g.revoked_at IS NULL
      AND g.valid_from <= transaction_timestamp()
      AND (g.expires_at IS NULL OR g.expires_at > transaction_timestamp())
      AND g.policy_version=pv.policy_version
  );

DO $permission_check$
DECLARE
  active_policy text;
  matching_grants integer;
BEGIN
  SELECT policy_version INTO active_policy
  FROM sw_auth.policy_version
  WHERE active = true;

  SELECT count(*) INTO matching_grants
  FROM sw_auth.permission_grant
  WHERE action='player.command.travel'
    AND resource_pattern='player:*'
    AND purpose='gameplay'
    AND effect='allow'
    AND principal_kind='player'
    AND principal_id IS NULL
    AND role_code IS NULL
    AND revoked_at IS NULL
    AND valid_from <= transaction_timestamp()
    AND (expires_at IS NULL OR expires_at > transaction_timestamp())
    AND policy_version=active_policy;

  IF matching_grants <> 1 THEN
    RAISE EXCEPTION 'BP02 travel expected one active player command grant; found %',
      matching_grants;
  END IF;
END
$permission_check$;

COMMIT;
