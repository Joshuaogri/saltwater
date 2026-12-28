-- BP34 finance domain contracts for the BP38 canonical record store.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,
  max_payload_bytes,source_required,contract_note
) VALUES
 ('finance','budget',1,'BP-34',
  '["budget_ref","currency","approved_minor","authority_ref","effective_from_tick"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP34 approved budget; integer minor units, BP30 authority reference and BP37 effective simulation ticks.'),
 ('finance','commitment',1,'BP-34',
  '["commitment_ref","budget_ref","amount_minor","status","source_ref","authority_ref","created_tick"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP34 budget reservation; OPEN, SETTLED or CANCELLED with immutable successor history.'),
 ('finance','journal',1,'BP-34',
  '["journal_ref","currency","source_ref","authority_ref","tick","lines","reason"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP34 balanced financial journal with integer minor-unit debit/credit lines and attributable provenance.')
ON CONFLICT(owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
DECLARE v record;
BEGIN
  FOR v IN
    SELECT * FROM (VALUES
      ('budget','["budget_ref","currency","approved_minor","authority_ref","effective_from_tick"]'::jsonb),
      ('commitment','["commitment_ref","budget_ref","amount_minor","status","source_ref","authority_ref","created_tick"]'::jsonb),
      ('journal','["journal_ref","currency","source_ref","authority_ref","tick","lines","reason"]'::jsonb)
    ) AS expected(record_type,required_fields)
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM sw_core.record_schema_contract c
      WHERE c.owner_domain='finance' AND c.record_type=v.record_type
        AND c.schema_version=1 AND c.owning_blueprint='BP-34'
        AND c.required_payload_fields=v.required_fields
        AND c.sensitivity='restricted' AND c.max_payload_bytes=65536
        AND c.source_required=true
    ) THEN
      RAISE EXCEPTION 'BP34 finance record contract mismatch: %',v.record_type;
    END IF;
  END LOOP;
END
$verify$;

COMMIT;
