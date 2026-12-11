-- BP38 schema contract for BP20 canonical surveillance operations.
-- Apply after 0101. This migration only registers the BP20-owned record shape.
BEGIN;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,
  max_payload_bytes,source_required,contract_note
) VALUES (
  'investigations','surveillance.operation',1,'BP-20',
  '["operation_id","case_id","investigation_id","purpose","authority_ref","scope","start_tick","end_tick","status"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP20 surveillance operation; source observations, linked references and derivatives remain BP20-owned.'
);

COMMIT;
