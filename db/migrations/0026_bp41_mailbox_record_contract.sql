-- BP41 canonical mailbox message contract and typed references.
-- Registers the BP38 payload contract only; no messages, recipients or reports are seeded.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,
  max_payload_bytes,source_required,contract_note
) VALUES (
  'bp41','mail_message',1,'BP-41',
  '["message_id","sender_ref","recipient_ref","subject","body","created_tick","read_tick","archived","message_kind"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP41 internal correspondence and event notifications; source-owned facts remain outside the message payload.'
)
ON CONFLICT(owner_domain,record_type,schema_version) DO NOTHING;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,
  max_payload_bytes,source_required,contract_note
) VALUES (
  'bp41','report_snapshot',1,'BP-41',
  '["report_id","report_type","scope","period_label","source_refs","source_versions","query_definition","content","state","limitations","template_version","actor_ref","generated_tick","supersedes_report_id","idempotency_key","output_sha256","reconciliation_state"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP41 redacted, source-versioned report snapshots; report source facts remain owned by their source domains.'
)
ON CONFLICT(owner_domain,record_type,schema_version) DO NOTHING;

INSERT INTO sw_core.record_reference_namespace_contract(
  namespace,owning_blueprint,reference_kind,unresolved_allowed
) VALUES
  ('player','BP-03','Active Saltwater player identity reference',true),
  ('npc-director','BP-35','Authorised Simulation Director actor reference',true),
  ('event','BP-35','Completed simulation event reference',true)
ON CONFLICT(namespace) DO NOTHING;

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_schema_contract
    WHERE owner_domain='bp41' AND record_type='mail_message'
      AND schema_version=1 AND owning_blueprint='BP-41'
      AND required_payload_fields =
        '["message_id","sender_ref","recipient_ref","subject","body","created_tick","read_tick","archived","message_kind"]'::jsonb
      AND sensitivity='restricted' AND max_payload_bytes=65536 AND source_required
  ) THEN
    RAISE EXCEPTION 'BP41 mail_message schema contract mismatch';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_schema_contract
    WHERE owner_domain='bp41' AND record_type='report_snapshot'
      AND schema_version=1 AND owning_blueprint='BP-41'
      AND required_payload_fields =
        '["report_id","report_type","scope","period_label","source_refs","source_versions","query_definition","content","state","limitations","template_version","actor_ref","generated_tick","supersedes_report_id","idempotency_key","output_sha256","reconciliation_state"]'::jsonb
      AND sensitivity='restricted' AND max_payload_bytes=65536 AND source_required
  ) THEN
    RAISE EXCEPTION 'BP41 report_snapshot schema contract mismatch';
  END IF;
  IF EXISTS (
    SELECT 1 FROM (VALUES
      ('player','BP-03','Active Saltwater player identity reference'),
      ('npc-director','BP-35','Authorised Simulation Director actor reference'),
      ('event','BP-35','Completed simulation event reference')
    ) expected(namespace,owning_blueprint,reference_kind)
    LEFT JOIN sw_core.record_reference_namespace_contract actual
      USING(namespace,owning_blueprint,reference_kind)
    WHERE actual.namespace IS NULL OR actual.unresolved_allowed IS DISTINCT FROM true
  ) THEN
    RAISE EXCEPTION 'BP41 typed reference namespace registration mismatch';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;
