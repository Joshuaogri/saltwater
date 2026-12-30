\set ON_ERROR_STOP on
BEGIN;

-- A routine/movement write is allowed only while the simulation is running.
UPDATE sw_runtime.state
   SET state=1,player_present=false
 WHERE singleton=1 AND state=0 AND bootstrap_open=true AND world_tick=0;
UPDATE sw_runtime.state
   SET state=2,player_present=true,bootstrap_open=false
 WHERE singleton=1 AND state=1 AND bootstrap_open=true AND world_tick=0;

-- Minimal BP02-owned canonical spatial identities for this disposable test.
SET LOCAL ROLE sw_geo_owner;
INSERT INTO sw_geo.entity(entity_code,kind)
VALUES ('SW-POI-CI-HOME',6),('SW-POI-CI-WORK',6),('SW-POI-CI-OTHER',6);
INSERT INTO sw_geo.bp02_feature(source_id,entity_type,name,geometry,properties)
VALUES
 ('SW-POI-CI-HOME','landmark','Acceptance Home','{"type":"Point","coordinates":[10,10]}'::jsonb,'{}'::jsonb),
 ('SW-POI-CI-WORK','landmark','Acceptance Workplace','{"type":"Point","coordinates":[20,20]}'::jsonb,'{}'::jsonb),
 ('SW-POI-CI-OTHER','landmark','Acceptance Other Location','{"type":"Point","coordinates":[30,30]}'::jsonb,'{}'::jsonb);
RESET ROLE;

SET LOCAL ROLE sw_game_command;
SELECT sw_people.create_person(
  'Morgan','Routine','BP03:CI:ROUTINE:PERSON:0001','bp03-ci',
  'Disposable BP03 routine and movement acceptance'
 ) AS bp03_routine_person_id \gset

SELECT sw_people.create_person(
  'Casey','Player','BP03:CI:PLAYER:PERSON:0001','bp03-ci',
  'Disposable player-bound identity for NPC activity exclusion'
) AS bp03_player_person_id \gset
INSERT INTO sw_auth.player_binding_fixture(person_id)
VALUES (:'bp03_player_person_id'::integer);

SELECT sw_people.create_person(
  'Riley','Dormant','BP03:CI:OUTSCOPE:PERSON:0001','bp03-ci',
  'Disposable out-of-scope NPC for activity acceptance'
) AS bp03_outscope_person_id \gset

-- Admit the routine subject through BP03's sourced qualification writer.
SELECT sw_people.set_population_qualifications(
  :'bp03_routine_person_id'::integer,true,false,false,
  'BP03-CI:POPULATION:ROUTINE-PERSON','bp03-ci',
  'Resident subject for persistent wake-up activity acceptance'
);

-- The BP02 resolver is the only geography interface consumed by BP03.
DO $location$
BEGIN
  IF sw_geo.resolve_bp02_location('bp02:bp02_landmark:SW-POI-CI-HOME') IS NULL
     OR sw_geo.resolve_bp02_location('bp02:bp02_landmark:SW-POI-CI-WORK') IS NULL
     OR sw_geo.resolve_bp02_location('bp02:bp02_landmark:SW-POI-CI-OTHER') IS NULL THEN
    RAISE EXCEPTION 'BP02 canonical location resolver failed';
  END IF;
END
$location$;

-- Routine creation and exact replay.
SELECT sw_people.record_person_routine(
  :'bp03_routine_person_id'::integer,
  'weekday_activity',
  'bp02:bp02_landmark:SW-POI-CI-WORK',
  '{"days":["mon","tue","wed","thu","fri"],"start":"09:00","end":"17:00","timezone":"simulation"}'::jsonb,
  0,NULL,NULL,
  'BP03-CI:ROUTINE:WEEKDAY','bp03-ci',
  'Planned routine reference; not proof of employment attendance'
) AS bp03_routine_id \gset

SELECT sw_people.record_person_routine(
  :'bp03_routine_person_id'::integer,
  'weekday_activity',
  'bp02:bp02_landmark:SW-POI-CI-WORK',
  '{"days":["mon","tue","wed","thu","fri"],"start":"09:00","end":"17:00","timezone":"simulation"}'::jsonb,
  0,NULL,NULL,
  'BP03-CI:ROUTINE:WEEKDAY','bp03-ci',
  'Planned routine reference; not proof of employment attendance'
) AS bp03_routine_replay_id \gset

