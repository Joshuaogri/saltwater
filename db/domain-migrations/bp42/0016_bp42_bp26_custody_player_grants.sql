BEGIN;

-- BP26 player commands and BP38 canonical custody episode operations.
WITH grants(action,resource_pattern,purpose) AS (
 VALUES
 ('player.command.custody','player:*','gameplay'),
 ('list','custody:register','bp26_custody:list'),
 ('read','custody:*','bp26_custody:show'),
 ('bp26.custody.intake','custody:register','bp26_custody:intake'),
 ('bp26.custody.check','custody:*','bp26_custody:check'),
 ('bp26.custody.contact','custody:*','bp26_custody:contact'),
 ('bp26.custody.release','custody:*','bp26_custody:release'),
 ('bp26.custody.transfer','custody:*','bp26_custody:transfer'),
 ('bp26.custody.resolve','custody:*','bp26_custody:resolve'),
 ('read','case:*','bp26_custody:intake:case'),
 ('read','person:*','bp26_custody:intake:person'),
 ('read','arrest:*','bp26_custody:intake:arrest'),
 ('read','facility:*','bp26_custody:intake:facility'),
 ('read','cell:*','bp26_custody:intake:cell'),
 ('read','contact:*','bp26_custody:contact:reference'),
 ('read','case:*','bp26_custody:show:case'),
 ('read','person:*','bp26_custody:show:person'),
 ('read','arrest:*','bp26_custody:show:arrest'),
 ('read','record-set:custody:custody.episode','canonical_record_create'),
 ('correct','record:custody:custody.episode:*','canonical_record_correct'),
 ('find','reference:bp26:custody:*','canonical_record_lookup'),
 ('list','record-set:custody:custody.episode','canonical_record_list'),
 ('read','record:custody:custody.episode:*','canonical_record_read'),
 ('read','source:bp26:custody:*','canonical_record_source'),
 ('read','reference:bp26:custody:*','canonical_record_reference'),
 ('read_field','record:custody:custody.episode:*/field/*','canonical_record_field')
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
  WHERE existing.action=g.action AND existing.resource_pattern=g.resource_pattern
    AND existing.purpose=g.purpose AND existing.effect='allow'
    AND existing.principal_kind='player'
    AND existing.policy_version='BP42-PLAYER-BASELINE-V1'
    AND existing.revoked_at IS NULL
);

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='player.command.custody' AND resource_pattern='player:*'
      AND purpose='gameplay' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP26 player command grant missing'; END IF;
  IF (SELECT count(*) FROM sw_auth.permission_grant
      WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND principal_kind='player'
        AND effect='allow' AND revoked_at IS NULL
        AND purpose='canonical_record_create'
        AND resource_pattern='record-set:custody:custody.episode') <> 1
  THEN RAISE EXCEPTION 'BP26 canonical create grant missing'; END IF;
  IF EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND principal_kind='player'
      AND effect='allow' AND revoked_at IS NULL AND purpose LIKE 'bp26_%'
      AND (resource_pattern ILIKE '%hidden_truth%' OR resource_pattern ILIKE '%hidden-truth%')
  ) THEN RAISE EXCEPTION 'BP26 must not receive hidden-truth access'; END IF;
END
$verify$;

COMMIT;
