-- BP07 grants BP08 the narrowly scoped trigger privilege needed for unit membership and civilian post guards.
BEGIN;
SET LOCAL ROLE sw_police_career_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_owner') IS NULL
     OR to_regclass('sw_police.career_post_appointment') IS NULL THEN
    RAISE EXCEPTION 'BP08 career-post trigger integration requires the BP07-owned appointment history';
  END IF;
END
$preflight$;
GRANT TRIGGER ON TABLE sw_police.career_post_appointment TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_police.career_post_appointment','TRIGGER') THEN
    RAISE EXCEPTION 'BP07 did not grant BP08 the career-post trigger boundary';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
