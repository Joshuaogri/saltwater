BEGIN;

-- BP23 owns exhibit identity and custody. BP42 grants the player only the
-- scoped exhibit actions and BP38 canonical-record operations required here.
WITH grants(action,resource_pattern,purpose) AS (
 VALUES
 ('player.command.evidence','player:*','gameplay'),
 ('bp23.evidence.register','evidence:register','bp23_evidence:register'),
 ('list','evidence:register','bp23_evidence:list'),
 ('read','exhibit:*','bp23_evidence:show'),
 ('export','exhibit:*','bp23_evidence:export'),

 ('bp23.evidence.custody','exhibit:*','bp23_evidence:custody'),
 ('bp23.evidence.transfer','exhibit:*','bp23_evidence:transfer'),
 ('bp23.evidence.accept','exhibit:*','bp23_evidence:accept'),
 ('bp23.evidence.reject','exhibit:*','bp23_evidence:reject'),
 ('bp23.evidence.condition','exhibit:*','bp23_evidence:condition'),
 ('bp23.evidence.package','exhibit:*','bp23_evidence:package'),
 ('bp23.evidence.forensic-submit','exhibit:*','bp23_evidence:forensic-submit'),
 ('bp23.evidence.forensic-return','exhibit:*','bp23_evidence:forensic-return'),
 ('bp23.evidence.quarantine','exhibit:*','bp23_evidence:quarantine'),
 ('bp23.evidence.recovery','exhibit:*','bp23_evidence:recovery'),
 ('bp23.evidence.digital','exhibit:*','bp23_evidence:digital'),
 ('bp23.evidence.access','exhibit:*','bp23_evidence:access'),
 ('bp23.evidence.disclose','exhibit:*','bp23_evidence:disclose'),
 ('bp23.evidence.court','exhibit:*','bp23_evidence:court'),
 ('bp23.evidence.retention','exhibit:*','bp23_evidence:retention'),
 ('bp23.evidence.dispose','exhibit:*','bp23_evidence:dispose'),
 ('bp23.evidence.exception','exhibit:*','bp23_evidence:exception'),
 ('bp23.evidence.resolve-exception','exhibit:*','bp23_evidence:resolve-exception'),
 ('bp23.evidence.correct','exhibit:*','bp23_evidence:correct'),

 ('read','source:*','bp23_evidence:source'),
 ('read','source:*','bp23_evidence:show:source'),
 ('read','source:*','bp23_evidence:export:source'),
 ('read','source:*','bp23_evidence:list:source'),
 ('read','scene:*','bp23_evidence:list:scene'),
 ('read','case:*','bp23_evidence:list:case'),
 ('read','custodian:*','bp23_evidence:list:custodian'),
 ('read','exhibit:*','bp23_evidence:list:record'),
 ('read_field','exhibit:*/field/*','bp23_evidence:list'),

 ('read','scene:*','bp23_evidence:linked_record'),
 ('read','case:*','bp23_evidence:linked_record'),
 ('read','forensic:*','bp23_evidence:linked_record'),
 ('read','custodian:*','bp23_evidence:linked_record'),
 ('read','location:*','bp23_evidence:linked_record'),
 ('read','package:*','bp23_evidence:linked_record'),
 ('read','seal:*','bp23_evidence:linked_record'),
 ('read','assessor:*','bp23_evidence:linked_record'),
 ('read','lab:*','bp23_evidence:linked_record'),
 ('read','person:*','bp23_evidence:linked_record'),
 ('read','authority:*','bp23_evidence:linked_record'),
 ('read','recipient:*','bp23_evidence:linked_record'),
 ('read','court:*','bp23_evidence:linked_record'),
 ('read','hold:*','bp23_evidence:linked_record'),

 ('read_field','exhibit:*/field/*','bp23_evidence:show'),
 ('read_field','exhibit:*/field/*','bp23_evidence:disclose'),
 ('read_field','exhibit:*/field/*','bp23_evidence:court'),
 ('read_field','exhibit:*/field/*','bp23_evidence:correct'),
 ('read_field','exhibit:*/field/*','bp23_evidence:export'),

 -- BP38 canonical append-only persistence for BP23-owned exhibit records.
 ('create','record-set:evidence:exhibit.record','canonical_record_create'),
 ('correct','record:evidence:exhibit.record:*','canonical_record_correct'),
 ('find','reference:bp23:exhibit:*','canonical_record_lookup'),
 ('list','record-set:evidence:exhibit.record','canonical_record_list'),
 ('read','record:evidence:exhibit.record:*','canonical_record_read'),
 ('read','source:bp23:exhibit:*','canonical_record_source'),
 ('read','reference:bp23:exhibit:*','canonical_record_reference'),
 ('read_field','record:evidence:exhibit.record:*/field/*','canonical_record_field')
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
DECLARE
  expected_scoped_grants integer := 59;
  actual_scoped_grants integer;
BEGIN
  SELECT count(*) INTO actual_scoped_grants
  FROM sw_auth.permission_grant
  WHERE policy_version='BP42-PLAYER-BASELINE-V1'
    AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
    AND (purpose LIKE 'bp23_evidence:%' OR purpose LIKE 'canonical_record_%');
  IF actual_scoped_grants < expected_scoped_grants THEN
    RAISE EXCEPTION 'BP23 scoped player permission inventory incomplete: expected at least %, found %',
      expected_scoped_grants, actual_scoped_grants;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='player.command.evidence' AND resource_pattern='player:*'
      AND purpose='gameplay' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP23 player command grant is missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='create' AND resource_pattern='record-set:evidence:exhibit.record'
      AND purpose='canonical_record_create' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP23 BP38 canonical record create grant is missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='read_field' AND resource_pattern='record:evidence:exhibit.record:*/field/*'
      AND purpose='canonical_record_field' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP23 BP38 field-level record grant is missing'; END IF;
  IF EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
      AND purpose LIKE 'bp23_evidence:%'
      AND (resource_pattern ILIKE '%hidden_truth%' OR resource_pattern ILIKE '%hidden-truth%')
  ) THEN RAISE EXCEPTION 'BP23 must not receive hidden-truth access'; END IF;
END
$verify$;

COMMIT;