DO $routine$
DECLARE v_person integer; v_routine bigint;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  SELECT routine_id INTO v_routine FROM sw_people.person_routine
   WHERE source_ref='BP03-CI:ROUTINE:WEEKDAY';
  IF (SELECT count(*) FROM sw_people.person_routine
      WHERE source_ref='BP03-CI:ROUTINE:WEEKDAY')<>1 THEN
    RAISE EXCEPTION 'routine replay created a duplicate';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_people.person_routine_current
                 WHERE routine_id=v_routine AND person_id=v_person) THEN
    RAISE EXCEPTION 'current routine projection did not return the active routine';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_people.person_routine
                 WHERE routine_id=v_routine
                   AND location_spatial_id=sw_geo.resolve_bp02_location('bp02:bp02_landmark:SW-POI-CI-WORK')) THEN
    RAISE EXCEPTION 'routine did not retain its BP02-resolved spatial identity';
  END IF;
END
$routine$;

-- A BP35-dispatched BP03 wake-up requires a completed, active sleep routine.
SELECT sw_people.record_person_routine(
  :'bp03_routine_person_id'::integer,
  'sleep',
  'bp02:bp02_landmark:SW-POI-CI-HOME',
  '{"days":["mon","tue","wed","thu","fri"],"start":"00:00","end":"08:00","timezone":"simulation"}'::jsonb,
  0,NULL,NULL,
  'BP03-CI:ROUTINE:SLEEP','bp35-ci',
  'Sourced sleep routine for wake-up activity acceptance'
) AS bp03_sleep_routine_id \gset

DO $sleep_start_required$
DECLARE v_person integer; v_routine bigint;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  SELECT routine_id INTO v_routine FROM sw_people.person_routine
   WHERE source_ref='BP03-CI:ROUTINE:SLEEP';
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_person,'wake_up',v_routine,0,0,'mon',480,
      'BP03-CI:ACTIVITY:WAKE-WITHOUT-SLEEP','bp35-ci',
      'Must reject wake-up without a recorded sleep start'
    );
    RAISE EXCEPTION 'wake-up without sleep-start outcome was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='wake-up without sleep-start outcome was accepted' THEN RAISE; END IF;
  END;
END
$sleep_start_required$;

SELECT sw_people.record_person_activity(
  :'bp03_routine_person_id'::integer,'sleep_start',
  :'bp03_sleep_routine_id'::bigint,0,0,'mon',0,
  'BP03-CI:ACTIVITY:SLEEP-START','bp35-ci',
  'BP35 dispatched sleep start; BP03 owner outcome'
) AS bp03_sleep_start_activity_id \gset

SELECT sw_people.record_person_activity(
  :'bp03_routine_person_id'::integer,'wake_up',
   :'bp03_sleep_routine_id'::bigint,0,0,'mon',480,
  'BP03-CI:ACTIVITY:WAKE-UP','bp35-ci',
  'BP35 dispatched wake-up; BP03 owner outcome'
) AS bp03_wake_activity_id \gset

SELECT sw_people.record_person_activity(
  :'bp03_routine_person_id'::integer,'wake_up',
  :'bp03_sleep_routine_id'::bigint,0,0,'mon',480,
  'BP03-CI:ACTIVITY:WAKE-UP','bp35-ci',
  'BP35 dispatched wake-up; BP03 owner outcome'
) AS bp03_wake_activity_replay_id \gset

SELECT CASE
  WHEN :'bp03_wake_activity_id'::bigint=:'bp03_wake_activity_replay_id'::bigint THEN 1
  ELSE 1/0
END AS bp03_wake_replay_same_activity;

DO $activity$
DECLARE v_person integer; v_activity bigint; v_sleep bigint;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  SELECT routine_id INTO v_sleep FROM sw_people.person_routine
   WHERE source_ref='BP03-CI:ROUTINE:SLEEP';
  SELECT activity_id INTO v_activity FROM sw_people.person_activity_event
   WHERE source_ref='BP03-CI:ACTIVITY:WAKE-UP';
  IF v_activity IS NULL
     OR (SELECT count(*) FROM sw_people.person_activity_event
         WHERE source_ref='BP03-CI:ACTIVITY:WAKE-UP')<>1
     OR NOT EXISTS (
       SELECT 1 FROM sw_people.person_activity_event
        WHERE activity_id=v_activity AND person_id=v_person
          AND activity_kind='wake_up' AND effective_tick=0 AND local_day_index=0
          AND routine_id=v_sleep
     ) THEN
    RAISE EXCEPTION 'wake-up activity did not persist exactly once against its BP03 sleep routine';
  END IF;
