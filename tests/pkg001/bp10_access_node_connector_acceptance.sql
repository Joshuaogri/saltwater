BEGIN;
DO $bp10_connector$
BEGIN
  IF to_regclass('sw_police.patrol_access_node_connector') IS NULL
     OR to_regprocedure('sw_police.resolve_patrol_access_node(text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP10 authoritative access-node connector is not installed';
  END IF;
  BEGIN
    PERFORM * FROM sw_police.resolve_patrol_access_node(
      'SW-TEST-UNRESOLVED-ACCESS-POINT',0
    );
    RAISE EXCEPTION 'unmapped access point unexpectedly resolved';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='unmapped access point unexpectedly resolved' THEN
      RAISE;
    END IF;
  END;
END
$bp10_connector$;
ROLLBACK;
