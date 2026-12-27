-- BP38 registers BP23's restricted exhibit/custody record for durable storage.
-- BP23 retains exhibit identity, custody, integrity, disclosure and retention semantics.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
  'evidence','exhibit.record',1,'BP-23',
  '["exhibit_id","description","category","state","source_refs","scene_refs","case_refs","current_custodian_ref","current_location_ref","package_ref","seal_ref","conditions","custody","forensic_refs","unresolved_gaps","recovery_contexts","digital_acquisitions","access_log","packaging_history","forensic_links","disclosures","court_productions","retention","retention_history","exceptions","corrections"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP23 exhibit record. BP22 owns scene/recovery source records; BP24 owns forensic methods/results; BP27/BP28 own authority, disclosure and court decisions. BP23 stores exact references and custody history only.'
)
ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_schema_contract
    WHERE owner_domain='evidence' AND record_type='exhibit.record'
      AND schema_version=1 AND owning_blueprint='BP-23'
      AND sensitivity='restricted' AND max_payload_bytes=65536
      AND source_required
      AND required_payload_fields @> '["exhibit_id","description","category","state","source_refs","scene_refs","case_refs","current_custodian_ref","current_location_ref","package_ref","seal_ref","conditions","custody","forensic_refs","unresolved_gaps","recovery_contexts","digital_acquisitions","access_log","packaging_history","forensic_links","disclosures","court_productions","retention","retention_history","exceptions","corrections"]'::jsonb
  ) THEN
    RAISE EXCEPTION 'BP23 evidence record contract is missing or mismatched';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='bp23' AND owning_blueprint='BP-23'
  ) THEN
    RAISE EXCEPTION 'BP23 typed reference namespace is missing or mis-owned';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;
