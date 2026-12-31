-- BP03 activity history compatibility for the legacy live-game schema.
-- Additive only: preserves legacy routine/movement tables, rows, IDs and writer signatures.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_people.population_state') IS NULL
     OR to_regclass('sw_people.person_routine') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regclass('sw_core.event_type') IS NULL
     OR to_regclass('sw_player.identity_binding') IS NULL
     OR to_regclass('sw_people.bp03_runtime_compatibility_migration') IS NULL THEN
    RAISE EXCEPTION 'BP03 activity compatibility requires legacy people, routine, runtime, event, player-binding and compatibility-ledger interfaces';
  END IF;
  IF to_regclass('sw_people.person_activity_event') IS NOT NULL
     OR to_regprocedure('sw_people.record_person_activity(integer,text,bigint,bigint,bigint,text,integer,text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'BP03 activity history already exists; reconcile rather than duplicate';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_people' AND table_name='person_routine'
      AND column_name='routine_code'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_people' AND table_name='person_routine'
      AND column_name='schedule_spec'
  ) THEN
    RAISE EXCEPTION 'BP03 compatibility migration is only for the legacy routine schema';
  END IF;
END
$preflight$;

SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES
 ('PERSON_ACTIVITY_RECORDED',
  'A BP03 owner-validated sleep-cycle activity outcome was committed for a canonical non-player person'),
 ('NPC_ACTION_REQUESTED',
  'A trusted NPC Director requested a due NPC action through the isolated BP03 action queue'),
 ('PERSON_ROUTINE_RECORDED',
  'A BP03 owner-scoped routine plan was recorded for a canonical person')
ON CONFLICT(event_code) DO NOTHING;
GRANT USAGE ON SCHEMA sw_core TO sw_people_owner;
GRANT SELECT ON sw_core.event_type TO sw_people_owner;
GRANT INSERT,SELECT,REFERENCES ON sw_core.simulation_event TO sw_people_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_people_owner;
RESET ROLE;

SET LOCAL ROLE sw_runtime_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_people_owner;
GRANT SELECT ON sw_runtime.state TO sw_people_owner;
RESET ROLE;

GRANT USAGE ON SCHEMA sw_player TO sw_people_owner;
GRANT SELECT ON sw_player.identity_binding TO sw_people_owner;
GRANT USAGE,CREATE ON SCHEMA sw_people TO sw_people_owner;
GRANT SELECT,REFERENCES ON sw_people.person,sw_people.person_routine TO sw_people_owner;
GRANT SELECT ON sw_people.population_state TO sw_people_owner;
GRANT INSERT,SELECT ON sw_people.bp03_runtime_compatibility_migration TO sw_people_owner;

SET LOCAL ROLE sw_people_owner;

CREATE TABLE sw_people.person_activity_event (
  activity_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  activity_kind text NOT NULL CHECK (activity_kind IN ('sleep_start','wake_up')),
  routine_id bigint NOT NULL REFERENCES sw_people.person_routine(routine_id) ON DELETE RESTRICT,
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  local_day_index bigint NOT NULL CHECK (local_day_index>=0),
  local_weekday text NOT NULL CHECK (local_weekday IN ('mon','tue','wed','thu','fri','sat','sun')),
  local_minute integer NOT NULL CHECK (local_minute BETWEEN 0 AND 1439),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT
);
CREATE INDEX person_activity_person_tick_idx
  ON sw_people.person_activity_event(person_id,effective_tick,activity_id);
CREATE UNIQUE INDEX person_activity_once_per_sleep_day_idx
  ON sw_people.person_activity_event(person_id,routine_id,activity_kind,local_day_index);

CREATE FUNCTION sw_people.reject_person_activity_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 person activity history is append-only';
END
$guard$;
REVOKE ALL ON FUNCTION sw_people.reject_person_activity_mutation() FROM PUBLIC;

CREATE TRIGGER person_activity_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_activity_event
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_activity_mutation();
CREATE TRIGGER person_activity_no_truncate
BEFORE TRUNCATE ON sw_people.person_activity_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_activity_mutation();

