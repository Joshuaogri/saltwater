-- BP03-owned append-only activity outcomes. BP35 dispatches the owner handler;
-- BP37 supplies the local simulation weekday/minute used for schedule validation.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_people.population_state') IS NULL
     OR to_regclass('sw_people.person_routine') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NULL THEN
    RAISE EXCEPTION 'BP03 activity history requires canonical people, routines, runtime, event and authoritative player-binding interfaces';
  END IF;
  IF to_regclass('sw_people.person_activity_event') IS NOT NULL THEN
    RAISE EXCEPTION 'BP03 person activity history already exists; reconcile rather than duplicate';
  END IF;
END
$preflight$;

SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('PERSON_ACTIVITY_RECORDED',
        'A BP03 owner-validated sleep-cycle activity outcome was committed for a canonical non-player person')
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

SET LOCAL ROLE sw_auth_owner;
GRANT USAGE ON SCHEMA sw_auth TO sw_people_owner;
GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer) TO sw_people_owner;
RESET ROLE;

SET LOCAL ROLE sw_people_owner;

CREATE TABLE sw_people.person_activity_event (
  activity_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  activity_kind text NOT NULL CHECK (activity_kind IN ('sleep_start','wake_up')),
  routine_id bigint NOT NULL REFERENCES sw_people.person_routine(routine_id) ON DELETE RESTRICT,
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  local_day_index bigint NOT NULL,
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
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_auth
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
     OR p_activity_kind NOT IN ('sleep_start','wake_up')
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
      RAISE EXCEPTION 'activity source_ref already exists with different content';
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

  IF COALESCE(sw_auth.is_player_person_bound(p_person_id),true) THEN
    RAISE EXCEPTION 'player-bound person cannot receive an NPC activity outcome';
  END IF;
  SELECT life_status,scope_status INTO v_life_status,v_scope_status
    FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 OR v_scope_status<>1 THEN
    RAISE EXCEPTION 'activity requires a living in-scope canonical NPC';
  END IF;

  SELECT * INTO v_routine FROM sw_people.person_routine
   WHERE routine_id=p_routine_id AND person_id=p_person_id
     AND routine_kind IN ('sleep','sleep_period')
     AND effective_tick<=v_tick
     AND (end_tick IS NULL OR end_tick>v_tick)
     AND NOT EXISTS (
       SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=person_routine.routine_id
          AND successor.effective_tick<=v_tick
     )
   FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'wake-up requires the NPC current active BP03 sleep routine';
  END IF;

  IF jsonb_typeof(v_routine.schedule) IS DISTINCT FROM 'object'
     OR v_routine.schedule->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(v_routine.schedule->'days') IS DISTINCT FROM 'array'
     OR v_routine.schedule->>'start' IS NULL
     OR (v_routine.schedule->>'start') !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]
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
    person_id,activity_kind,routine_id,effective_tick,local_day_index,local_weekday,local_minute,
    source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_activity_kind,p_routine_id,p_effective_tick,p_local_day_index,p_local_weekday,
    p_local_minute,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING activity_id INTO v_activity_id;
  RETURN v_activity_id;
END
$fn$;

REVOKE ALL ON sw_people.person_activity_event FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) FROM PUBLIC;
GRANT SELECT ON sw_people.person_activity_event TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_activity_event IS
  'BP03 append-only sourced NPC sleep-cycle outcomes. Sleep-start and wake-up outcomes reference the active BP03 sleep routine and are dispatched through BP35; routine plans alone are not completed activities.';
COMMENT ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) IS
  'Records a BP35-dispatched BP03 wake-up outcome for a non-player living person only after the referenced active sleep routine weekday and scheduled end have been validated by the trusted BP37-aware owner handler.';

COMMIT;

     OR v_routine.schedule->>'end' IS NULL
     OR (v_routine.schedule->>'end') !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]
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
    person_id,activity_kind,routine_id,effective_tick,local_day_index,local_weekday,local_minute,
    source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_activity_kind,p_routine_id,p_effective_tick,p_local_day_index,p_local_weekday,
    p_local_minute,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING activity_id INTO v_activity_id;
  RETURN v_activity_id;
END
$fn$;

REVOKE ALL ON sw_people.person_activity_event FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) FROM PUBLIC;
GRANT SELECT ON sw_people.person_activity_event TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_activity_event IS
  'BP03 append-only sourced NPC activity outcomes. A wake-up outcome references the active BP03 sleep routine and is dispatched through BP35; routine plans alone are not completed activities.';
COMMENT ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) IS
  'Records a BP35-dispatched BP03 wake-up outcome for a non-player living person only after the referenced active sleep routine weekday and scheduled end have been validated by the trusted BP37-aware owner handler.';

COMMIT;
 THEN
    RAISE EXCEPTION 'sleep-cycle activity requires a valid BP37 simulation-local sleep schedule';
  END IF;
  v_start_minute:=extract(hour FROM (v_routine.schedule->>'start')::time)::integer*60
                  +extract(minute FROM (v_routine.schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (v_routine.schedule->>'end')::time)::integer*60
                +extract(minute FROM (v_routine.schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute OR NOT (v_routine.schedule->'days' ? p_local_weekday) THEN
    RAISE EXCEPTION 'sleep-cycle activity requires a valid scheduled weekday and start/end interval';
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
    person_id,activity_kind,routine_id,effective_tick,local_day_index,local_weekday,local_minute,
    source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_activity_kind,p_routine_id,p_effective_tick,p_local_day_index,p_local_weekday,
    p_local_minute,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING activity_id INTO v_activity_id;
  RETURN v_activity_id;
END
$fn$;

REVOKE ALL ON sw_people.person_activity_event FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) FROM PUBLIC;
GRANT SELECT ON sw_people.person_activity_event TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_activity_event IS
  'BP03 append-only sourced NPC activity outcomes. A wake-up outcome references the active BP03 sleep routine and is dispatched through BP35; routine plans alone are not completed activities.';
COMMENT ON FUNCTION sw_people.record_person_activity(
  integer,text,bigint,bigint,bigint,text,integer,text,text,text
) IS
  'Records a BP35-dispatched BP03 wake-up outcome for a non-player living person only after the referenced active sleep routine weekday and scheduled end have been validated by the trusted BP37-aware owner handler.';

COMMIT;
