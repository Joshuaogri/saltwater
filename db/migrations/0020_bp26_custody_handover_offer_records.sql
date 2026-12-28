-- BP26 records each resolved custody handover offer independently of admission.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
  'custody','custody.handover_offer',1,'BP-26',
  '["offer_ref","arrest_ref","person_ref","facility_ref","cell_ref","status","offered_tick","arrived_tick","resolved_tick","receiving_officer_ref","reason","decision_actor_ref"]'::jsonb,
  '[]'::jsonb,'restricted',16384,true,
  'BP26 records the attributed NPC receiving-officer decision for each custody offer, including rejected and redirected offers; this is not a custody admission.'
) ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF (SELECT count(*) FROM sw_core.record_schema_contract
      WHERE owner_domain='custody' AND record_type='custody.handover_offer'
        AND schema_version=1 AND owning_blueprint='BP-26'
        AND sensitivity='restricted' AND max_payload_bytes=16384
        AND source_required) <> 1
  THEN RAISE EXCEPTION 'BP26 custody handover-offer contract missing or mis-owned'; END IF;
END
$verify$;

RESET ROLE;
COMMIT;
