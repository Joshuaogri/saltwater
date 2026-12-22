-- BP07-owned read-only career-rank history contract for BP08 roster eligibility.
BEGIN;
SET LOCAL ROLE sw_police_career_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_owner') IS NULL
     OR to_regclass('sw_police.career_rank_assignment') IS NULL THEN
    RAISE EXCEPTION 'BP08 requires the BP07-owned career rank assignment history';
  END IF;
END
$preflight$;
GRANT SELECT ON TABLE sw_police.career_rank_assignment TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','SELECT')
     OR has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','INSERT')
     OR has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','UPDATE')
     OR has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','DELETE') THEN
    RAISE EXCEPTION 'BP07 BP08 career-rank grant must remain read-only';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
