-- BP42 player grants required by the BP41 internal mailbox.
-- The personnel directory itself limits recipients to active, non-player police personnel.
-- Source references are limited to event families surfaced by the BP41 notification allow-list.
BEGIN;
WITH grants(action,resource_pattern,purpose) AS (
  VALUES
    ('player.command.mail','player:*','gameplay'),
    ('mailbox.directory.read','personnel:directory','mailbox_recipient_lookup'),
    ('mailbox.recipient.read','person:*','mailbox_recipient_lookup'),
    ('mailbox.recipient.read','person:*','mailbox_send'),
    ('mailbox.send','mailbox:outbound','mailbox_send'),
    ('mailbox.read','message:*','mailbox_access'),
    ('mailbox.mark_read','message:*','mailbox_interaction'),
    ('mailbox.archive','message:*','mailbox_interaction'),
    ('create','record-set:bp41:mail_message','canonical_record_create'),
    ('correct','record:bp41:mail_message:*','canonical_record_correct'),
    ('list','record-set:bp41:mail_message','canonical_record_list'),
    ('read','record:bp41:mail_message:*','canonical_record_read'),
    ('read','source:message:*','canonical_record_source'),
    ('read','source:notification:*','canonical_record_source'),
    ('read','reference:player:*','canonical_record_reference'),
    ('read','reference:person:*','canonical_record_reference'),
    ('read','reference:npc-director:*','canonical_record_reference'),
    ('read','reference:event:*','canonical_record_reference'),
    ('read','source:incident:*','mailbox_source_read'),
    ('read','source:bp12:incident:*','mailbox_source_read'),
    ('read','source:case:*','mailbox_source_read'),
    ('read','source:chief-term:*','mailbox_source_read'),
    ('read','source:bp05:chief-term:*','mailbox_source_read'),
    ('read','source:bp16-task-overdue:*','mailbox_source_read'),
    ('read','source:deployment:*','mailbox_source_read'),
    ('read','source:bp10:deployment:*','mailbox_source_read'),
    ('read','source:field-activity:*','mailbox_source_read'),
    ('read','source:command-handover:*','mailbox_source_read'),
    ('read','source:custody:*','mailbox_source_read'),
    ('read','source:bp26:custody:*','mailbox_source_read'),
    ('read','source:bp30:command-handover:*','mailbox_source_read'),
    ('read','source:event:*','mailbox_source_read')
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
DECLARE missing_count integer;
BEGIN
  WITH expected(action,resource_pattern,purpose) AS (
    VALUES
      ('player.command.mail','player:*','gameplay'),
      ('mailbox.directory.read','personnel:directory','mailbox_recipient_lookup'),
      ('mailbox.recipient.read','person:*','mailbox_recipient_lookup'),
      ('mailbox.recipient.read','person:*','mailbox_send'),
      ('mailbox.send','mailbox:outbound','mailbox_send'),
      ('mailbox.read','message:*','mailbox_access'),
      ('mailbox.mark_read','message:*','mailbox_interaction'),
      ('mailbox.archive','message:*','mailbox_interaction'),
      ('create','record-set:bp41:mail_message','canonical_record_create'),
      ('correct','record:bp41:mail_message:*','canonical_record_correct'),
      ('list','record-set:bp41:mail_message','canonical_record_list'),
      ('read','record:bp41:mail_message:*','canonical_record_read'),
      ('read','source:message:*','canonical_record_source'),
      ('read','source:notification:*','canonical_record_source'),
      ('read','reference:player:*','canonical_record_reference'),
      ('read','reference:person:*','canonical_record_reference'),
      ('read','reference:npc-director:*','canonical_record_reference'),
      ('read','reference:event:*','canonical_record_reference'),
      ('read','source:incident:*','mailbox_source_read'),
      ('read','source:case:*','mailbox_source_read'),
      ('read','source:chief-term:*','mailbox_source_read'),
      ('read','source:bp16-task-overdue:*','mailbox_source_read'),
      ('read','source:deployment:*','mailbox_source_read'),
      ('read','source:field-activity:*','mailbox_source_read'),
      ('read','source:command-handover:*','mailbox_source_read'),
      ('read','source:custody:*','mailbox_source_read')
  )
  SELECT count(*) INTO missing_count
  FROM expected e
  WHERE NOT EXISTS (
    SELECT 1 FROM sw_auth.permission_grant g
    WHERE g.action=e.action AND g.resource_pattern=e.resource_pattern
      AND g.purpose=e.purpose AND g.effect='allow'
      AND g.principal_kind='player'
      AND g.policy_version='BP42-PLAYER-BASELINE-V1'
      AND g.revoked_at IS NULL
  );
  IF missing_count <> 0 THEN
    RAISE EXCEPTION 'BP41 player permission inventory is incomplete: % missing',missing_count;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
      AND purpose='mailbox_source_read'
      AND resource_pattern IN ('source:*','source:bp*:*')
  ) THEN RAISE EXCEPTION 'BP41 mailbox source permission is too broad'; END IF;

  IF EXISTS (
    SELECT 1 FROM sw_auth.permission_grant
    WHERE policy_version='BP42-PLAYER-BASELINE-V1'
      AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
      AND (resource_pattern ILIKE '%hidden_truth%' OR resource_pattern ILIKE '%hidden-truth%')
      AND purpose LIKE 'mailbox%'
  ) THEN RAISE EXCEPTION 'BP41 mailbox must not receive hidden-truth permission'; END IF;
END
$verify$;
COMMIT;
