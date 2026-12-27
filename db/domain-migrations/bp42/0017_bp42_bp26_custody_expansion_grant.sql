BEGIN;
WITH grants(action,resource_pattern,purpose) AS (
  VALUES ('bp26.custody.control','custody:*','bp26_custody:control')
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
  IF (SELECT count(*) FROM sw_auth.permission_grant
      WHERE action='bp26.custody.control' AND resource_pattern='custody:*'
        AND purpose='bp26_custody:control'
        AND effect='allow' AND principal_kind='player'
        AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL) <> 1
  THEN RAISE EXCEPTION 'BP26 structured custody control grant missing'; END IF;
END
$verify$;
COMMIT;
