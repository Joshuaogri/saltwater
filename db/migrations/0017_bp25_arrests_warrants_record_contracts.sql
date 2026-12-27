-- BP38 registers BP25 arrest, warrant and search record contracts.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES
 ('arrests','arrest.record',1,'BP-25',
  '["arrest_id","case_ref","person_ref","grounds_refs","authority_ref","purpose","status","decision_ref","execution_outcome","events"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP25 owns arrest consideration, decision and execution history; BP26 owns custody after handover.'),
 ('arrests','warrant.record',1,'BP-25',
  '["warrant_id","case_ref","target_ref","target_kind","scope","authority_ref","status","version","expiry_ref","events"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP25 owns warrant application, issue, variation and execution state.'),
 ('arrests','search.record',1,'BP-25',
  '["search_id","case_ref","target_ref","target_kind","authority_ref","scope","status","seized_exhibit_refs","events"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP25 owns search authority and activity; BP23 retains exhibit identity and custody.')
ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF (SELECT count(*) FROM sw_core.record_schema_contract
      WHERE owner_domain='arrests' AND owning_blueprint='BP-25'
        AND sensitivity='restricted' AND max_payload_bytes=65536
        AND source_required AND schema_version=1
        AND record_type IN ('arrest.record','warrant.record','search.record')) <> 3
  THEN RAISE EXCEPTION 'BP25 canonical record contracts are missing or mis-owned'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='bp25' AND owning_blueprint='BP-25'
  ) THEN RAISE EXCEPTION 'BP25 typed reference namespace is missing or mis-owned'; END IF;
END
$verify$;

RESET ROLE;
COMMIT;
