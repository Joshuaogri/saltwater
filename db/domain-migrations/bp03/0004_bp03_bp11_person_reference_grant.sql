-- BP03-owned read/reference grant for BP11 caller identity resolution.
-- BP11 may reference an existing person; it never creates a person or changes population.
BEGIN;
SET LOCAL ROLE sw_people_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_comms_owner') IS NULL OR to_regclass('sw_people.person') IS NULL THEN
    RAISE EXCEPTION 'BP11 owner role and canonical BP03 person relation must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_people TO sw_comms_owner;
GRANT SELECT,REFERENCES ON TABLE sw_people.person TO sw_comms_owner;
RESET ROLE;
COMMIT;
