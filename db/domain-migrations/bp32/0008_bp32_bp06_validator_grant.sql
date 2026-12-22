-- BP32 exposes its verified-award validator to the BP06 table owner only.
BEGIN;
GRANT USAGE ON SCHEMA sw_training TO sw_police_personnel_owner;
GRANT EXECUTE ON FUNCTION sw_training.require_authorised_bp32_award_for_bp06()
  TO sw_police_personnel_owner;
COMMIT;
