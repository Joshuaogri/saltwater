-- BP08 unit-profile mandate/type integrity.
BEGIN;
ALTER TABLE sw_police.unit_profile
 ADD CONSTRAINT unit_profile_type_nonempty
 CHECK(length(btrim(unit_type_code)) BETWEEN 2 AND 80),
 ADD CONSTRAINT unit_profile_mandate_nonempty
 CHECK(length(btrim(mandate)) BETWEEN 3 AND 1000),
 ADD CONSTRAINT unit_profile_prohibited_functions_nonempty
 CHECK(length(btrim(prohibited_functions)) BETWEEN 3 AND 1000),
 ADD CONSTRAINT unit_profile_capability_codes_nonempty
 CHECK(cardinality(capability_codes)>0 AND array_position(capability_codes,NULL) IS NULL);
COMMIT;
