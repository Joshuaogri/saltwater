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

DO $isolated_claim$
DECLARE
 v_bp10_event bigint;
 v_bp03_event bigint;
 v_claimed record;
BEGIN
 INSERT INTO sw_core.event_type(event_code,description)
 VALUES ('NPC_ACTION_REQUESTED','BP03 disposable NPC action'),
        ('BP10_UNRELATED_TEST','Unrelated BP10 disposable event')
 ON CONFLICT(event_code) DO NOTHING;

 INSERT INTO sw_core.simulation_event(
  event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
  attributes,idempotency_key
 )
 SELECT event_type_id,transaction_timestamp(),68,'person',4,
        'bp03:test-queue:bp10','{}'::jsonb,'bp03:test-queue:bp10'
 FROM sw_core.event_type WHERE event_code='BP10_UNRELATED_TEST'
 RETURNING event_id INTO v_bp10_event;

 INSERT INTO sw_core.simulation_event(
  event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
  attributes,idempotency_key
 )
 SELECT event_type_id,transaction_timestamp(),68,'person',4,
        'bp03:test-queue:npc','{}'::jsonb,'bp03:test-queue:npc'
 FROM sw_core.event_type WHERE event_code='NPC_ACTION_REQUESTED'
 RETURNING event_id INTO v_bp03_event;

 INSERT INTO sw_runtime.event_work(
  event_id,owner_domain,handler_key,handler_version,schema_version,due_tick,
  idempotency_key,actor_ref,source_division,source_ref,visibility_class,created_tick
 ) VALUES
 (
  v_bp10_event,'police','bp10:gameworld-access-node-connector',1,1,68,
  'bp03:test-work:bp10','person:4','bp10','unrelated','internal',68
 ),
 (
  v_bp03_event,'npc_actions','npc.actions.execute',1,1,68,
  'bp03:test-work:npc','person:4','npc_action_catalogue','sleep','internal',68
 );

 SELECT * INTO v_claimed FROM sw_runtime.claim_due_bp03_npc_action_work();
 IF v_claimed.event_id IS DISTINCT FROM v_bp03_event
    OR v_claimed.event_code IS DISTINCT FROM 'NPC_ACTION_REQUESTED'
    OR v_claimed.owner_domain IS DISTINCT FROM 'npc_actions'
    OR v_claimed.handler_key IS DISTINCT FROM 'npc.actions.execute' THEN
  RAISE EXCEPTION 'BP03 isolated claim did not select its own NPC action';
 END IF;
 IF (SELECT status FROM sw_runtime.event_work WHERE event_id=v_bp03_event)<>'claimed'
    OR (SELECT attempt_count FROM sw_runtime.event_work WHERE event_id=v_bp03_event)<>1 THEN
  RAISE EXCEPTION 'BP03 event claim state or attempt count is incorrect';
 END IF;
 IF (SELECT status FROM sw_runtime.event_work WHERE event_id=v_bp10_event)<>'pending'
    OR (SELECT attempt_count FROM sw_runtime.event_work WHERE event_id=v_bp10_event)<>0 THEN
  RAISE EXCEPTION 'BP03 isolated claim touched an unrelated BP10 event';
 END IF;
 IF (SELECT count(*) FROM sw_runtime.event_work_attempt WHERE event_id=v_bp03_event)<>1
    OR (SELECT count(*) FROM sw_runtime.event_work_attempt WHERE event_id=v_bp10_event)<>0 THEN
  RAISE EXCEPTION 'BP03 isolated claim wrote an unrelated event attempt';
 END IF;
 SELECT * INTO v_claimed FROM sw_runtime.claim_due_bp03_npc_action_work();
 IF FOUND THEN
  RAISE EXCEPTION 'BP03 isolated claim returned unexpected work after first claim: event %, owner %, handler %, code %',
   v_claimed.event_id,v_claimed.owner_domain,v_claimed.handler_key,v_claimed.event_code;
 END IF;
 IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>68 THEN
  RAISE EXCEPTION 'BP03 isolated claim changed the shared simulation tick';
 END IF;
END
$isolated_claim$;

ROLLBACK;
SELECT 'BP03 legacy sleep-cycle activity and isolated dispatch passed; unrelated BP10 work and game tick remained untouched' AS result;
