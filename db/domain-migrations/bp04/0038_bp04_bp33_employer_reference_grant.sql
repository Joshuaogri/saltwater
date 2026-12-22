-- BP04-owned read/reference grant for canonical BP33 employer validation.
BEGIN;
SET LOCAL ROLE sw_property_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_hr_owner') IS NULL
     OR to_regclass('sw_property.business') IS NULL
     OR to_regclass('sw_property.organisation') IS NULL
     OR to_regclass('sw_property.establishment') IS NULL THEN
    RAISE EXCEPTION 'BP33 owner role and BP04 employer relations must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_property TO sw_hr_owner;
GRANT SELECT,REFERENCES ON TABLE
  sw_property.business,sw_property.organisation,sw_property.establishment
TO sw_hr_owner;
RESET ROLE;
COMMIT;
