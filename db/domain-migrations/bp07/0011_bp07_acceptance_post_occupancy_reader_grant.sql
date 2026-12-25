-- Grant the BP08 integrated acceptance principal EXECUTE on the read-only
-- authoritative post-occupancy helper. The SECURITY DEFINER routine remains
-- owned by sw_police_career_owner; this is execute-only, not table access.
BEGIN;
GRANT EXECUTE ON FUNCTION sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)
  TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_function_privilege(
    'sw_police_owner',
    'sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'BP08 acceptance principal lacks authorised post occupancy reader execution';
  END IF;
END
$verify$;
COMMIT;
