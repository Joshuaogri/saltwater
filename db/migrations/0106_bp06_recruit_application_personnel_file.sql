-- Saltwater migration 0106: recruit application and assessment in the BP06 Personnel File.
-- Reuses BP38 canonical append-only records; no applicant-only register is created.
BEGIN;

INSERT INTO sw_core.record_schema_contract(
  owner_domain,record_type,schema_version,owning_blueprint,
  required_payload_fields,required_any_fields,sensitivity,max_payload_bytes,
  source_required,contract_note
) VALUES (
  'police_personnel','personnel.file',1,'BP-06',
  '["person_id","file_type","status","applications","latest_application_year"]'::jsonb,
  '[]'::jsonb,'restricted',65536,true,
  'BP06 single Personnel File for an individual; recruit applications, CV text, candidate assessments and later service history remain linked to this same file.'
);

DO $policy$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM sw_auth.policy_version WHERE active=true) THEN
    RAISE EXCEPTION 'BP42 requires an active policy version before recruit application permissions can be registered';
  END IF;
END
$policy$;

-- Player access is limited by the API service to the authenticated player's own
-- canonical person reference. The grants authorize the narrow BP38 operations;
-- the server never accepts a person ID or record ID from the browser.
INSERT INTO sw_auth.permission_grant(
  action,resource_pattern,purpose,effect,principal_kind,policy_version
)
SELECT grants.action,grants.resource_pattern,grants.purpose,'allow','player',policy.policy_version
FROM sw_auth.policy_version policy
CROSS JOIN (VALUES
  ('create','record-set:police_personnel:personnel.file','canonical_record_create'),
  ('correct','record:*','canonical_record_correct'),
  ('find','reference:person:*','canonical_record_lookup'),
  ('read','record:*','canonical_record_read'),
  ('read','source:recruitment-application','canonical_record_source'),
  ('read','reference:person:*','canonical_record_reference'),
  ('read_field','record:*','canonical_record_field')
) AS grants(action,resource_pattern,purpose)
WHERE policy.active=true;

COMMENT ON TABLE sw_core.record_schema_contract IS
  'BP38 versioned canonical record contracts; includes BP06 personnel.file for recruitment and service dossier continuity.';

COMMIT;
