-- BP06 owns its personnel qualification table and installs the BP32 award gate.
BEGIN;
SET LOCAL ROLE sw_police_personnel_owner;
DO $preflight$
BEGIN
  IF to_regprocedure('sw_training.require_authorised_bp32_award_for_bp06()') IS NULL
     OR NOT has_schema_privilege(current_user,'sw_training','USAGE')
     OR NOT has_function_privilege(current_user,'sw_training.require_authorised_bp32_award_for_bp06()','EXECUTE') THEN
    RAISE EXCEPTION 'BP32 award validator and BP32-to-BP06 owner grant must be installed first';
  END IF;
  IF to_regclass('sw_police.personnel_qualification_reference') IS NULL THEN
    RAISE EXCEPTION 'BP06 qualification-reference table is missing';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.personnel_qualification_reference'::regclass
      AND tgname='personnel_qualification_requires_bp32_award'
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'BP32 qualification trigger already exists; reconcile before applying BP06 0012';
  END IF;
END
$preflight$;
CREATE TRIGGER personnel_qualification_requires_bp32_award
BEFORE INSERT ON sw_police.personnel_qualification_reference
FOR EACH ROW EXECUTE FUNCTION sw_training.require_authorised_bp32_award_for_bp06();
RESET ROLE;
COMMIT;
