-- BP05-owned read-only Chief/post records for BP33 HR opening-employment authority.
BEGIN;
SET LOCAL ROLE sw_police_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_hr_owner') IS NULL
     OR to_regclass('sw_police.chief_term') IS NULL
     OR to_regclass('sw_police.chief_term_event') IS NULL THEN
    RAISE EXCEPTION 'BP33 HR owner role and authoritative BP05 chief-term relations must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_police TO sw_hr_owner;
GRANT SELECT ON TABLE
  sw_police.chief_term,sw_police.chief_term_event,
  sw_police.authorised_post,sw_police.position_definition
TO sw_hr_owner;
RESET ROLE;
COMMIT;