END
$activity$;

DO $activity_reject$
DECLARE v_person integer; v_player integer; v_outscope integer; v_sleep bigint; v_work bigint;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  SELECT routine_id INTO v_sleep FROM sw_people.person_routine
   WHERE source_ref='BP03-CI:ROUTINE:SLEEP';
  SELECT routine_id INTO v_work FROM sw_people.person_routine
   WHERE source_ref='BP03-CI:ROUTINE:WEEKDAY';
  SELECT person_id INTO v_player FROM sw_people.person
   WHERE source_ref='BP03:CI:PLAYER:PERSON:0001';
  SELECT person_id INTO v_outscope FROM sw_people.person
   WHERE source_ref='BP03:CI:OUTSCOPE:PERSON:0001';
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_person,'wake_up',v_sleep,0,0,'mon',479,
      'BP03-CI:ACTIVITY:EARLY','bp35-ci','Must reject early wake-up'
    );
    RAISE EXCEPTION 'wake-up before scheduled sleep end was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='wake-up before scheduled sleep end was accepted' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_person,'wake_up',v_sleep,0,0,'mon',481,
      'BP03-CI:ACTIVITY:WAKE-UP-DUPLICATE','bp35-ci',
      'A sleep routine may produce only one wake-up per local simulation day'
    );
    RAISE EXCEPTION 'duplicate same-day wake-up was accepted';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_person,'wake_up',v_sleep,1,0,'mon',481,
      'BP03-CI:ACTIVITY:WAKE-UP','bp35-ci',
      'Conflicting provenance for an existing source reference'
    );
    RAISE EXCEPTION 'non-identical activity replay was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'activity source_ref already exists with different content' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_person,'wake_up',v_sleep,0,NULL,'mon',600,
      'BP03-CI:ACTIVITY:MISSING-DAY','bp35-ci','Must reject missing local day index'
    );
    RAISE EXCEPTION 'wake-up with a missing local day index was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='wake-up with a missing local day index was accepted' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_person,'wake_up',v_sleep,0,0,'sat',600,
      'BP03-CI:ACTIVITY:WRONG-DAY','bp35-ci','Must reject unscheduled weekday'
    );
    RAISE EXCEPTION 'wake-up on an unscheduled weekday was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='wake-up on an unscheduled weekday was accepted' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_person,'wake_up',v_work,0,0,'mon',600,
      'BP03-CI:ACTIVITY:NOT-SLEEP','bp35-ci','Must reject non-sleep routine'
    );
    RAISE EXCEPTION 'wake-up against a non-sleep routine was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='wake-up against a non-sleep routine was accepted' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_outscope,'wake_up',v_sleep,0,0,'mon',600,
      'BP03-CI:ACTIVITY:OUT-OF-SCOPE','bp35-ci',
      'Out-of-scope NPC must not receive an activity outcome'
    );
    RAISE EXCEPTION 'out-of-scope person received an NPC activity outcome';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='out-of-scope person received an NPC activity outcome' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_player,'wake_up',v_sleep,0,0,'mon',600,
      'BP03-CI:ACTIVITY:PLAYER','bp35-ci','Player-bound identity must never receive NPC activity'
    );
    RAISE EXCEPTION 'player-bound person received an NPC activity outcome';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='player-bound person received an NPC activity outcome' THEN RAISE; END IF;
  END;
END
$activity_reject$;

-- Overlapping time at another location is rejected.
DO $conflict$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  BEGIN
    PERFORM sw_people.record_person_routine(
      v_person,'second_activity','bp02:bp02_landmark:SW-POI-CI-OTHER',
      '{"days":["mon","tue","wed","thu","fri"],"start":"12:00","end":"14:00","timezone":"simulation"}'::jsonb,
      0,NULL,NULL,'BP03-CI:ROUTINE:CONFLICT','bp03-ci','Overlapping location must be rejected'
    );
    RAISE EXCEPTION 'overlapping routine at a different BP02 location was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='overlapping routine at a different BP02 location was accepted' THEN RAISE; END IF;
  END;
