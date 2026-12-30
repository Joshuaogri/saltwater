\set ON_ERROR_STOP on
BEGIN;
DO $pre$
BEGIN
 IF (SELECT count(*) FROM sw_people.person_movement_event )<>68 THEN RAISE EXCEPTION 'fixture count wrong'; END IF;
 IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>68 THEN RAISE EXCEPTION 'fixture tick wrong'; END IF;
END $pre$;
DO $backfill$
BEGIN
 IF (SELECT count(*) FROM sw_people.person_movement_spatial_identity )<>68 THEN RAISE EXCEPTION 'movement backfill incomplete'; END IF;
 IF EXISTS (SELECT 1 FROM sw_people.person_movement_event_bp03_compat WHERE from_spatial_id IS NULL OR to_spatial_id IS NULL) THEN RAISE EXCEPTION 'movement spatial view has null identity'; END IF;
END $backfill$;
-- A future legacy insert is bridged automatically without changing the legacy row contract.
INSERT INTO sw_people.person_movement_event(movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id)
VALUES(69,3,'SWN-11-01','SWN-01-01','estimated','walking',0.75,12,68,'legacy-step-future-69','player:test','future compatibility step',12);
DO $future$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM sw_people.person_movement_event_bp03_compat WHERE movement_id=69 AND from_spatial_id=1011 AND to_spatial_id=1001) THEN RAISE EXCEPTION 'future movement was not spatially bridged'; END IF;
END $future$;
INSERT INTO sw_people.person_routine(routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,source_ref,actor_ref,reason,event_id,recorded_tick)
VALUES(1,3,'weekday','SWN-01-01','{"days":["mon"],"start":"09:00","end":"10:00"}',68,'legacy-routine-1','player:test','fixture routine',101,68);
DO $routine$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM sw_people.person_routine_bp03_compat WHERE routine_id=1 AND location_spatial_id=1001) THEN RAISE EXCEPTION 'routine was not spatially bridged'; END IF;
END $routine$;
DO $immutable$
BEGIN
 BEGIN
  UPDATE sw_people.person_movement_event SET reason='changed' WHERE movement_id=1;
  RAISE EXCEPTION 'legacy movement immutability was lost';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM='legacy movement immutability was lost' THEN RAISE; END IF; END;
END $immutable$;
DO $acl$
BEGIN
 IF NOT has_table_privilege('sw_game_readonly','sw_people.person_movement_event_bp03_compat','SELECT')
    OR NOT has_table_privilege('sw_game_readonly','sw_people.person_routine_bp03_compat','SELECT')
    OR NOT has_table_privilege('sw_game_command','sw_people.person_movement_event_bp03_compat','SELECT')
    OR NOT has_table_privilege('sw_game_command','sw_people.person_routine_bp03_compat','SELECT') THEN
   RAISE EXCEPTION 'BP03 compatibility views are not readable by gameplay roles';
 END IF;
END $acl$;
DO $clock$
BEGIN
 IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>68 THEN RAISE EXCEPTION 'compatibility bridge changed tick'; END IF;
 IF (SELECT count(*) FROM sw_people.person_movement_event )<>69 THEN RAISE EXCEPTION 'unexpected legacy movement row count'; END IF;
END $clock$;
ROLLBACK;
SELECT 'BP03 runtime compatibility fixture passed; legacy movement history and tick preserved' AS result;
