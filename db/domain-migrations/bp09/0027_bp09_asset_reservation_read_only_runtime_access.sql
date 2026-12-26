-- BP09 owns asset reservation state. BP16 task start may inspect reservation
-- identity and its active window, but runtime roles must never write this table.
BEGIN;
SET LOCAL ROLE sw_police_owner;

DO $preflight$
BEGIN
 IF to_regclass('sw_police.resource_asset_reservation') IS NULL THEN
  RAISE EXCEPTION 'BP09 0027 requires the BP09 asset reservation table';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN
  RAISE EXCEPTION 'BP09 0027 requires sw_game_command';
 END IF;
END
$preflight$;

GRANT SELECT ON sw_police.resource_asset_reservation TO sw_game_command,sw_game_readonly;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER
 ON sw_police.resource_asset_reservation
 FROM PUBLIC,sw_game_command,sw_game_readonly;

-- A SECURITY DEFINER read boundary performs the row lock as the BP09 owner.
-- Runtime roles remain SELECT-only and do not need table UPDATE privileges
-- merely to obtain a stable reservation snapshot.
CREATE FUNCTION sw_police.bp09_read_asset_reservations(p_reservation_ids text[])
RETURNS TABLE(
 reservation_id text,
 asset_id text,
 unit_id text,
 reserved_for_personnel_id uuid,
 reservation_state text,
 start_tick bigint,
 end_tick bigint,
 purpose text
)
LANGUAGE sql VOLATILE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_read_reservations$
 SELECT r.reservation_id,r.asset_id,r.unit_id,r.reserved_for_personnel_id,
        r.reservation_state,r.start_tick,r.end_tick,r.purpose
 FROM sw_police.resource_asset_reservation r
 WHERE r.reservation_id=ANY(p_reservation_ids)
 FOR SHARE
$bp09_read_reservations$;
ALTER FUNCTION sw_police.bp09_read_asset_reservations(text[]) OWNER TO sw_police_owner;
REVOKE ALL ON FUNCTION sw_police.bp09_read_asset_reservations(text[])
 FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_read_asset_reservations(text[])
 TO sw_game_command;

COMMENT ON TABLE sw_police.resource_asset_reservation
 IS 'BP09-owned reservation ledger. Runtime may read reservation identity, beneficiary, unit, state and tick window; all lifecycle changes must use BP09 SECURITY DEFINER writers.';

COMMIT;
