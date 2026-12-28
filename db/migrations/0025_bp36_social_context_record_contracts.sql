-- BP36 relationship, household and membership contracts on BP38 canonical records.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,
  max_payload_bytes,source_required,contract_note
) VALUES
 ('social_context','relationship',1,'BP-36',
  '["relationship_id","relationship_type","person_ids","directionality","status","verification","confidence","visibility","basis","source_ref","created_tick","last_tick"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP36 canonical relationship assertion and verified/disputed/ended successor history; parties resolve through BP03 person IDs.'),
 ('social_context','household',1,'BP-36',
  '["household_id","premises_ref","temporary_basis","status","source_ref","created_tick"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP36 household record; exactly one BP04 premises reference or temporary basis is supplied by the owner writer.'),
 ('social_context','household_membership',1,'BP-36',
  '["membership_id","household_id","person_id","role","status","source_ref","start_tick","end_tick","supersedes_membership_id"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP36 person-to-household membership with BP03 identity link and append-only successor lifecycle.')
ON CONFLICT(owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
DECLARE v record;
BEGIN
  FOR v IN
    SELECT * FROM (VALUES
      ('relationship','["relationship_id","relationship_type","person_ids","directionality","status","verification","confidence","visibility","basis","source_ref","created_tick","last_tick"]'::jsonb),
      ('household','["household_id","premises_ref","temporary_basis","status","source_ref","created_tick"]'::jsonb),
      ('household_membership','["membership_id","household_id","person_id","role","status","source_ref","start_tick","end_tick","supersedes_membership_id"]'::jsonb)
    ) AS expected(record_type,required_fields)
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM sw_core.record_schema_contract c
      WHERE c.owner_domain='social_context' AND c.record_type=v.record_type
        AND c.schema_version=1 AND c.owning_blueprint='BP-36'
        AND c.required_payload_fields=v.required_fields
        AND c.sensitivity='restricted' AND c.max_payload_bytes=65536
        AND c.source_required=true
    ) THEN
      RAISE EXCEPTION 'BP36 social-context record contract mismatch: %',v.record_type;
    END IF;
  END LOOP;
END
$verify$;

COMMIT;
