BEGIN;

-- BP25 player commands and BP38 canonical record permissions.
WITH grants(action,resource_pattern,purpose) AS (
 VALUES
 ('player.command.arrest','player:*','gameplay'),
 ('list','arrest:register','bp25_arrest:list'),
 ('read','arrest:*','bp25_arrest:show'),
 ('bp25.arrest.consider','arrest:register','bp25_arrest:consider'),
 ('bp25.arrest.decide','arrest:*','bp25_arrest:decide'),
 ('bp25.arrest.execute','arrest:*','bp25_arrest:execute'),
 ('bp25.warrant.create','warrant:register','bp25_warrant:create'),
 ('bp25.warrant.decide','warrant:*','bp25_warrant:decide'),
 ('bp25.warrant.update','warrant:*','bp25_warrant:update'),
 ('bp25.search.create','search:register','bp25_search:create'),
 ('read','search:*','bp25_search:show'),
 ('bp25.search.state','search:*','bp25_search:search-state'),
 ('bp25.search.seizure','search:*','bp25_search:seizure'),

 ('read','case:*','bp25_arrest:consider:case'),
 ('read','case:*','bp25_arrest:list:case'),
 ('read','case:*','bp25_arrest:show:case'),
 ('read','person:*','bp25_arrest:consider:person'),
 ('read','person:*','bp25_arrest:list:person'),
 ('read','person:*','bp25_arrest:show:person'),
 ('read','ground:*','bp25_arrest:consider:ground'),
 ('read','ground:*','bp25_arrest:list:ground'),
 ('read','ground:*','bp25_arrest:show:ground'),
 ('read','case:*','bp25_warrant:create:case'),
 ('read','case:*','bp25_warrant:warrant-show:case'),
 ('read','case:*','bp25_search:create:case'),
 ('read','case:*','bp25_search:search-show:case'),
 ('read','scope:*','bp25_warrant:create:scope'),
 ('read','scope:*','bp25_warrant:warrant-show:scope'),
 ('read','scope:*','bp25_search:create:scope'),
 ('read','scope:*','bp25_search:search-show:scope'),
 ('read','target:*','bp25_arrest:list:target'),
 ('read','target:*','bp25_warrant:create:target'),
 ('read','target:*','bp25_warrant:warrant-show:target'),
 ('read','target:*','bp25_search:create:target'),
 ('read','target:*','bp25_search:search-show:target'),
 ('read','exhibit:*','bp25_search:seizure:exhibit'),
 ('read','exhibit:*','bp25_search:search-show:exhibit'),

 ('create','record-set:arrests:arrest.record','canonical_record_create'),
 ('correct','record:arrests:arrest.record:*','canonical_record_correct'),
 ('find','reference:bp25:arrest:*','canonical_record_lookup'),
 ('list','record-set:arrests:arrest.record','canonical_record_list'),
 ('read','record:arrests:arrest.record:*','canonical_record_read'),
 ('read','source:bp25:arrest:*','canonical_record_source'),
 ('read','reference:bp25:arrest:*','canonical_record_reference'),
 ('read_field','record:arrests:arrest.record:*/field/*','canonical_record_field'),

 ('create','record-set:arrests:warrant.record','canonical_record_create'),
 ('correct','record:arrests:warrant.record:*','canonical_record_correct'),
 ('find','reference:bp25:warrant:*','canonical_record_lookup'),
 ('list','record-set:arrests:warrant.record','canonical_record_list'),
 ('read','record:arrests:warrant.record:*','canonical_record_read'),
 ('read','source:bp25:warrant:*','canonical_record_source'),
 ('read','reference:bp25:warrant:*','canonical_record_reference'),
 ('read_field','record:arrests:warrant.record:*/field/*','canonical_record_field'),

 ('create','record-set:arrests:search.record','canonical_record_create'),
 ('correct','record:arrests:search.record:*','canonical_record_correct'),
 ('find','reference:bp25:search:*','canonical_record_lookup'),
 ('list','record-set:arrests:search.record','canonical_record_list'),
 ('read','record:arrests:search.record:*','canonical_record_read'),
 ('read','source:bp25:search:*','canonical_record_source'),
 ('read','reference:bp25:search:*','canonical_record_reference'),
 ('read_field','record:arrests:search.record:*/field/*','canonical_record_field')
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
    WHERE action='player.command.arrest' AND resource_pattern='player:*'
      AND purpose='gameplay' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP25 player command grant is missing'; END IF;
  IF (SELECT count(*) FROM sw_auth.permission_grant
      WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND principal_kind='player'
        AND effect='allow' AND revoked_at IS NULL
        AND purpose='canonical_record_create'
        AND resource_pattern LIKE 'record-set:arrests:%') <> 3
  THEN RAISE EXCEPTION 'BP25 canonical create grants are incomplete'; END IF;
  IF EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND principal_kind='player'
      AND effect='allow' AND revoked_at IS NULL AND purpose LIKE 'bp25_%'
      AND (resource_pattern ILIKE '%hidden_truth%' OR resource_pattern ILIKE '%hidden-truth%')
  ) THEN RAISE EXCEPTION 'BP25 must not receive hidden-truth access'; END IF;
END
$verify$;

COMMIT;
