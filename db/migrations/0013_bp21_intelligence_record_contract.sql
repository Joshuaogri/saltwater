-- BP38 registers BP21-owned intelligence report, analytical product and dissemination shapes for canonical append-only persistence.
-- BP21 retains domain rules; BP38 supplies append-only versions and recovery.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES
 ('investigations','intelligence.report',1,'BP-21',
  '["item_id","source_ref","source_type","received_tick","information","handling","state","evaluations","linked_refs","events","source_limitations"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP21 intelligence report; source lineage and assessments remain BP21-owned.'),
 ('investigations','intelligence.product',1,'BP-21',
  '["product_id","title","scope","cutoff_tick","item_refs","hypotheses","gaps","limitations","actor_ref","created_tick","events","source_versions","source_origin_refs","duplicate_origin_refs","contradictions"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP21 analytical product; source reports remain BP21-owned and version-pinned.'),
 ('investigations','intelligence.dissemination',1,'BP-21',
  '["dissemination_id","product_id","recipient_ref","purpose","restrictions","actor_ref","tick","authority_ref","scope","delivery_result"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP21 dissemination receipt; release history remains BP21-owned.')
ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF (SELECT count(*) FROM sw_core.record_schema_contract
      WHERE owning_blueprint='BP-21'
        AND record_type IN ('intelligence.report','intelligence.product','intelligence.dissemination')) <> 3 THEN
    RAISE EXCEPTION 'BP21 record contract installation incomplete';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='bp21' AND owning_blueprint='BP-21'
  ) THEN
    RAISE EXCEPTION 'BP21 reference namespace is missing';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;
