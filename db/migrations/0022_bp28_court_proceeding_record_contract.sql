-- BP28 owns durable court proceedings and issued court orders.
-- BP26 consumes a matching issued bail/release order; BP29 consumes sentence orders.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
  'courts','court.proceeding',1,'BP-28',
  '["proceeding_id","court_ref","legal_filing_ref","charge_ref","case_ref","person_ref","status","hearing_refs","material_refs","rulings","verdict","sentence_ref","order_refs","events"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP28-owned durable court proceeding, hearing, verdict and issued-order history. BP26 consumes only matching issued bail/release orders; BP29 consumes a matching guilty sentence order.'
) ON CONFLICT(owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF (SELECT count(*) FROM sw_core.record_schema_contract
      WHERE owner_domain='courts' AND record_type='court.proceeding'
        AND schema_version=1 AND owning_blueprint='BP-28'
        AND required_payload_fields='["proceeding_id","court_ref","legal_filing_ref","charge_ref","case_ref","person_ref","status","hearing_refs","material_refs","rulings","verdict","sentence_ref","order_refs","events"]'::jsonb
        AND required_any_fields='[]'::jsonb
        AND sensitivity='restricted' AND max_payload_bytes=65536
        AND source_required) <> 1
  THEN RAISE EXCEPTION 'BP28 court-proceeding record contract missing or mis-owned'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='bp28' AND owning_blueprint='BP-28'
  ) THEN
    RAISE EXCEPTION 'BP28 typed reference namespace is not registered'; END IF;
END
$verify$;

RESET ROLE;
COMMIT;
