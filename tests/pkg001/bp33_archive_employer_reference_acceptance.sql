-- BP33 archive-backed BP04 reference acceptance.
-- Static business and establishment details remain in the compressed BP04 archives;
-- BP33 must not require duplicate typed property/business rows for hiring.
DO $bp33_archive_refs$
DECLARE
  v_start text;
  v_open text;
  v_trigger text;
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid IN ('sw_hr.employment'::regclass,'sw_hr.civilian_requisition'::regclass)
      AND conname IN (
        'employment_employer_business_id_fkey','employment_establishment_id_fkey',
        'civilian_requisition_employer_business_id_fkey','civilian_requisition_establishment_id_fkey'
      )
  ) THEN
    RAISE EXCEPTION 'BP33 retains stale typed BP04 business/establishment foreign keys';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_hr.employment'::regclass
      AND conname='employment_employer_organisation_id_fkey'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_hr.civilian_requisition'::regclass
      AND conname='civilian_requisition_employer_organisation_id_fkey'
  ) THEN
    RAISE EXCEPTION 'BP33 organisation referential integrity was weakened';
  END IF;
  SELECT pg_get_functiondef('sw_hr.start_civilian_employment(text,integer,text,text,text,text,text,bigint,bigint,text,text,text,text,text,text,text,text[],text[],text,numeric)'::regprocedure)
    INTO v_start;
  SELECT pg_get_functiondef('sw_hr.open_civilian_requisition(text,text,text,text,text,text,text,text,text[],text[],text,numeric,bigint,bigint,text,text,text,text)'::regprocedure)
    INTO v_open;
  SELECT pg_get_functiondef('sw_hr.validate_employment_person_and_employer()'::regprocedure)
    INTO v_trigger;
  IF v_start ILIKE '%FROM sw_property.business%'
     OR v_open ILIKE '%FROM sw_property.establishment%'
     OR v_trigger ILIKE '%FROM sw_property.establishment%'
     OR v_trigger NOT ILIKE '%sw_people.person%' THEN
    RAISE EXCEPTION 'BP33 writer or integrity trigger still queries archive-incompatible typed BP04 tables';
  END IF;
END
$bp33_archive_refs$;

SELECT 'PASS: BP33 employer references use BP04 archive validation without duplicate typed business/property dependencies' AS result;
