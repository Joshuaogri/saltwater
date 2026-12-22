-- BP06-owned, read-only qualification-reference interface for BP08 roster eligibility.
BEGIN;
SET LOCAL ROLE sw_police_personnel_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_owner') IS NULL
     OR to_regclass('sw_police.personnel_qualification_reference') IS NULL THEN
    RAISE EXCEPTION 'BP08 requires the BP06-owned personnel qualification-reference history';
  END IF;
END
$preflight$;
GRANT SELECT ON TABLE sw_police.personnel_qualification_reference TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','SELECT')
     OR has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','INSERT')
     OR has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','UPDATE')
     OR has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','DELETE') THEN
    RAISE EXCEPTION 'BP06 BP08 qualification-reference grant must remain read-only';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
