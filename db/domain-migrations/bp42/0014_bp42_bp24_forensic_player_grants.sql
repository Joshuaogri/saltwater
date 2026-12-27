BEGIN;

-- BP24 owns forensic examination work. BP23 retains exhibit custody; BP38
-- supplies immutable canonical versions and BP42 gates every action/source.
WITH grants(action,resource_pattern,purpose) AS (
 VALUES
 ('player.command.forensics','player:*','gameplay'),
 ('bp24.forensics.request','forensics:register','bp24_forensics:request'),
 ('list','forensics:register','bp24_forensics:list'),
 ('read','forensic:*','bp24_forensics:show'),
 ('bp24.forensics.status','forensic:*','bp24_forensics:status'),
 ('bp24.forensics.finding','forensic:*','bp24_forensics:finding'),
 ('bp24.forensics.sample','forensic:*','bp24_forensics:sample'),
 ('bp24.forensics.qa','forensic:*','bp24_forensics:qa'),
 ('bp24.forensics.report','forensic:*','bp24_forensics:report'),
 ('bp24.forensics.addendum','forensic:*','bp24_forensics:addendum'),
 ('bp24.forensics.correct','forensic:*','bp24_forensics:correct'),

 ('read','case:*','bp24_forensics:request:case'),
 ('read','case:*','bp24_forensics:list:case'),
 ('read','case:*','bp24_forensics:show:case'),
 ('read','case:*','bp24_forensics:status:case'),
 ('read','case:*','bp24_forensics:finding:case'),
 ('read','case:*','bp24_forensics:sample:case'),
 ('read','case:*','bp24_forensics:qa:case'),
 ('read','case:*','bp24_forensics:report:case'),
 ('read','case:*','bp24_forensics:addendum:case'),
 ('read','case:*','bp24_forensics:correct:case'),

 ('read','exhibit:*','bp24_forensics:request:exhibit'),
 ('read','source:*','bp24_forensics:request:source'),
 ('read','exhibit:*','bp24_forensics:list:exhibit'),
 ('read','exhibit:*','bp24_forensics:show:exhibit'),
 ('read','source:*','bp24_forensics:show:source'),
 ('read','exhibit:*','bp24_forensics:status:exhibit'),
 ('read','source:*','bp24_forensics:status:source'),
 ('read','exhibit:*','bp24_forensics:finding:exhibit'),
 ('read','source:*','bp24_forensics:finding:source'),
 ('read','exhibit:*','bp24_forensics:sample:exhibit'),
 ('read','source:*','bp24_forensics:sample:source'),
 ('read','exhibit:*','bp24_forensics:qa:exhibit'),
 ('read','source:*','bp24_forensics:qa:source'),
 ('read','exhibit:*','bp24_forensics:report:exhibit'),
 ('read','source:*','bp24_forensics:report:source'),
 ('read','exhibit:*','bp24_forensics:addendum:exhibit'),
 ('read','source:*','bp24_forensics:addendum:source'),
 ('read','exhibit:*','bp24_forensics:correct:exhibit'),
 ('read','source:*','bp24_forensics:correct:source'),

 ('read','authority:*','bp24_forensics:linked_record'),
 ('read','lab:*','bp24_forensics:linked_record'),
 ('read','method:*','bp24_forensics:linked_record'),
 ('read','equipment:*','bp24_forensics:linked_record'),
 ('read','standard:*','bp24_forensics:linked_record'),
 ('read','personnel:*','bp24_forensics:linked_record'),
 ('read','validation:*','bp24_forensics:linked_record'),
 ('read_field','forensic:*/field/*','bp24_forensics:list'),
 ('read_field','forensic:*/field/*','bp24_forensics:show'),
 ('read_field','forensic:*/field/*','bp24_forensics:report'),
 ('forensic.read_field','forensic:*/field/*','forensic_review'),

 -- BP38 canonical append-only persistence for BP24 examination records.
 ('create','record-set:forensics:examination.record','canonical_record_create'),
 ('correct','record:forensics:examination.record:*','canonical_record_correct'),
 ('find','reference:bp24:examination:*','canonical_record_lookup'),
 ('list','record-set:forensics:examination.record','canonical_record_list'),
 ('read','record:forensics:examination.record:*','canonical_record_read'),
 ('read','source:bp24:examination:*','canonical_record_source'),
 ('read','reference:bp24:examination:*','canonical_record_reference'),
 ('read_field','record:forensics:examination.record:*/field/*','canonical_record_field')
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
  actual_bp24_grants integer;
BEGIN
  SELECT count(*) INTO actual_bp24_grants
  FROM sw_auth.permission_grant
  WHERE policy_version='BP42-PLAYER-BASELINE-V1'
    AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
    AND purpose LIKE 'bp24_forensics:%';
  IF actual_bp24_grants < 40 THEN
    RAISE EXCEPTION 'BP24 scoped player permission inventory incomplete: expected at least 40, found %',
      actual_bp24_grants;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='player.command.forensics' AND resource_pattern='player:*'
      AND purpose='gameplay' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP24 player command grant is missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='create' AND resource_pattern='record-set:forensics:examination.record'
      AND purpose='canonical_record_create' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP24 BP38 canonical record create grant is missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE action='read_field' AND resource_pattern='record:forensics:examination.record:*/field/*'
      AND purpose='canonical_record_field' AND policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
  ) THEN RAISE EXCEPTION 'BP24 BP38 field-level record grant is missing'; END IF;
  IF EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
      AND purpose LIKE 'bp24_forensics:%'
      AND (resource_pattern ILIKE '%hidden_truth%' OR resource_pattern ILIKE '%hidden-truth%')
  ) THEN RAISE EXCEPTION 'BP24 must not receive hidden-truth access'; END IF;
END
$verify$;

COMMIT;
