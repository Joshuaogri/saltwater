-- BP38 registers BP24's restricted forensic examination record contract.
-- BP24 owns method, sample, findings, quality review and report provenance.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
  'forensics','examination.record',1,'BP-24',
  '["examination_id","case_ref","exhibit_refs","purpose","question","discipline","requested_method_ref","authority_ref","status","findings","reports","events","submission_refs","exhibit_version_refs","condition_refs","method_record","samples","quality_reviews","report_corrections"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP24 forensic examination record. BP23 owns exhibit identity, custody and physical condition; BP24 stores exact BP23 references and owns method, samples, findings, QA and reports.'
)
ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_schema_contract
    WHERE owner_domain='forensics' AND record_type='examination.record'
      AND schema_version=1 AND owning_blueprint='BP-24'
      AND sensitivity='restricted' AND max_payload_bytes=65536
      AND source_required
      AND required_payload_fields @> '["examination_id","case_ref","exhibit_refs","purpose","question","discipline","requested_method_ref","authority_ref","status","findings","reports","events","submission_refs","exhibit_version_refs","condition_refs","method_record","samples","quality_reviews","report_corrections"]'::jsonb
  ) THEN
    RAISE EXCEPTION 'BP24 forensic examination record contract is missing or mismatched';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='bp24' AND owning_blueprint='BP-24'
  ) THEN
    RAISE EXCEPTION 'BP24 typed reference namespace is missing or mis-owned';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;
