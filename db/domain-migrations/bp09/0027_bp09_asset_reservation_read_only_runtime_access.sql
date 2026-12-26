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

GRANT SELECT ON sw_police.resource_asset_reservation TO sw_game_command;
REVOKE SELECT ON sw_police.resource_asset_reservation FROM sw_game_readonly;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER
 ON sw_police.resource_asset_reservation
 FROM PUBLIC,sw_game_command,sw_game_readonly;

COMMENT ON TABLE sw_police.resource_asset_reservation
 IS 'BP09-owned reservation ledger. Runtime may read reservation identity, beneficiary, unit, state and tick window; all lifecycle changes must use BP09 SECURITY DEFINER writers.';

COMMIT;
