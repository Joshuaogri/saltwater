\set ON_ERROR_STOP on
BEGIN;

INSERT INTO sw_people.person_routine(
 routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,
 source_ref,actor_ref,reason,event_id,recorded_tick
) VALUES (
 100,4,'sleep_period','SWN-01-01',
 '{"timezone":"simulation","days":["mon"],"start":"22:00","end":"23:00"}',
 68,'bp03:test-routine:4','npc-director:test','disposable BP03 activity fixture',9001,68
);

DO $activity$
DECLARE
 v_sleep bigint;
 v_wake bigint;
 v_replay bigint;
BEGIN
 v_sleep:=sw_people.record_person_activity(
  4,'sleep_start',100,68,0,'mon',1320,
  'bp03:test-activity:4:sleep:0','npc-director','fixture sleep-start outcome'
 );
 v_wake:=sw_people.record_person_activity(
  4,'wake_up',100,68,0,'mon',1380,
  'bp03:test-activity:4:wake:0','npc-director','fixture wake-up outcome'
 );
 v_replay:=sw_people.record_person_activity(
  4,'sleep_start',100,68,0,'mon',1320,
  'bp03:test-activity:4:sleep:0','npc-director','fixture sleep-start outcome'
 );
 IF v_sleep<=0 OR v_wake<=0 OR v_sleep=v_wake OR v_replay<>v_sleep THEN
  RAISE EXCEPTION 'BP03 activity owner did not persist and replay idempotently';
 END IF;

 BEGIN
  PERFORM sw_people.record_person_activity(
   4,'sleep_start',100,68,0,'mon',1321,
   'bp03:test-activity:4:sleep:0','npc-director','conflicting replay'
  );
  RAISE EXCEPTION 'conflicting source replay was accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='conflicting source replay was accepted' THEN RAISE; END IF;
 END;

 BEGIN
  PERFORM sw_people.record_person_activity(
   3,'sleep_start',100,68,0,'mon',1320,
   'bp03:test-activity:3:player','npc-director','player must be excluded'
  );
  RAISE EXCEPTION 'player-bound person received NPC activity';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='player-bound person received NPC activity' THEN RAISE; END IF;
 END;

 BEGIN
  PERFORM sw_people.record_person_activity(
   4,'sleep_start',100,68,0,'mon',1319,
   'bp03:test-activity:4:early','npc-director','early sleep-start rejected'
  );
  RAISE EXCEPTION 'out-of-window sleep-start was accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='out-of-window sleep-start was accepted' THEN RAISE; END IF;
 END;

 IF (SELECT count(*) FROM sw_people.person_activity_event
     WHERE person_id=4 AND routine_id=100 AND local_day_index=0)<>2 THEN
  RAISE EXCEPTION 'BP03 activity history count is incorrect';
 END IF;
 IF (SELECT count(*) FROM sw_core.simulation_event
     WHERE source_ref LIKE 'bp03:test-activity:%')<>2 THEN
  RAISE EXCEPTION 'BP03 activity simulation-event audit count is incorrect';
 END IF;
 IF (SELECT count(*) FROM sw_people.person_activity_event WHERE person_id=3)<>0 THEN
  RAISE EXCEPTION 'player activity was persisted';
 END IF;
 IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>68 THEN
  RAISE EXCEPTION 'BP03 activity owner changed the canonical game tick';
 END IF;
END
$activity$;

DO $append_only$
BEGIN
 BEGIN
  UPDATE sw_people.person_activity_event
   SET reason='tampered'
   WHERE source_ref='bp03:test-activity:4:sleep:0';
  RAISE EXCEPTION 'BP03 activity history allowed an update';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='BP03 activity history allowed an update' THEN RAISE; END IF;
 END;
END
$append_only$;

ROLLBACK;
SELECT 'BP03 legacy sleep-cycle activity owner passed; replay, player exclusion, append-only history and tick invariance verified' AS result;
