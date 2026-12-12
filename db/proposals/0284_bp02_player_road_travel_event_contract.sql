-- BP02 Slice 3 / BP35-BP37: register the player road-journey state event and
-- the narrowly scoped player command permission.
-- Disposable PostgreSQL proposal only. No production Neon writes are authorised.
-- Movement steps are stored on the existing CLOCK_ADVANCE event stream; this
-- proposal deliberately creates no second movement table or simulation clock.
BEGIN;

DO $bp02$
DECLARE
  active_policy text;
BEGIN
  SELECT policy_version INTO active_policy
  FROM sw_auth.policy_version
  WHERE active = true;

  IF active_policy IS NULL THEN
    RAISE EXCEPTION 'BP02 travel precondition failed: no active BP42 policy version';
  END IF;

  INSERT INTO sw_core.event_type(event_code, description)
  VALUES (
    'PLAYER_ROAD_JOURNEY_STATE_CHANGED',
    'Player road journey started, paused, resumed, rerouted, stopped or completed'
  )
  ON CONFLICT (event_code) DO NOTHING;

  IF NOT EXISTS (
    SELECT 1
    FROM sw_auth.permission_grant
    WHERE action = 'player.command.travel'
      AND resource_pattern = 'player:*'
      AND purpose = 'gameplay'
      AND effect = 'allow'
      AND principal_kind = 'player'
      AND principal_id IS NULL
      AND role_code IS NULL
      AND revoked_at IS NULL
  ) THEN
    INSERT INTO sw_auth.permission_grant(
      action, resource_pattern, purpose, effect,
      principal_kind, policy_version
    )
    VALUES (
      'player.command.travel', 'player:*', 'gameplay', 'allow',
      'player', active_policy
    );
  END IF;
END
$bp02$;

COMMIT;
