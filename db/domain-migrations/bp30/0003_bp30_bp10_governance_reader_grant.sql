BEGIN;
GRANT SELECT ON TABLE
  sw_governance.authority_grant,
  sw_governance.authority_grant_event,
  sw_governance.governance_decision
TO sw_police_owner;

DO $bp30_bp10_consumer_grants$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_governance.authority_grant','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_governance.authority_grant_event','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_governance.governance_decision','SELECT') THEN
    RAISE EXCEPTION 'BP30 BP10 consumer grants are incomplete';
  END IF;
END
$bp30_bp10_consumer_grants$;
COMMIT;