CREATE FUNCTION sw_people.record_person_activity(
  p_person_id integer,
  p_activity_kind text,
  p_routine_id bigint,
  p_effective_tick bigint,
  p_local_day_index bigint,
  p_local_weekday text,
  p_local_minute integer,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_player
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_scope_status smallint;
  v_routine sw_people.person_routine%ROWTYPE;
  v_existing sw_people.person_activity_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_activity_id bigint;
  v_start_minute integer;
  v_end_minute integer;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_activity_kind IS NULL OR p_activity_kind NOT IN ('sleep_start','wake_up')
     OR p_routine_id IS NULL OR p_routine_id<=0
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_local_day_index IS NULL OR p_local_day_index<0
     OR p_local_weekday IS NULL OR p_local_weekday NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     OR p_local_minute IS NULL OR p_local_minute NOT BETWEEN 0 AND 1439
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'sleep-cycle activity requires canonical person, sleep routine, local schedule time and bounded provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ACTIVITY:'||p_person_id,0));
  SELECT * INTO v_existing FROM sw_people.person_activity_event
   WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF v_existing.person_id IS DISTINCT FROM p_person_id
       OR v_existing.activity_kind IS DISTINCT FROM p_activity_kind
       OR v_existing.routine_id IS DISTINCT FROM p_routine_id
       OR v_existing.effective_tick IS DISTINCT FROM p_effective_tick
       OR v_existing.local_day_index IS DISTINCT FROM p_local_day_index
       OR v_existing.local_weekday IS DISTINCT FROM p_local_weekday
       OR v_existing.local_minute IS DISTINCT FROM p_local_minute
       OR v_existing.actor_ref IS DISTINCT FROM p_actor_ref
       OR v_existing.reason IS DISTINCT FROM p_reason THEN
      RAISE EXCEPTION 'activity source reference replay conflicts with original content';
    END IF;
    RETURN v_existing.activity_id;
  END IF;

  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person activity can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'person activity must use the current canonical world tick';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_player.identity_binding WHERE person_id=p_person_id
  ) THEN
    RAISE EXCEPTION 'player-bound person cannot receive an NPC activity outcome';
  END IF;
  SELECT life_status,scope_status INTO v_life_status,v_scope_status
    FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 OR v_scope_status<>1 THEN
    RAISE EXCEPTION 'activity requires a living in-scope canonical NPC';
  END IF;

  SELECT * INTO v_routine FROM sw_people.person_routine r
   WHERE r.routine_id=p_routine_id AND r.person_id=p_person_id
     AND r.routine_code IN ('sleep','sleep_period')
     AND r.valid_from_tick<=v_tick
     AND (r.valid_to_tick IS NULL OR r.valid_to_tick>v_tick)
     AND NOT EXISTS (
       SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.valid_from_tick<=v_tick
     )
   FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'activity requires the NPC current active BP03 sleep routine';
  END IF;

  IF jsonb_typeof(v_routine.schedule_spec) IS DISTINCT FROM 'object'
     OR v_routine.schedule_spec->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(v_routine.schedule_spec->'days') IS DISTINCT FROM 'array'
     OR v_routine.schedule_spec->>'start' IS NULL
     OR (v_routine.schedule_spec->>'start') !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$'
     OR v_routine.schedule_spec->>'end' IS NULL
     OR (v_routine.schedule_spec->>'end') !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RAISE EXCEPTION 'activity requires a valid BP37 simulation-local sleep schedule';
  END IF;
  v_start_minute:=extract(hour FROM (v_routine.schedule_spec->>'start')::time)::integer*60
                  +extract(minute FROM (v_routine.schedule_spec->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (v_routine.schedule_spec->>'end')::time)::integer*60
                +extract(minute FROM (v_routine.schedule_spec->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute
     OR NOT (v_routine.schedule_spec->'days' ? p_local_weekday) THEN
    RAISE EXCEPTION 'activity requires a valid scheduled weekday and start/end interval';
  END IF;
  IF p_activity_kind='sleep_start' THEN
    IF p_local_minute<v_start_minute OR p_local_minute>=v_end_minute THEN
      RAISE EXCEPTION 'sleep start cannot be recorded outside the scheduled sleep interval';
    END IF;
  ELSE
    IF p_local_minute<v_end_minute THEN
      RAISE EXCEPTION 'wake-up cannot be recorded before the scheduled sleep period ends';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM sw_people.person_activity_event prior_sleep
       WHERE prior_sleep.person_id=p_person_id
         AND prior_sleep.routine_id=p_routine_id
         AND prior_sleep.activity_kind='sleep_start'
         AND prior_sleep.local_day_index=p_local_day_index
         AND prior_sleep.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'wake-up requires a recorded sleep-start outcome for this routine and local day';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
   WHERE event_code='PERSON_ACTIVITY_RECORDED';
  IF v_event_type IS NULL THEN
    RAISE EXCEPTION 'BP03 person activity event type is missing';
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('activity_kind',p_activity_kind,'routine_id',p_routine_id,
      'effective_tick',p_effective_tick,'local_day_index',p_local_day_index,
      'local_weekday',p_local_weekday,'local_minute',p_local_minute,
      'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:activity:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_activity_event(
    person_id,activity_kind,routine_id,effective_tick,local_day_index,local_weekday,
    local_minute,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_activity_kind,p_routine_id,p_effective_tick,p_local_day_index,
    p_local_weekday,p_local_minute,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING activity_id INTO v_activity_id;
  RETURN v_activity_id;
END
$fn$;

REVOKE ALL ON sw_people.person_activity_event FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_people TO sw_schema_verifier;
GRANT SELECT ON sw_people.person_activity_event TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) TO sw_game_command;

INSERT INTO sw_people.bp03_runtime_compatibility_migration(migration_version,migration_name)
VALUES (2,'additive BP03 append-only legacy runtime sleep-cycle activity owner')
ON CONFLICT (migration_version) DO NOTHING;

COMMENT ON TABLE sw_people.person_activity_event IS
  'BP03 append-only sourced NPC sleep-cycle outcomes. Routine plans alone are not completed activities.';
COMMENT ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) IS
  'Records a BP35-dispatched BP03 sleep-start or wake-up outcome for a living non-player person after validating the active routine and BP37 local schedule.';

RESET ROLE;

-- The general event queue already contains unrelated BP10 police work.
-- BP03 uses a dedicated claim function so its Director cannot claim those rows.
DO $claim_preflight$
BEGIN
  IF to_regclass('sw_runtime.event_work') IS NULL
     OR to_regclass('sw_runtime.event_work_attempt') IS NULL
     OR to_regclass('sw_runtime.event_work_prerequisite') IS NULL THEN
    RAISE EXCEPTION 'BP03 isolated dispatch requires the existing durable event-work queue';
  END IF;
  IF to_regprocedure('sw_runtime.claim_due_bp03_npc_action_work()') IS NOT NULL THEN
    RAISE EXCEPTION 'BP03 isolated event claim function already exists; reconcile rather than duplicate';
  END IF;
END
$claim_preflight$;

CREATE FUNCTION sw_runtime.claim_due_bp03_npc_action_work()
RETURNS TABLE(
 event_id bigint,event_code text,owner_domain text,handler_key text,
 handler_version integer,schema_version integer,due_tick bigint,priority integer,
 attempt_count integer,claim_token uuid,idempotency_key text,actor_ref text,
 source_division text,source_ref text,causation_event_id bigint,
 correlation_id uuid,visibility_class text,prerequisite_event_ids bigint[],
 max_attempts integer
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_core
AS $claim$
DECLARE
 runtime_row sw_runtime.state%ROWTYPE;
 selected sw_runtime.event_work%ROWTYPE;
 selected_code text;
 token uuid;
 prerequisites bigint[];
BEGIN
 SELECT * INTO runtime_row FROM sw_runtime.state
  WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR runtime_row.state<>2 OR NOT runtime_row.player_present THEN
  RETURN;
 END IF;

 SELECT ew.* INTO selected
 FROM sw_runtime.event_work ew
 WHERE ew.owner_domain='npc_actions'
   AND ew.handler_key='npc.actions.execute'
   AND ew.source_division='npc_action_catalogue'
   AND ew.actor_ref LIKE 'person:%'
   AND substring(ew.actor_ref FROM 8) <> ''
   AND substring(ew.actor_ref FROM 8) !~ '[^0-9]'
   AND substring(ew.actor_ref FROM 8) !~ '^0'
   AND EXISTS (
     SELECT 1 FROM sw_core.simulation_event se
     JOIN sw_core.event_type et USING(event_type_id)
     WHERE se.event_id=ew.event_id
       AND et.event_code='NPC_ACTION_REQUESTED'
   )
   AND ew.due_tick<=runtime_row.world_tick
   AND ew.retry_after_tick<=runtime_row.world_tick
   AND NOT EXISTS (
     SELECT 1 FROM sw_runtime.event_work_prerequisite dep
     JOIN sw_runtime.event_work parent ON parent.event_id=dep.prerequisite_event_id
     WHERE dep.event_id=ew.event_id AND parent.status<>'completed'
   )
 ORDER BY ew.due_tick ASC,ew.priority DESC,ew.event_id ASC
 LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN
  RETURN;
 END IF;

 SELECT et.event_code INTO selected_code
 FROM sw_core.simulation_event se
 JOIN sw_core.event_type et USING(event_type_id)
 WHERE se.event_id=selected.event_id;
 SELECT COALESCE(
   array_agg(dep.prerequisite_event_id ORDER BY dep.prerequisite_event_id),
   ARRAY[]::bigint[]
 ) INTO prerequisites
 FROM sw_runtime.event_work_prerequisite dep
 WHERE dep.event_id=selected.event_id;

 token:=gen_random_uuid();
 UPDATE sw_runtime.event_work ew
 SET status='claimed',claim_token=token,attempt_count=ew.attempt_count+1
 WHERE ew.event_id=selected.event_id;
 INSERT INTO sw_runtime.event_work_attempt(
   event_id,attempt_no,attempt_status,world_tick
 ) VALUES (
   selected.event_id,selected.attempt_count+1,'claimed',runtime_row.world_tick
 );

 RETURN QUERY
 SELECT selected.event_id,selected_code,selected.owner_domain,
   selected.handler_key,selected.handler_version,selected.schema_version,
   selected.due_tick,selected.priority,selected.attempt_count+1,token,
   selected.idempotency_key,selected.actor_ref,selected.source_division,
   selected.source_ref,se.causation_event_id,se.correlation_id,
   selected.visibility_class,prerequisites,selected.max_attempts::integer
 FROM sw_core.simulation_event se
 WHERE se.event_id=selected.event_id;
END
$claim$;

REVOKE ALL ON FUNCTION sw_runtime.claim_due_bp03_npc_action_work() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.claim_due_bp03_npc_action_work() TO sw_game_command;

COMMIT;

   AND EXISTS (
     SELECT 1 FROM sw_core.simulation_event se
     JOIN sw_core.event_type et USING(event_type_id)
     WHERE se.event_id=ew.event_id
       AND et.event_code='NPC_ACTION_REQUESTED'
   )
   AND ew.status IN ('pending','failed')
   AND ew.due_tick<=runtime_row.world_tick
   AND ew.retry_after_tick<=runtime_row.world_tick
   AND NOT EXISTS (
     SELECT 1 FROM sw_runtime.event_work_prerequisite dep
     JOIN sw_runtime.event_work parent ON parent.event_id=dep.prerequisite_event_id
     WHERE dep.event_id=ew.event_id AND parent.status<>'completed'
   )
 ORDER BY ew.due_tick ASC,ew.priority DESC,ew.event_id ASC
 LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN
  RETURN;
 END IF;

 SELECT et.event_code INTO selected_code
 FROM sw_core.simulation_event se
 JOIN sw_core.event_type et USING(event_type_id)
 WHERE se.event_id=selected.event_id;
 SELECT COALESCE(
   array_agg(dep.prerequisite_event_id ORDER BY dep.prerequisite_event_id),
   ARRAY[]::bigint[]
 ) INTO prerequisites
 FROM sw_runtime.event_work_prerequisite dep
 WHERE dep.event_id=selected.event_id;

 token:=gen_random_uuid();
 UPDATE sw_runtime.event_work ew
 SET status='claimed',claim_token=token,attempt_count=ew.attempt_count+1
 WHERE ew.event_id=selected.event_id;
 INSERT INTO sw_runtime.event_work_attempt(
   event_id,attempt_no,attempt_status,world_tick
 ) VALUES (
   selected.event_id,selected.attempt_count+1,'claimed',runtime_row.world_tick
 );

 RETURN QUERY
 SELECT selected.event_id,selected_code,selected.owner_domain,
   selected.handler_key,selected.handler_version,selected.schema_version,
   selected.due_tick,selected.priority,selected.attempt_count+1,token,
   selected.idempotency_key,selected.actor_ref,selected.source_division,
   selected.source_ref,se.causation_event_id,se.correlation_id,
   selected.visibility_class,prerequisites,selected.max_attempts::integer
 FROM sw_core.simulation_event se
 WHERE se.event_id=selected.event_id;
END
$claim$;

REVOKE ALL ON FUNCTION sw_runtime.claim_due_bp03_npc_action_work() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.claim_due_bp03_npc_action_work() TO sw_game_command;

COMMIT;
