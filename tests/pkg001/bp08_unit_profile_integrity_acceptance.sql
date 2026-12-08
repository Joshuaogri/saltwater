\set ON_ERROR_STOP on
DO $bp08_unit_profile_integrity$
DECLARE
 v_count integer;
 v_constraint text;
BEGIN
 IF (SELECT count(*) FROM sw_police.unit_profile)<>31
 OR EXISTS(SELECT 1 FROM sw_police.unit_profile
  WHERE length(btrim(unit_type_code))<2 OR length(btrim(mandate))<3
   OR length(btrim(prohibited_functions))<3 OR cardinality(capability_codes)=0
   OR array_position(capability_codes,NULL) IS NOT NULL) THEN
  RAISE EXCEPTION 'all 31 canonical unit profiles must retain a meaningful type, mandate, prohibited-function boundary and capability catalogue';
 END IF;
 SELECT count(*) INTO v_count FROM pg_constraint
 WHERE conrelid='sw_police.unit_profile'::regclass AND contype='c'
  AND conname IN ('unit_profile_type_nonempty','unit_profile_mandate_nonempty',
   'unit_profile_prohibited_functions_nonempty','unit_profile_capability_codes_nonempty');
 IF v_count<>4 THEN RAISE EXCEPTION 'unit profile integrity constraints are incomplete'; END IF;
 SELECT pg_get_constraintdef(oid) INTO v_constraint FROM pg_constraint
 WHERE conrelid='sw_police.unit_profile'::regclass AND conname='unit_profile_mandate_nonempty';
 IF position('btrim' IN v_constraint)=0 OR position('1000' IN v_constraint)=0 THEN
  RAISE EXCEPTION 'unit mandate must be non-empty and bounded';
 END IF;
END
$bp08_unit_profile_integrity$;
SELECT 'BP08 unit-profile mandate/type integrity acceptance passed' AS result;
