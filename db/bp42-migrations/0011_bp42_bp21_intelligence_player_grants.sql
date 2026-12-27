-- BP42 grants the standalone player access to the BP21 intelligence command surface.
-- All fine-grained permissions are purpose-scoped; record/source reads still pass through BP36.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_auth_owner;

WITH grants(action,resource_pattern,purpose) AS (
 VALUES
 ('player.command.intelligence','player:*','gameplay'),
 ('list','intelligence:register','bp21_intelligence:list'),
 ('bp21.intelligence.receive','intelligence:register','bp21_intelligence:receive'),
 ('read','intelligence:*','bp21_intelligence:show'),
 ('bp21.intelligence.evaluate','intelligence:*','bp21_intelligence:evaluate'),
 ('bp21.intelligence.link','intelligence:*','bp21_intelligence:link'),
 ('bp21.intelligence.supersede','intelligence:*','bp21_intelligence:supersede'),
 ('bp21.intelligence.withdraw','intelligence:*','bp21_intelligence:withdraw'),
 ('bp21.intelligence.product','intelligence:products','bp21_intelligence:product'),
 ('bp21.intelligence.disseminate','intelligence:*','bp21_intelligence:disseminate'),
 ('bp21.intelligence.receive','recipient:*','bp21_intelligence:recipient'),
 ('read','source:*','bp21_intelligence:receive:source'),
 ('read','source:*','bp21_intelligence:receive:origin:source'),
 ('read','source:*','bp21_intelligence:show:source'),
 ('read','source:*','bp21_intelligence:evaluate:source'),
 ('read','source:*','bp21_intelligence:link:source'),
 ('read','source:*','bp21_intelligence:product:source'),
 ('read','source:*','bp21_intelligence:disseminate:source'),
 ('read','intelligence:*','bp21_intelligence:product:source'),
 ('read','intelligence:*','bp21_intelligence:disseminate:source')
)
INSERT INTO sw_auth.permission_grant(
 action,resource_pattern,purpose,effect,principal_kind,policy_version,valid_from
)
SELECT g.action,g.resource_pattern,g.purpose,'allow','player',
       'BP42-PLAYER-BASELINE-V1',clock_timestamp()
FROM grants g
WHERE EXISTS (
  SELECT 1 FROM sw_auth.policy_version
  WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND active
)
AND NOT EXISTS (
  SELECT 1 FROM sw_auth.permission_grant existing
  WHERE existing.action=g.action
    AND existing.resource_pattern=g.resource_pattern
    AND existing.purpose=g.purpose
    AND existing.effect='allow'
    AND existing.principal_kind='player'
    AND existing.policy_version='BP42-PLAYER-BASELINE-V1'
    AND existing.revoked_at IS NULL
);

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='player.command.intelligence'
      AND resource_pattern='player:*' AND purpose='gameplay'
      AND principal_kind='player' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP21 player command grant is missing'; END IF;
END
$verify$;

RESET ROLE;
COMMIT;
