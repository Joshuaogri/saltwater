-- BP04-owned canonical employer identity required by BP33 opening police employment.
BEGIN;
SET LOCAL ROLE sw_property_owner;
DO $preflight$
BEGIN
  IF to_regclass('sw_property.organisation') IS NULL THEN
    RAISE EXCEPTION 'BP04 organisation relation must be installed before the police employer seed';
  END IF;
END
$preflight$;
INSERT INTO sw_property.organisation(
  organisation_id,display_name,organisation_type,registered_city,status,
  source_dataset,source_record
) VALUES (
  'SWPS-DEP-001','Saltwater Police Service','public_safety_agency',
  'Saltwater','active','saltwater-fictional-canon',
  jsonb_build_object('organisation_id','SWPS-DEP-001',
    'canonical_police_department',true,
    'source_ref','BP04:CANONICAL:SWPS-DEP-001','fictional_world',true)
) ON CONFLICT(organisation_id) DO NOTHING;
DO $verify$
BEGIN
  IF NOT EXISTS(
    SELECT 1 FROM sw_property.organisation
    WHERE organisation_id='SWPS-DEP-001'
      AND display_name='Saltwater Police Service'
      AND organisation_type='public_safety_agency'
      AND registered_city='Saltwater' AND status='active'
      AND source_dataset='saltwater-fictional-canon'
      AND source_record->>'canonical_police_department'='true'
  ) THEN
    RAISE EXCEPTION 'BP04 canonical police employer SWPS-DEP-001 is missing or conflicts with the approved identity';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
