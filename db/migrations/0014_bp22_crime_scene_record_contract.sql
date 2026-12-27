-- BP38 registers the BP22 crime-scene owner record for durable BP38 persistence.
-- BP22 retains scene lifecycle, access, search-area and note semantics.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
  'investigations','crime_scene.record',1,'BP-22',
  '["scene_id","scene_type","location_ref","case_refs","incident_refs","authority_ref","purpose","status","created_tick","access_log","search_areas","notes","boundaries","hazards","search_activities","recovery_links","recovery_refs","events"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP22 crime-scene record; BP22 owns lifecycle and examination notes, while BP04/BP15/BP20/BP23 retain linked source records.'
)
ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_schema_contract
    WHERE owner_domain='investigations' AND record_type='crime_scene.record'
      AND schema_version=1 AND owning_blueprint='BP-22'
      AND sensitivity='restricted' AND max_payload_bytes=65536
      AND source_required
      AND required_payload_fields @> '["scene_id","scene_type","location_ref","case_refs","incident_refs","authority_ref","purpose","status","created_tick","access_log","search_areas","notes","boundaries","hazards","search_activities","recovery_links","recovery_refs","events"]'::jsonb
  ) THEN
    RAISE EXCEPTION 'BP22 crime-scene record contract is missing or mismatched';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='bp22' AND owning_blueprint='BP-22'
  ) THEN
    RAISE EXCEPTION 'BP22 typed reference namespace is missing or mis-owned';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;