END
$conflict$;

-- A successor is append-only and replaces the previous current routine.
SELECT sw_people.record_person_routine(
  :'bp03_routine_person_id'::integer,
  'weekday_activity',
  'bp02:bp02_landmark:SW-POI-CI-HOME',
  '{"days":["mon","tue","wed","thu","fri"],"start":"18:00","end":"22:00","timezone":"simulation"}'::jsonb,
  0,NULL,:'bp03_routine_id'::bigint,
  'BP03-CI:ROUTINE:EVENING','bp03-ci',
  'Routine successor fixture'
) AS bp03_routine_successor_id \gset

DO $successor$
DECLARE v_person integer; v_prior bigint; v_successor bigint;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  SELECT routine_id INTO v_prior FROM sw_people.person_routine
   WHERE source_ref='BP03-CI:ROUTINE:WEEKDAY';
  SELECT routine_id INTO v_successor FROM sw_people.person_routine
   WHERE source_ref='BP03-CI:ROUTINE:EVENING';
  IF EXISTS (SELECT 1 FROM sw_people.person_routine_current
             WHERE routine_id=v_prior)
     OR NOT EXISTS (SELECT 1 FROM sw_people.person_routine_current
                    WHERE routine_id=v_successor AND person_id=v_person) THEN
    RAISE EXCEPTION 'routine successor did not replace the previous current routine';
  END IF;
END
$successor$;

-- Movement is sourced, uses BP02-resolved endpoints, and does not imply presence.
SELECT sw_people.record_person_movement(
  :'bp03_routine_person_id'::integer,
  'bp02:bp02_landmark:SW-POI-CI-HOME',
  'bp02:bp02_landmark:SW-POI-CI-WORK',
  'estimated','walking',0.750,0,
  'BP03-CI:MOVEMENT:COMMUTE','bp03-ci',
  'Fixture movement estimate; not verified physical presence'
) AS bp03_movement_id \gset

DO $movement$
DECLARE v_person integer; v_movement bigint;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  SELECT movement_id INTO v_movement FROM sw_people.person_movement_event
   WHERE source_ref='BP03-CI:MOVEMENT:COMMUTE';
  IF (SELECT count(*) FROM sw_people.person_movement_event
      WHERE source_ref='BP03-CI:MOVEMENT:COMMUTE')<>1 THEN
    RAISE EXCEPTION 'movement record missing or duplicated';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_people.person_movement_event
    WHERE movement_id=v_movement AND person_id=v_person
      AND certainty_kind='estimated' AND travel_mode='walking' AND confidence=0.750
      AND from_spatial_id=sw_geo.resolve_bp02_location('bp02:bp02_landmark:SW-POI-CI-HOME')
      AND to_spatial_id=sw_geo.resolve_bp02_location('bp02:bp02_landmark:SW-POI-CI-WORK')
  ) THEN
    RAISE EXCEPTION 'movement lost its certainty, mode or BP02 spatial endpoints';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_people.person_movement_summary
    WHERE person_id=v_person AND movement_event_count=1 AND latest_movement_tick=0
  ) THEN
    RAISE EXCEPTION 'movement summary did not reconcile';
  END IF;
  IF (SELECT physically_present FROM sw_people.population_state WHERE person_id=v_person) THEN
    RAISE EXCEPTION 'estimated movement incorrectly asserted physical presence';
  END IF;
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>0 THEN
    RAISE EXCEPTION 'routine or movement writer advanced the canonical world tick';
  END IF;
END
$movement$;

-- Future movement and a discontinuous origin are rejected.
DO $invalid_movement$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  BEGIN
    PERFORM sw_people.record_person_movement(
      v_person,'bp02:bp02_landmark:SW-POI-CI-WORK',
      'bp02:bp02_landmark:SW-POI-CI-HOME',
      'observed','walking',1.000,1,
      'BP03-CI:MOVEMENT:FUTURE','bp03-ci','Future movement should fail'
    );
    RAISE EXCEPTION 'future movement unexpectedly accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='future movement unexpectedly accepted' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM sw_people.record_person_movement(
      v_person,'bp02:bp02_landmark:SW-POI-CI-OTHER',
      'bp02:bp02_landmark:SW-POI-CI-HOME',
      'estimated','walking',0.500,0,
      'BP03-CI:MOVEMENT:DISCONTINUITY','bp03-ci','Discontinuous origin should fail'
    );
    RAISE EXCEPTION 'discontinuous movement origin unexpectedly accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='discontinuous movement origin unexpectedly accepted' THEN RAISE; END IF;
  END;
