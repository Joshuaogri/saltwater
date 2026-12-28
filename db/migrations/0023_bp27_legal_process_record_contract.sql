-- BP27 owns durable legal referrals, charge decisions and disclosure references.
-- BP28 remains the sole owner of court proceedings, hearings and judicial orders.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
  'legal','legal.referral',1,'BP-27',
  '["referral_id","case_ref","person_ref","offence_ref","source_refs","status","decision_ref","charge_ref","disclosure_refs","court_ref","filing_ref","events"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP27-owned durable legal referral, NPC charge/no-charge/defer decision, exact disclosure source references and exact BP28 filing handoff. BP28 retains court proceedings and orders.'
) ON CONFLICT (owner_domain,record_type,schema_version) DO NOTHING;

DO $verify$
BEGIN
  IF (SELECT count(*) FROM sw_core.record_schema_contract
      WHERE owner_domain='legal' AND record_type='legal.referral'
        AND schema_version=1 AND owning_blueprint='BP-27'
        AND required_payload_fields='["referral_id","case_ref","person_ref","offence_ref","source_refs","status","decision_ref","charge_ref","disclosure_refs","court_ref","filing_ref","events"]'::jsonb
        AND required_any_fields='[]'::jsonb
        AND sensitivity='restricted' AND max_payload_bytes=65536
        AND source_required) <> 1
  THEN RAISE EXCEPTION 'BP27 legal-referral record contract missing or mis-owned'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.record_reference_namespace_contract
    WHERE namespace='bp27' AND owning_blueprint='BP-27'
  ) THEN RAISE EXCEPTION 'BP27 typed reference namespace missing or mis-owned'; END IF;
END
$verify$;

RESET ROLE;
COMMIT;
