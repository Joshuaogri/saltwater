-- BP29 owns durable correctional sentence-execution records consumed by BP26 transfers.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
  'corrections','sentence.execution',1,'BP-29',
  '["execution_id","person_ref","proceeding_ref","court_sentence_ref","sentence_type","institution_ref","status","admission_ref","supervision_ref","release_ref","events"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP29 durable correctional sentence execution record; BP26 consumes this owner record by exact execution reference for corrections admission and transfer.'
) ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF (SELECT count(*) FROM sw_core.record_schema_contract
      WHERE owner_domain='corrections' AND record_type='sentence.execution'
        AND schema_version=1 AND owning_blueprint='BP-29'
        AND required_payload_fields='["execution_id","person_ref","proceeding_ref","court_sentence_ref","sentence_type","institution_ref","status","admission_ref","supervision_ref","release_ref","events"]'::jsonb
        AND required_any_fields='[]'::jsonb
        AND sensitivity='restricted' AND max_payload_bytes=65536
        AND source_required) <> 1
  THEN RAISE EXCEPTION 'BP29 sentence-execution record contract missing or mis-owned'; END IF;
END
$verify$;

RESET ROLE;
COMMIT;
