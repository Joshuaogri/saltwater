-- BP02-owned least-privilege location resolver grant for BP03 person routines and movement.
-- Appended after the existing BP02 0001-0006 and BP02-BP10 grant stream.
-- BP03 resolves stable location references through this interface; it never reads BP02 geometry tables.
BEGIN;

SET LOCAL ROLE sw_geo_owner;

DO $preflight$
BEGIN
  IF to_regprocedure('sw_geo.resolve_bp02_location(text)') IS NULL THEN
    RAISE EXCEPTION 'BP02 spatial location resolver must be installed before the BP03 consumer grant';
  END IF;
  IF to_regrole('sw_people_owner') IS NULL THEN
    RAISE EXCEPTION 'BP03 sw_people_owner role must exist before granting the BP02 location interface';
  END IF;
END
$preflight$;

GRANT USAGE ON SCHEMA sw_geo TO sw_people_owner;
GRANT EXECUTE ON FUNCTION sw_geo.resolve_bp02_location(text) TO sw_people_owner;

DO $verify$
BEGIN
  IF NOT has_schema_privilege('sw_people_owner','sw_geo','USAGE')
     OR NOT has_function_privilege('sw_people_owner','sw_geo.resolve_bp02_location(text)','EXECUTE')
     OR has_table_privilege('sw_people_owner','sw_geo.bp02_feature','SELECT')
     OR has_table_privilege('sw_people_owner','sw_geo.entity','SELECT') THEN
    RAISE EXCEPTION 'BP03 must receive resolver-only BP02 access, not direct geography catalogue access';
  END IF;
END
$verify$;

COMMIT;
