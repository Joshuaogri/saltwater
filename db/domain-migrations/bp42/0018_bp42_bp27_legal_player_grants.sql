BEGIN;
WITH grants(action,resource_pattern,purpose) AS (
 VALUES
 ('player.command.legal','player:*','gameplay'),
 ('list','legal:register','bp27_legal:list'),
 ('read','legal:*','bp27_legal:show'),
 ('bp27.legal.create','legal:register','bp27_legal:create'),
 ('bp27.legal.submit','legal:*','bp27_legal:submit'),
 ('bp27.legal.decide','legal:*','bp27_legal:decide'),
 ('bp27.legal.disclose','legal:*','bp27_legal:disclose'),
 ('bp27.legal.file','legal:*','bp27_legal:file'),
 ('read','case:*','bp27_legal:list:case'),
 ('read','person:*','bp27_legal:list:person'),
 ('read','source:*','bp27_legal:list:source'),
 ('read','case:*','bp27_legal:create:case'),
 ('read','person:*','bp27_legal:create:person'),
 ('read','source:*','bp27_legal:create:source'),
 ('read','case:*','bp27_legal:show:case'),
 ('read','person:*','bp27_legal:show:person'),
 ('read','source:*','bp27_legal:show:source'),
 ('read','case:*','bp27_legal:submit:case'),
 ('read','person:*','bp27_legal:submit:person'),
 ('read','source:*','bp27_legal:submit:source'),
 ('read','case:*','bp27_legal:decide:case'),
 ('read','person:*','bp27_legal:decide:person'),
 ('read','source:*','bp27_legal:decide:source'),
 ('read','case:*','bp27_legal:disclose:case'),
 ('read','person:*','bp27_legal:disclose:person'),
 ('read','source:*','bp27_legal:disclose:source'),
 ('read','case:*','bp27_legal:file:case'),
 ('read','person:*','bp27_legal:file:person'),
 ('read','source:*','bp27_legal:file:source'),
 ('read','offence:*','bp27_legal:create:offence'),
 ('read','court:*','bp27_legal:file:court'),
 ('read','court:*','bp27_legal:show:court'),
 ('create','record-set:legal:legal.referral','canonical_record_create'),
 ('correct','record:legal:legal.referral:*','canonical_record_correct'),
 ('find','reference:bp27:legal-referral:*','canonical_record_lookup'),
 ('list','record-set:legal:legal.referral','canonical_record_list'),
 ('read','record:legal:legal.referral:*','canonical_record_read'),
 ('read','source:bp27:legal-referral:*','canonical_record_source'),
 ('read','reference:bp27:legal-referral:*','canonical_record_reference'),
 ('read_field','record:legal:legal.referral:*/field/*','canonical_record_field')
)
INSERT INTO sw_auth.permission_grant(action,resource_pattern,purpose,effect,principal_kind,policy_version,valid_from)
SELECT g.action,g.resource_pattern,g.purpose,'allow','player','BP42-PLAYER-BASELINE-V1',clock_timestamp()
FROM grants g
WHERE EXISTS (SELECT 1 FROM sw_auth.policy_version WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND active)
AND NOT EXISTS (
 SELECT 1 FROM sw_auth.permission_grant e
 WHERE e.action=g.action AND e.resource_pattern=g.resource_pattern AND e.purpose=g.purpose
 AND e.effect='allow' AND e.principal_kind='player'
 AND e.policy_version='BP42-PLAYER-BASELINE-V1' AND e.revoked_at IS NULL
);
DO $verify$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM sw_auth.permission_grant WHERE action='player.command.legal'
   AND resource_pattern='player:*' AND purpose='gameplay'
   AND policy_version='BP42-PLAYER-BASELINE-V1' AND principal_kind='player'
   AND effect='allow' AND revoked_at IS NULL)
 THEN RAISE EXCEPTION 'BP27 player legal command grant is missing'; END IF;
 IF (SELECT count(*) FROM sw_auth.permission_grant WHERE policy_version='BP42-PLAYER-BASELINE-V1'
   AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
   AND purpose LIKE 'bp27_legal:%') <> 31
 THEN RAISE EXCEPTION 'BP27 scoped legal permission inventory is incomplete'; END IF;
 IF (SELECT count(*) FROM sw_auth.permission_grant WHERE policy_version='BP42-PLAYER-BASELINE-V1'
   AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
   AND purpose LIKE 'canonical_record_%' AND resource_pattern IN ('record-set:legal:legal.referral','record:legal:legal.referral:*','reference:bp27:legal-referral:*','source:bp27:legal-referral:*','record:legal:legal.referral:*/field/*')) <> 8
 THEN RAISE EXCEPTION 'BP27 canonical-record grants are incomplete'; END IF;
 IF EXISTS (SELECT 1 FROM sw_auth.permission_grant WHERE policy_version='BP42-PLAYER-BASELINE-V1'
   AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
   AND purpose LIKE 'bp27_legal:%'
   AND (resource_pattern ILIKE '%hidden_truth%' OR resource_pattern ILIKE '%hidden-truth%'))
 THEN RAISE EXCEPTION 'BP27 must not receive hidden-truth access'; END IF;
END
$verify$;
COMMIT;
