-- BP06-owned, read-only temporal service interfaces for BP08.
BEGIN;
SET LOCAL ROLE sw_police_personnel_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_owner') IS NULL
     OR to_regclass('sw_police.personnel_service_current') IS NULL
     OR to_regprocedure('sw_police.personnel_service_at_tick(uuid,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 requires BP06 current-service view and effective-tick reader';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_police TO sw_police_owner;
GRANT SELECT ON TABLE sw_police.personnel_service_current TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_police.personnel_service_at_tick(uuid,bigint) TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_police.personnel_service_current','SELECT')
     OR NOT has_function_privilege('sw_police_owner','sw_police.personnel_service_at_tick(uuid,bigint)','EXECUTE')
     OR has_table_privilege('sw_police_owner','sw_police.personnel_service_engagement','SELECT')
     OR has_table_privilege('sw_police_owner','sw_police.personnel_service_current','INSERT')
     OR has_table_privilege('sw_police_owner','sw_police.personnel_service_current','UPDATE') THEN
    RAISE EXCEPTION 'BP06 BP08 service-reader grants exceed the read-only contract';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
