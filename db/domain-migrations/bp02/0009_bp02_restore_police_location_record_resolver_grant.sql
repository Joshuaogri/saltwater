-- Restore the reviewed BP02 police-domain execute grant for canonical location records.
-- The resolver is SECURITY DEFINER, read-only and restricted to accepted BP02 release records.
BEGIN;
SET LOCAL ROLE sw_geo_owner;

GRANT EXECUTE ON FUNCTION sw_geo.resolve_bp02_location_record(text) TO sw_police_owner;

DO $verify$
BEGIN
  IF NOT has_function_privilege(
    'sw_police_owner',
    'sw_geo.resolve_bp02_location_record(text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'BP02 police canonical location resolver grant is missing';
  END IF;
END
$verify$;

COMMIT;