END
$invalid_movement$;

-- Routine and movement history cannot be edited, even by the BP03 owner.
RESET ROLE;
SET LOCAL ROLE sw_people_owner;
DO $immutable$
BEGIN
  BEGIN
    UPDATE sw_people.person_routine SET reason='tampered'
     WHERE source_ref='BP03-CI:ROUTINE:WEEKDAY';
    RAISE EXCEPTION 'routine mutation unexpectedly accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='routine mutation unexpectedly accepted' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE sw_people.person_activity_event SET reason='tampered'
     WHERE source_ref='BP03-CI:ACTIVITY:WAKE-UP';
    RAISE EXCEPTION 'activity mutation unexpectedly accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='activity mutation unexpectedly accepted' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE sw_people.person_movement_event SET reason='tampered'
     WHERE source_ref='BP03-CI:MOVEMENT:COMMUTE';
    RAISE EXCEPTION 'movement mutation unexpectedly accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='movement mutation unexpectedly accepted' THEN RAISE; END IF;
  END;
END
$immutable$;
RESET ROLE;

DO $acl$
BEGIN
  IF has_table_privilege('sw_game_command','sw_people.person_routine','INSERT')
     OR has_table_privilege('sw_game_command','sw_people.person_routine','UPDATE')
     OR has_table_privilege('sw_game_command','sw_people.person_routine','DELETE')
     OR has_table_privilege('sw_game_readonly','sw_people.person_movement_event','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_people.person_movement_event','UPDATE')
     OR has_table_privilege('sw_game_readonly','sw_people.person_movement_event','DELETE')
     OR has_table_privilege('sw_game_command','sw_people.person_activity_event','INSERT')
     OR has_table_privilege('sw_game_command','sw_people.person_activity_event','UPDATE')
     OR has_table_privilege('sw_game_command','sw_people.person_activity_event','DELETE')
     OR has_table_privilege('sw_game_readonly','sw_people.person_activity_event','INSERT')
     OR has_function_privilege('sw_game_readonly',
       'sw_people.record_person_activity(integer,text,bigint,bigint,bigint,text,integer,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_people.record_person_routine(integer,text,text,jsonb,bigint,bigint,bigint,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_people.record_person_movement(integer,text,text,text,text,numeric,bigint,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP03 routine/movement direct-write or read-only access boundary failed';
  END IF;
END
$acl$;

-- Paused simulation rejects new routine/movement records; no tick is advanced.
UPDATE sw_runtime.state SET state=3,player_present=false
 WHERE singleton=1 AND state=2 AND world_tick=0;
SET LOCAL ROLE sw_game_command;
DO $paused$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person FROM sw_people.person
   WHERE source_ref='BP03:CI:ROUTINE:PERSON:0001';
  BEGIN
    PERFORM sw_people.record_person_routine(
      v_person,'paused_test','bp02:bp02_landmark:SW-POI-CI-HOME',
      '{"days":["sat"],"start":"10:00","end":"11:00","timezone":"simulation"}'::jsonb,
      0,NULL,NULL,'BP03-CI:ROUTINE:PAUSED','bp03-ci','Paused simulation must reject progress'
    );
    RAISE EXCEPTION 'routine write while paused unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='routine write while paused unexpectedly succeeded' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM sw_people.record_person_activity(
      v_person,'wake_up',(
        SELECT routine_id FROM sw_people.person_routine
        WHERE source_ref='BP03-CI:ROUTINE:SLEEP'
      ),0,0,'mon',480,'BP03-CI:ACTIVITY:PAUSED','bp35-ci',
      'Paused simulation must reject activity outcomes'
    );
    RAISE EXCEPTION 'activity write while paused unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='activity write while paused unexpectedly succeeded' THEN RAISE; END IF;
  END;
END
$paused$;
RESET ROLE;

DO $clock$
BEGIN
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>0 THEN
    RAISE EXCEPTION 'BP03 routine/movement acceptance changed the world tick';
  END IF;
END
$clock$;

ROLLBACK;
SELECT 'BP03 routines/movement/activity acceptance passed; fixtures rolled back; tick unchanged' AS result;
