-- BP41 durable external-provider delivery outcome/receipt contract.
-- Registers storage only; no provider is configured and no delivery is initiated.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,
  max_payload_bytes,source_required,contract_note
) VALUES (
  'bp41','notification_delivery',1,'BP-41',
  '["notification_id","delivery_state","provider_ref","receipt_ref","service_actor_ref","recorded_tick","idempotency_key"]'::jsonb,
  '[]'::jsonb,'restricted',16384,true,
  'BP41 terminal provider delivery outcome and receipt metadata; notification content is excluded and delivery requires separate service authority.'
)
ON CONFLICT(owner_domain,record_type,schema_version) DO NOTHING;

INSERT INTO sw_core.record_reference_namespace_contract(
  namespace,owning_blueprint,reference_kind,unresolved_allowed
) VALUES (
  'notification','BP-41','BP41 notification identity used by delivery outcome records',true
)
ON CONFLICT(namespace) DO NOTHING;

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_schema_contract
    WHERE owner_domain='bp41' AND record_type='notification_delivery'
      AND schema_version=1 AND owning_blueprint='BP-41'
      AND required_payload_fields =
        '["notification_id","delivery_state","provider_ref","receipt_ref","service_actor_ref","recorded_tick","idempotency_key"]'::jsonb
      AND sensitivity='restricted' AND max_payload_bytes=16384 AND source_required
  ) THEN
    RAISE EXCEPTION 'BP41 notification_delivery schema contract mismatch';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='notification' AND owning_blueprint='BP-41'
      AND reference_kind='BP41 notification identity used by delivery outcome records'
      AND unresolved_allowed IS TRUE
  ) THEN
    RAISE EXCEPTION 'BP41 notification reference namespace registration mismatch';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;
