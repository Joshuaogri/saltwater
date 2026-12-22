-- BP06-owned narrow interface for BP32 award publication.
BEGIN;
SET LOCAL ROLE sw_police_personnel_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_training_owner') IS NULL THEN
    RAISE EXCEPTION 'sw_training_owner must be provisioned before BP06/BP32 grants';
  END IF;
  IF to_regclass('sw_police.personnel') IS NULL
     OR to_regprocedure('sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP06 personnel and qualification writer must be installed first';
  END IF;
END
$preflight$;
GRANT SELECT,REFERENCES ON TABLE sw_police.personnel TO sw_training_owner;
GRANT EXECUTE ON FUNCTION sw_police.record_personnel_qualification_reference(
  uuid,text,text,text,text,bigint,bigint,text,text,text,text,text
) TO sw_training_owner;
RESET ROLE;
COMMIT;
