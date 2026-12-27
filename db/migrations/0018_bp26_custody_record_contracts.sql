-- BP38 registers BP26 custody episodes in the canonical record catalogue.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
 'custody','custody.episode',1,'BP-26',
 '["custody_id","case_ref","arrest_ref","person_ref","facility_ref","cell_ref","receiving_npc_ref","status","received_tick","checks","contact_refs","events"]'::jsonb,
 '[]'::jsonb,'restricted',65536,true,
 'BP26 owns custody after BP25 handover; BP23 retains exhibit custody and BP25 retains arrest authority.'
) ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF (SELECT count(*) FROM sw_core.record_schema_contract
      WHERE owner_domain='custody' AND record_type='custody.episode'
        AND schema_version=1 AND owning_blueprint='BP-26'
        AND sensitivity='restricted' AND max_payload_bytes=65536
        AND source_required) <> 1
  THEN RAISE EXCEPTION 'BP26 custody episode contract missing or mis-owned'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='bp26' AND owning_blueprint='BP-26'
  ) THEN RAISE EXCEPTION 'BP26 typed reference namespace missing or mis-owned'; END IF;
END
$verify$;

RESET ROLE;
COMMIT;
