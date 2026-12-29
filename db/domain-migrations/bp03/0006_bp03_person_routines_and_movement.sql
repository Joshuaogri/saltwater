-- BP03-owned effective-dated person routine references and sourced movement history.
-- BP37 owns time/scheduling policy; BP02 owns location identity; BP35 owns event execution.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_people.population_state') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regprocedure('sw_geo.resolve_bp02_location(text)') IS NULL
     OR NOT has_function_privilege('sw_people_owner','sw_geo.resolve_bp02_location(text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP03 routine/movement migration requires canonical people, runtime, event and BP02 resolver interfaces';
  END IF;
  IF to_regclass('sw_people.person_routine') IS NOT NULL
     OR to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    RAISE EXCEPTION 'BP03 routine/movement relations already exist; reconcile rather than duplicate';
  END IF;
END
$preflight$;

SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES
  ('PERSON_ROUTINE_RECORDED','A sourced, effective-dated routine reference was recorded for a canonical person'),
  ('PERSON_MOVEMENT_RECORDED','A sourced person movement estimate or observation was recorded')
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

SET LOCAL ROLE sw_people_owner;

CREATE TABLE sw_people.person_routine (
  routine_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  routine_kind text NOT NULL CHECK (routine_kind ~ '^[a-z][a-z0-9_.-]{1,63}$'),
  location_ref text NOT NULL CHECK (length(btrim(location_ref)) BETWEEN 1 AND 200),
  location_spatial_id integer NOT NULL CHECK (location_spatial_id > 0),
  schedule jsonb NOT NULL CHECK (jsonb_typeof(schedule)='object'),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  end_tick bigint CHECK (end_tick IS NULL OR end_tick>effective_tick),
  supersedes_routine_id bigint REFERENCES sw_people.person_routine(routine_id) ON DELETE RESTRICT,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (schedule ? 'timezone' AND schedule->>'timezone'='simulation'),
  CHECK (schedule ? 'days' AND jsonb_typeof(schedule->'days')='array'),
  CHECK (schedule ? 'start' AND schedule->>'start' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]
  CHECK (supersedes_routine_id IS NULL OR supersedes_routine_id<>routine_id)
);
CREATE INDEX person_routine_person_effective_idx
  ON sw_people.person_routine(person_id,effective_tick DESC,routine_id DESC);
CREATE INDEX person_routine_supersedes_idx
  ON sw_people.person_routine(supersedes_routine_id)
  WHERE supersedes_routine_id IS NOT NULL;

CREATE VIEW sw_people.person_routine_current AS
SELECT r.routine_id,r.person_id,r.routine_kind,r.location_ref,r.location_spatial_id,
       r.schedule,r.effective_tick,r.end_tick,r.supersedes_routine_id,
       r.source_ref,r.actor_ref,r.reason,r.event_id
FROM sw_people.person_routine r
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1
  AND r.effective_tick<=s.world_tick
  AND (r.end_tick IS NULL OR r.end_tick>s.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_routine successor
    WHERE successor.supersedes_routine_id=r.routine_id
      AND successor.effective_tick<=s.world_tick
  );

CREATE TABLE sw_people.person_movement_event (
  movement_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  from_location_ref text NOT NULL CHECK (length(btrim(from_location_ref)) BETWEEN 1 AND 200),
  from_spatial_id integer NOT NULL CHECK (from_spatial_id>0),
  to_location_ref text NOT NULL CHECK (length(btrim(to_location_ref)) BETWEEN 1 AND 200),
  to_spatial_id integer NOT NULL CHECK (to_spatial_id>0),
  movement_kind text NOT NULL CHECK (movement_kind IN ('estimated','observed')),
  mode text NOT NULL CHECK (mode IN ('walking','cycling','driving','public_transport','ferry','unknown')),
  confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (from_location_ref<>to_location_ref),
  CHECK (from_spatial_id<>to_spatial_id),
  CHECK (movement_kind<>'observed' OR confidence>=0.900)
);
CREATE INDEX person_movement_person_tick_idx
  ON sw_people.person_movement_event(person_id,effective_tick,movement_id);

CREATE VIEW sw_people.person_movement_summary AS
SELECT person_id,count(*)::bigint AS movement_event_count,
       max(effective_tick)::bigint AS latest_movement_tick
FROM sw_people.person_movement_event
GROUP BY person_id;

CREATE FUNCTION sw_people.reject_person_routine_movement_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 routine and movement history is append-only; record a successor instead'
    USING ERRCODE='55000';
END
$guard$;

CREATE TRIGGER person_routine_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_routine
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_routine_no_truncate
BEFORE TRUNCATE ON sw_people.person_routine
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_truncate
BEFORE TRUNCATE ON sw_people.person_movement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();

CREATE FUNCTION sw_people.record_person_routine(
  p_person_id integer,
  p_routine_kind text,
  p_location_ref text,
  p_schedule jsonb,
  p_effective_tick bigint,
  p_end_tick bigint,
  p_supersedes_routine_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_location_spatial_id integer;
  v_start_minute integer;
  v_end_minute integer;
  v_day_count integer;
  v_unique_day_count integer;
  v_existing sw_people.person_routine%ROWTYPE;
  v_superseded sw_people.person_routine%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_routine_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_routine_kind IS NULL OR p_routine_kind !~ '^[a-z][a-z0-9_.-]{1,63}$'
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_schedule IS NULL OR jsonb_typeof(p_schedule)<>'object'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR (p_end_tick IS NOT NULL AND p_end_tick<=p_effective_tick)
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, routine, BP02 location, schedule and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;
  IF p_schedule->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(p_schedule->'days') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'routine schedule requires a weekday array and simulation timezone'
      USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(p_schedule->'days')<1
     OR p_schedule->>'start' IS NULL
     OR p_schedule->>'end' IS NULL
     OR p_schedule->>'start' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id,v_existing.actor_ref,v_existing.reason)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id,p_actor_ref,p_reason) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick,v_existing.actor_ref,v_existing.reason)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick,p_actor_ref,p_reason) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;
),
  CHECK (schedule ? 'end' AND schedule->>'end' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]
  CHECK (supersedes_routine_id IS NULL OR supersedes_routine_id<>routine_id)
);
CREATE INDEX person_routine_person_effective_idx
  ON sw_people.person_routine(person_id,effective_tick DESC,routine_id DESC);
CREATE INDEX person_routine_supersedes_idx
  ON sw_people.person_routine(supersedes_routine_id)
  WHERE supersedes_routine_id IS NOT NULL;

CREATE VIEW sw_people.person_routine_current AS
SELECT r.routine_id,r.person_id,r.routine_kind,r.location_ref,r.location_spatial_id,
       r.schedule,r.effective_tick,r.end_tick,r.supersedes_routine_id,
       r.source_ref,r.actor_ref,r.reason,r.event_id
FROM sw_people.person_routine r
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1
  AND r.effective_tick<=s.world_tick
  AND (r.end_tick IS NULL OR r.end_tick>s.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_routine successor
    WHERE successor.supersedes_routine_id=r.routine_id
      AND successor.effective_tick<=s.world_tick
  );

CREATE TABLE sw_people.person_movement_event (
  movement_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  from_location_ref text NOT NULL CHECK (length(btrim(from_location_ref)) BETWEEN 1 AND 200),
  from_spatial_id integer NOT NULL CHECK (from_spatial_id>0),
  to_location_ref text NOT NULL CHECK (length(btrim(to_location_ref)) BETWEEN 1 AND 200),
  to_spatial_id integer NOT NULL CHECK (to_spatial_id>0),
  movement_kind text NOT NULL CHECK (movement_kind IN ('estimated','observed')),
  mode text NOT NULL CHECK (mode IN ('walking','cycling','driving','public_transport','ferry','unknown')),
  confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (from_location_ref<>to_location_ref),
  CHECK (from_spatial_id<>to_spatial_id),
  CHECK (movement_kind<>'observed' OR confidence>=0.900)
);
CREATE INDEX person_movement_person_tick_idx
  ON sw_people.person_movement_event(person_id,effective_tick,movement_id);

CREATE VIEW sw_people.person_movement_summary AS
SELECT person_id,count(*)::bigint AS movement_event_count,
       max(effective_tick)::bigint AS latest_movement_tick
FROM sw_people.person_movement_event
GROUP BY person_id;

CREATE FUNCTION sw_people.reject_person_routine_movement_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 routine and movement history is append-only; record a successor instead'
    USING ERRCODE='55000';
END
$guard$;

CREATE TRIGGER person_routine_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_routine
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_routine_no_truncate
BEFORE TRUNCATE ON sw_people.person_routine
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_truncate
BEFORE TRUNCATE ON sw_people.person_movement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();

CREATE FUNCTION sw_people.record_person_routine(
  p_person_id integer,
  p_routine_kind text,
  p_location_ref text,
  p_schedule jsonb,
  p_effective_tick bigint,
  p_end_tick bigint,
  p_supersedes_routine_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_location_spatial_id integer;
  v_start_minute integer;
  v_end_minute integer;
  v_day_count integer;
  v_unique_day_count integer;
  v_existing sw_people.person_routine%ROWTYPE;
  v_superseded sw_people.person_routine%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_routine_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_routine_kind IS NULL OR p_routine_kind !~ '^[a-z][a-z0-9_.-]{1,63}$'
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_schedule IS NULL OR jsonb_typeof(p_schedule)<>'object'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR (p_end_tick IS NOT NULL AND p_end_tick<=p_effective_tick)
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, routine, BP02 location, schedule and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;
  IF p_schedule->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(p_schedule->'days') IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_schedule->'days')<1
     OR p_schedule->>'start' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_schedule->>'end' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RAISE EXCEPTION 'routine schedule requires unique weekdays, HH:MM start/end and simulation timezone'
      USING ERRCODE='22023';
  END IF;
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;
),
  CHECK (supersedes_routine_id IS NULL OR supersedes_routine_id<>routine_id)
);
CREATE INDEX person_routine_person_effective_idx
  ON sw_people.person_routine(person_id,effective_tick DESC,routine_id DESC);
CREATE INDEX person_routine_supersedes_idx
  ON sw_people.person_routine(supersedes_routine_id)
  WHERE supersedes_routine_id IS NOT NULL;

CREATE VIEW sw_people.person_routine_current AS
SELECT r.routine_id,r.person_id,r.routine_kind,r.location_ref,r.location_spatial_id,
       r.schedule,r.effective_tick,r.end_tick,r.supersedes_routine_id,
       r.source_ref,r.actor_ref,r.reason,r.event_id
FROM sw_people.person_routine r
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1
  AND r.effective_tick<=s.world_tick
  AND (r.end_tick IS NULL OR r.end_tick>s.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_routine successor
    WHERE successor.supersedes_routine_id=r.routine_id
      AND successor.effective_tick<=s.world_tick
  );

CREATE TABLE sw_people.person_movement_event (
  movement_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  from_location_ref text NOT NULL CHECK (length(btrim(from_location_ref)) BETWEEN 1 AND 200),
  from_spatial_id integer NOT NULL CHECK (from_spatial_id>0),
  to_location_ref text NOT NULL CHECK (length(btrim(to_location_ref)) BETWEEN 1 AND 200),
  to_spatial_id integer NOT NULL CHECK (to_spatial_id>0),
  movement_kind text NOT NULL CHECK (movement_kind IN ('estimated','observed')),
  mode text NOT NULL CHECK (mode IN ('walking','cycling','driving','public_transport','ferry','unknown')),
  confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (from_location_ref<>to_location_ref),
  CHECK (from_spatial_id<>to_spatial_id),
  CHECK (movement_kind<>'observed' OR confidence>=0.900)
);
CREATE INDEX person_movement_person_tick_idx
  ON sw_people.person_movement_event(person_id,effective_tick,movement_id);

CREATE VIEW sw_people.person_movement_summary AS
SELECT person_id,count(*)::bigint AS movement_event_count,
       max(effective_tick)::bigint AS latest_movement_tick
FROM sw_people.person_movement_event
GROUP BY person_id;

CREATE FUNCTION sw_people.reject_person_routine_movement_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 routine and movement history is append-only; record a successor instead'
    USING ERRCODE='55000';
END
$guard$;

CREATE TRIGGER person_routine_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_routine
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_routine_no_truncate
BEFORE TRUNCATE ON sw_people.person_routine
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_truncate
BEFORE TRUNCATE ON sw_people.person_movement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();

CREATE FUNCTION sw_people.record_person_routine(
  p_person_id integer,
  p_routine_kind text,
  p_location_ref text,
  p_schedule jsonb,
  p_effective_tick bigint,
  p_end_tick bigint,
  p_supersedes_routine_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_location_spatial_id integer;
  v_start_minute integer;
  v_end_minute integer;
  v_day_count integer;
  v_unique_day_count integer;
  v_existing sw_people.person_routine%ROWTYPE;
  v_superseded sw_people.person_routine%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_routine_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_routine_kind IS NULL OR p_routine_kind !~ '^[a-z][a-z0-9_.-]{1,63}$'
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_schedule IS NULL OR jsonb_typeof(p_schedule)<>'object'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR (p_end_tick IS NOT NULL AND p_end_tick<=p_effective_tick)
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, routine, BP02 location, schedule and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;
  IF p_schedule->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(p_schedule->'days') IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_schedule->'days')<1
     OR p_schedule->>'start' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_schedule->>'end' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RAISE EXCEPTION 'routine schedule requires unique weekdays, HH:MM start/end and simulation timezone'
      USING ERRCODE='22023';
  END IF;
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;

     OR p_schedule->>'end' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;
),
  CHECK (schedule ? 'end' AND schedule->>'end' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]
  CHECK (supersedes_routine_id IS NULL OR supersedes_routine_id<>routine_id)
);
CREATE INDEX person_routine_person_effective_idx
  ON sw_people.person_routine(person_id,effective_tick DESC,routine_id DESC);
CREATE INDEX person_routine_supersedes_idx
  ON sw_people.person_routine(supersedes_routine_id)
  WHERE supersedes_routine_id IS NOT NULL;

CREATE VIEW sw_people.person_routine_current AS
SELECT r.routine_id,r.person_id,r.routine_kind,r.location_ref,r.location_spatial_id,
       r.schedule,r.effective_tick,r.end_tick,r.supersedes_routine_id,
       r.source_ref,r.actor_ref,r.reason,r.event_id
FROM sw_people.person_routine r
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1
  AND r.effective_tick<=s.world_tick
  AND (r.end_tick IS NULL OR r.end_tick>s.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_routine successor
    WHERE successor.supersedes_routine_id=r.routine_id
      AND successor.effective_tick<=s.world_tick
  );

CREATE TABLE sw_people.person_movement_event (
  movement_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  from_location_ref text NOT NULL CHECK (length(btrim(from_location_ref)) BETWEEN 1 AND 200),
  from_spatial_id integer NOT NULL CHECK (from_spatial_id>0),
  to_location_ref text NOT NULL CHECK (length(btrim(to_location_ref)) BETWEEN 1 AND 200),
  to_spatial_id integer NOT NULL CHECK (to_spatial_id>0),
  movement_kind text NOT NULL CHECK (movement_kind IN ('estimated','observed')),
  mode text NOT NULL CHECK (mode IN ('walking','cycling','driving','public_transport','ferry','unknown')),
  confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (from_location_ref<>to_location_ref),
  CHECK (from_spatial_id<>to_spatial_id),
  CHECK (movement_kind<>'observed' OR confidence>=0.900)
);
CREATE INDEX person_movement_person_tick_idx
  ON sw_people.person_movement_event(person_id,effective_tick,movement_id);

CREATE VIEW sw_people.person_movement_summary AS
SELECT person_id,count(*)::bigint AS movement_event_count,
       max(effective_tick)::bigint AS latest_movement_tick
FROM sw_people.person_movement_event
GROUP BY person_id;

CREATE FUNCTION sw_people.reject_person_routine_movement_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 routine and movement history is append-only; record a successor instead'
    USING ERRCODE='55000';
END
$guard$;

CREATE TRIGGER person_routine_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_routine
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_routine_no_truncate
BEFORE TRUNCATE ON sw_people.person_routine
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_truncate
BEFORE TRUNCATE ON sw_people.person_movement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();

CREATE FUNCTION sw_people.record_person_routine(
  p_person_id integer,
  p_routine_kind text,
  p_location_ref text,
  p_schedule jsonb,
  p_effective_tick bigint,
  p_end_tick bigint,
  p_supersedes_routine_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_location_spatial_id integer;
  v_start_minute integer;
  v_end_minute integer;
  v_day_count integer;
  v_unique_day_count integer;
  v_existing sw_people.person_routine%ROWTYPE;
  v_superseded sw_people.person_routine%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_routine_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_routine_kind IS NULL OR p_routine_kind !~ '^[a-z][a-z0-9_.-]{1,63}$'
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_schedule IS NULL OR jsonb_typeof(p_schedule)<>'object'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR (p_end_tick IS NOT NULL AND p_end_tick<=p_effective_tick)
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, routine, BP02 location, schedule and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;
  IF p_schedule->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(p_schedule->'days') IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_schedule->'days')<1
     OR p_schedule->>'start' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_schedule->>'end' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RAISE EXCEPTION 'routine schedule requires unique weekdays, HH:MM start/end and simulation timezone'
      USING ERRCODE='22023';
  END IF;
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;
),
  CHECK (supersedes_routine_id IS NULL OR supersedes_routine_id<>routine_id)
);
CREATE INDEX person_routine_person_effective_idx
  ON sw_people.person_routine(person_id,effective_tick DESC,routine_id DESC);
CREATE INDEX person_routine_supersedes_idx
  ON sw_people.person_routine(supersedes_routine_id)
  WHERE supersedes_routine_id IS NOT NULL;

CREATE VIEW sw_people.person_routine_current AS
SELECT r.routine_id,r.person_id,r.routine_kind,r.location_ref,r.location_spatial_id,
       r.schedule,r.effective_tick,r.end_tick,r.supersedes_routine_id,
       r.source_ref,r.actor_ref,r.reason,r.event_id
FROM sw_people.person_routine r
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1
  AND r.effective_tick<=s.world_tick
  AND (r.end_tick IS NULL OR r.end_tick>s.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_routine successor
    WHERE successor.supersedes_routine_id=r.routine_id
      AND successor.effective_tick<=s.world_tick
  );

CREATE TABLE sw_people.person_movement_event (
  movement_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  from_location_ref text NOT NULL CHECK (length(btrim(from_location_ref)) BETWEEN 1 AND 200),
  from_spatial_id integer NOT NULL CHECK (from_spatial_id>0),
  to_location_ref text NOT NULL CHECK (length(btrim(to_location_ref)) BETWEEN 1 AND 200),
  to_spatial_id integer NOT NULL CHECK (to_spatial_id>0),
  movement_kind text NOT NULL CHECK (movement_kind IN ('estimated','observed')),
  mode text NOT NULL CHECK (mode IN ('walking','cycling','driving','public_transport','ferry','unknown')),
  confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (from_location_ref<>to_location_ref),
  CHECK (from_spatial_id<>to_spatial_id),
  CHECK (movement_kind<>'observed' OR confidence>=0.900)
);
CREATE INDEX person_movement_person_tick_idx
  ON sw_people.person_movement_event(person_id,effective_tick,movement_id);

CREATE VIEW sw_people.person_movement_summary AS
SELECT person_id,count(*)::bigint AS movement_event_count,
       max(effective_tick)::bigint AS latest_movement_tick
FROM sw_people.person_movement_event
GROUP BY person_id;

CREATE FUNCTION sw_people.reject_person_routine_movement_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 routine and movement history is append-only; record a successor instead'
    USING ERRCODE='55000';
END
$guard$;

CREATE TRIGGER person_routine_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_routine
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_routine_no_truncate
BEFORE TRUNCATE ON sw_people.person_routine
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_truncate
BEFORE TRUNCATE ON sw_people.person_movement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();

CREATE FUNCTION sw_people.record_person_routine(
  p_person_id integer,
  p_routine_kind text,
  p_location_ref text,
  p_schedule jsonb,
  p_effective_tick bigint,
  p_end_tick bigint,
  p_supersedes_routine_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_location_spatial_id integer;
  v_start_minute integer;
  v_end_minute integer;
  v_day_count integer;
  v_unique_day_count integer;
  v_existing sw_people.person_routine%ROWTYPE;
  v_superseded sw_people.person_routine%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_routine_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_routine_kind IS NULL OR p_routine_kind !~ '^[a-z][a-z0-9_.-]{1,63}$'
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_schedule IS NULL OR jsonb_typeof(p_schedule)<>'object'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR (p_end_tick IS NOT NULL AND p_end_tick<=p_effective_tick)
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, routine, BP02 location, schedule and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;
  IF p_schedule->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(p_schedule->'days') IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_schedule->'days')<1
     OR p_schedule->>'start' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_schedule->>'end' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RAISE EXCEPTION 'routine schedule requires unique weekdays, HH:MM start/end and simulation timezone'
      USING ERRCODE='22023';
  END IF;
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;
 THEN
    RAISE EXCEPTION 'routine schedule requires at least one weekday and valid HH:MM start/end values'
      USING ERRCODE='22023';
  END IF;
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;
),
  CHECK (schedule ? 'end' AND schedule->>'end' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]
  CHECK (supersedes_routine_id IS NULL OR supersedes_routine_id<>routine_id)
);
CREATE INDEX person_routine_person_effective_idx
  ON sw_people.person_routine(person_id,effective_tick DESC,routine_id DESC);
CREATE INDEX person_routine_supersedes_idx
  ON sw_people.person_routine(supersedes_routine_id)
  WHERE supersedes_routine_id IS NOT NULL;

CREATE VIEW sw_people.person_routine_current AS
SELECT r.routine_id,r.person_id,r.routine_kind,r.location_ref,r.location_spatial_id,
       r.schedule,r.effective_tick,r.end_tick,r.supersedes_routine_id,
       r.source_ref,r.actor_ref,r.reason,r.event_id
FROM sw_people.person_routine r
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1
  AND r.effective_tick<=s.world_tick
  AND (r.end_tick IS NULL OR r.end_tick>s.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_routine successor
    WHERE successor.supersedes_routine_id=r.routine_id
      AND successor.effective_tick<=s.world_tick
  );

CREATE TABLE sw_people.person_movement_event (
  movement_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  from_location_ref text NOT NULL CHECK (length(btrim(from_location_ref)) BETWEEN 1 AND 200),
  from_spatial_id integer NOT NULL CHECK (from_spatial_id>0),
  to_location_ref text NOT NULL CHECK (length(btrim(to_location_ref)) BETWEEN 1 AND 200),
  to_spatial_id integer NOT NULL CHECK (to_spatial_id>0),
  movement_kind text NOT NULL CHECK (movement_kind IN ('estimated','observed')),
  mode text NOT NULL CHECK (mode IN ('walking','cycling','driving','public_transport','ferry','unknown')),
  confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (from_location_ref<>to_location_ref),
  CHECK (from_spatial_id<>to_spatial_id),
  CHECK (movement_kind<>'observed' OR confidence>=0.900)
);
CREATE INDEX person_movement_person_tick_idx
  ON sw_people.person_movement_event(person_id,effective_tick,movement_id);

CREATE VIEW sw_people.person_movement_summary AS
SELECT person_id,count(*)::bigint AS movement_event_count,
       max(effective_tick)::bigint AS latest_movement_tick
FROM sw_people.person_movement_event
GROUP BY person_id;

CREATE FUNCTION sw_people.reject_person_routine_movement_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 routine and movement history is append-only; record a successor instead'
    USING ERRCODE='55000';
END
$guard$;

CREATE TRIGGER person_routine_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_routine
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_routine_no_truncate
BEFORE TRUNCATE ON sw_people.person_routine
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_truncate
BEFORE TRUNCATE ON sw_people.person_movement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();

CREATE FUNCTION sw_people.record_person_routine(
  p_person_id integer,
  p_routine_kind text,
  p_location_ref text,
  p_schedule jsonb,
  p_effective_tick bigint,
  p_end_tick bigint,
  p_supersedes_routine_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_location_spatial_id integer;
  v_start_minute integer;
  v_end_minute integer;
  v_day_count integer;
  v_unique_day_count integer;
  v_existing sw_people.person_routine%ROWTYPE;
  v_superseded sw_people.person_routine%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_routine_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_routine_kind IS NULL OR p_routine_kind !~ '^[a-z][a-z0-9_.-]{1,63}$'
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_schedule IS NULL OR jsonb_typeof(p_schedule)<>'object'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR (p_end_tick IS NOT NULL AND p_end_tick<=p_effective_tick)
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, routine, BP02 location, schedule and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;
  IF p_schedule->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(p_schedule->'days') IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_schedule->'days')<1
     OR p_schedule->>'start' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_schedule->>'end' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RAISE EXCEPTION 'routine schedule requires unique weekdays, HH:MM start/end and simulation timezone'
      USING ERRCODE='22023';
  END IF;
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;
),
  CHECK (supersedes_routine_id IS NULL OR supersedes_routine_id<>routine_id)
);
CREATE INDEX person_routine_person_effective_idx
  ON sw_people.person_routine(person_id,effective_tick DESC,routine_id DESC);
CREATE INDEX person_routine_supersedes_idx
  ON sw_people.person_routine(supersedes_routine_id)
  WHERE supersedes_routine_id IS NOT NULL;

CREATE VIEW sw_people.person_routine_current AS
SELECT r.routine_id,r.person_id,r.routine_kind,r.location_ref,r.location_spatial_id,
       r.schedule,r.effective_tick,r.end_tick,r.supersedes_routine_id,
       r.source_ref,r.actor_ref,r.reason,r.event_id
FROM sw_people.person_routine r
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1
  AND r.effective_tick<=s.world_tick
  AND (r.end_tick IS NULL OR r.end_tick>s.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_routine successor
    WHERE successor.supersedes_routine_id=r.routine_id
      AND successor.effective_tick<=s.world_tick
  );

CREATE TABLE sw_people.person_movement_event (
  movement_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  from_location_ref text NOT NULL CHECK (length(btrim(from_location_ref)) BETWEEN 1 AND 200),
  from_spatial_id integer NOT NULL CHECK (from_spatial_id>0),
  to_location_ref text NOT NULL CHECK (length(btrim(to_location_ref)) BETWEEN 1 AND 200),
  to_spatial_id integer NOT NULL CHECK (to_spatial_id>0),
  movement_kind text NOT NULL CHECK (movement_kind IN ('estimated','observed')),
  mode text NOT NULL CHECK (mode IN ('walking','cycling','driving','public_transport','ferry','unknown')),
  confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (from_location_ref<>to_location_ref),
  CHECK (from_spatial_id<>to_spatial_id),
  CHECK (movement_kind<>'observed' OR confidence>=0.900)
);
CREATE INDEX person_movement_person_tick_idx
  ON sw_people.person_movement_event(person_id,effective_tick,movement_id);

CREATE VIEW sw_people.person_movement_summary AS
SELECT person_id,count(*)::bigint AS movement_event_count,
       max(effective_tick)::bigint AS latest_movement_tick
FROM sw_people.person_movement_event
GROUP BY person_id;

CREATE FUNCTION sw_people.reject_person_routine_movement_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_people
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 routine and movement history is append-only; record a successor instead'
    USING ERRCODE='55000';
END
$guard$;

CREATE TRIGGER person_routine_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_routine
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_routine_no_truncate
BEFORE TRUNCATE ON sw_people.person_routine
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();
CREATE TRIGGER person_movement_no_truncate
BEFORE TRUNCATE ON sw_people.person_movement_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_routine_movement_mutation();

CREATE FUNCTION sw_people.record_person_routine(
  p_person_id integer,
  p_routine_kind text,
  p_location_ref text,
  p_schedule jsonb,
  p_effective_tick bigint,
  p_end_tick bigint,
  p_supersedes_routine_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_location_spatial_id integer;
  v_start_minute integer;
  v_end_minute integer;
  v_day_count integer;
  v_unique_day_count integer;
  v_existing sw_people.person_routine%ROWTYPE;
  v_superseded sw_people.person_routine%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_routine_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_routine_kind IS NULL OR p_routine_kind !~ '^[a-z][a-z0-9_.-]{1,63}$'
     OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
     OR p_schedule IS NULL OR jsonb_typeof(p_schedule)<>'object'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR (p_end_tick IS NOT NULL AND p_end_tick<=p_effective_tick)
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, routine, BP02 location, schedule and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;
  IF p_schedule->>'timezone' IS DISTINCT FROM 'simulation'
     OR jsonb_typeof(p_schedule->'days') IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_schedule->'days')<1
     OR p_schedule->>'start' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_schedule->>'end' !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RAISE EXCEPTION 'routine schedule requires unique weekdays, HH:MM start/end and simulation timezone'
      USING ERRCODE='22023';
  END IF;
  SELECT count(*),count(DISTINCT value)
    INTO v_day_count,v_unique_day_count
  FROM jsonb_array_elements_text(p_schedule->'days') AS d(value);
  IF v_day_count<>v_unique_day_count
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(p_schedule->'days') AS d(value)
       WHERE value NOT IN ('mon','tue','wed','thu','fri','sat','sun')
     ) THEN
    RAISE EXCEPTION 'routine schedule weekdays must be unique canonical three-letter day codes'
      USING ERRCODE='22023';
  END IF;
  v_start_minute:=extract(hour FROM (p_schedule->>'start')::time)::integer*60
                  +extract(minute FROM (p_schedule->>'start')::time)::integer;
  v_end_minute:=extract(hour FROM (p_schedule->>'end')::time)::integer*60
                +extract(minute FROM (p_schedule->>'end')::time)::integer;
  IF v_start_minute>=v_end_minute THEN
    RAISE EXCEPTION 'routine schedule must end later on the same simulation day'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ROUTINE:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person routines can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'routine effective tick cannot precede the canonical world tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'routine requires a living canonical person';
  END IF;
  v_location_spatial_id:=sw_geo.resolve_bp02_location(p_location_ref);
  IF v_location_spatial_id IS NULL THEN
    RAISE EXCEPTION 'routine location does not resolve through BP02';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_routine WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.routine_kind,v_existing.location_ref,
           v_existing.location_spatial_id,v_existing.schedule,v_existing.effective_tick,
           v_existing.end_tick,v_existing.supersedes_routine_id)
       IS DISTINCT FROM
       ROW(p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,
           p_effective_tick,p_end_tick,p_supersedes_routine_id) THEN
      RAISE EXCEPTION 'routine source_ref already exists with different content';
    END IF;
    RETURN v_existing.routine_id;
  END IF;

  IF p_supersedes_routine_id IS NOT NULL THEN
    SELECT * INTO v_superseded FROM sw_people.person_routine
    WHERE routine_id=p_supersedes_routine_id AND person_id=p_person_id
      AND effective_tick<=p_effective_tick
      AND (end_tick IS NULL OR end_tick>p_effective_tick)
    FOR UPDATE;
    IF NOT FOUND OR EXISTS (
      SELECT 1 FROM sw_people.person_routine successor
      WHERE successor.supersedes_routine_id=p_supersedes_routine_id
        AND successor.effective_tick<=p_effective_tick
    ) THEN
      RAISE EXCEPTION 'routine successor must reference a current prior routine for the same person';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_people.person_routine r
    WHERE r.person_id=p_person_id
      AND r.effective_tick<=p_effective_tick
      AND (r.end_tick IS NULL OR r.end_tick>p_effective_tick)
      AND r.routine_id IS DISTINCT FROM p_supersedes_routine_id
      AND r.location_ref<>p_location_ref
      AND NOT EXISTS (
        SELECT 1 FROM sw_people.person_routine successor
        WHERE successor.supersedes_routine_id=r.routine_id
          AND successor.effective_tick<=p_effective_tick
      )
      AND v_start_minute < (
        extract(hour FROM (r.schedule->>'end')::time)::integer*60
        +extract(minute FROM (r.schedule->>'end')::time)::integer
      )
      AND (
        extract(hour FROM (r.schedule->>'start')::time)::integer*60
        +extract(minute FROM (r.schedule->>'start')::time)::integer
      ) < v_end_minute
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(r.schedule->'days') AS old_day(value)
        JOIN jsonb_array_elements_text(p_schedule->'days') AS new_day(value)
          ON old_day.value=new_day.value
      )
  ) THEN
    RAISE EXCEPTION 'routine overlaps a different BP02 location on the same simulation weekdays';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_ROUTINE_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 routine event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('routine_kind',p_routine_kind,'location_ref',p_location_ref,
      'schedule',p_schedule,'effective_tick',p_effective_tick,'end_tick',p_end_tick,
      'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:routine:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_routine(
    person_id,routine_kind,location_ref,location_spatial_id,schedule,effective_tick,
    end_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_routine_kind,p_location_ref,v_location_spatial_id,p_schedule,p_effective_tick,
    p_end_tick,p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING routine_id INTO v_routine_id;
  RETURN v_routine_id;
END
$fn$;

CREATE FUNCTION sw_people.record_person_movement(
  p_person_id integer,
  p_from_location_ref text,
  p_to_location_ref text,
  p_movement_kind text,
  p_mode text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_tick bigint;
  v_state smallint;
  v_player_present boolean;
  v_bootstrap_open boolean;
  v_life_status smallint;
  v_from_spatial_id integer;
  v_to_spatial_id integer;
  v_latest_tick bigint;
  v_latest_to_ref text;
  v_existing sw_people.person_movement_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_movement_id bigint;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
     OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
     OR p_from_location_ref=p_to_location_ref
     OR p_movement_kind IS NULL OR p_movement_kind NOT IN ('estimated','observed')
     OR p_mode IS NULL OR p_mode NOT IN ('walking','cycling','driving','public_transport','ferry','unknown')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR (p_movement_kind='observed' AND p_confidence<0.900)
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'canonical person, BP02 endpoints, movement certainty, mode, tick and bounded provenance are required'
      USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:MOVEMENT:'||p_person_id,0));
  SELECT state,player_present,bootstrap_open,world_tick
    INTO v_state,v_player_present,v_bootstrap_open,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present OR v_bootstrap_open THEN
    RAISE EXCEPTION 'person movement can be recorded only in a running player-present simulation';
  END IF;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'future person movement cannot be recorded before its canonical tick';
  END IF;
  SELECT life_status INTO v_life_status
  FROM sw_people.population_state WHERE person_id=p_person_id FOR SHARE;
  IF NOT FOUND OR v_life_status<>1 THEN
    RAISE EXCEPTION 'movement requires a living canonical person';
  END IF;
  v_from_spatial_id:=sw_geo.resolve_bp02_location(p_from_location_ref);
  v_to_spatial_id:=sw_geo.resolve_bp02_location(p_to_location_ref);
  IF v_from_spatial_id IS NULL OR v_to_spatial_id IS NULL
     OR v_from_spatial_id=v_to_spatial_id THEN
    RAISE EXCEPTION 'movement endpoints must resolve to two distinct BP02 spatial identities';
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_movement_event WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.from_location_ref,v_existing.from_spatial_id,
           v_existing.to_location_ref,v_existing.to_spatial_id,v_existing.movement_kind,
           v_existing.mode,v_existing.confidence,v_existing.effective_tick)
       IS DISTINCT FROM
       ROW(p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
           p_movement_kind,p_mode,p_confidence,p_effective_tick) THEN
      RAISE EXCEPTION 'movement source_ref already exists with different content';
    END IF;
    RETURN v_existing.movement_id;
  END IF;

  SELECT effective_tick,to_location_ref INTO v_latest_tick,v_latest_to_ref
  FROM sw_people.person_movement_event
  WHERE person_id=p_person_id
  ORDER BY effective_tick DESC,movement_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF p_effective_tick<v_latest_tick THEN
      RAISE EXCEPTION 'person movement chronology cannot move backwards';
    END IF;
    IF p_from_location_ref<>v_latest_to_ref THEN
      RAISE EXCEPTION 'movement origin does not continue from the last recorded destination';
    END IF;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='PERSON_MOVEMENT_RECORDED';
  IF v_event_type IS NULL THEN RAISE EXCEPTION 'BP03 movement event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
      'movement_kind',p_movement_kind,'mode',p_mode,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'actor_ref',p_actor_ref,'reason',p_reason),
    'bp03:movement:'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_people.person_movement_event(
    person_id,from_location_ref,from_spatial_id,to_location_ref,to_spatial_id,
    movement_kind,mode,confidence,effective_tick,source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_from_location_ref,v_from_spatial_id,p_to_location_ref,v_to_spatial_id,
    p_movement_kind,p_mode,p_confidence,p_effective_tick,p_source_ref,p_actor_ref,p_reason,v_event_id
  ) RETURNING movement_id INTO v_movement_id;
  RETURN v_movement_id;
END
$fn$;

REVOKE ALL ON sw_people.person_routine,sw_people.person_movement_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.reject_person_routine_movement_mutation() FROM PUBLIC;

GRANT SELECT ON sw_people.person_routine,sw_people.person_routine_current,
  sw_people.person_movement_event,sw_people.person_movement_summary
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.record_person_routine(
  integer,text,text,jsonb,bigint,bigint,bigint,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(
  integer,text,text,text,text,numeric,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_routine IS
  'BP03 append-only planned routine references. BP33 employment rosters and attendance remain separate; a routine is not proof of attendance.';
COMMENT ON VIEW sw_people.person_routine_current IS
  'BP03 current effective routine projection at the canonical BP37-owned runtime tick.';
COMMENT ON TABLE sw_people.person_movement_event IS
  'BP03 append-only sourced movement estimate/observation between BP02-resolved locations. It does not assert verified presence or advance time.';
COMMENT ON VIEW sw_people.person_movement_summary IS
  'BP03 movement count and latest recorded tick; no route ETA or live traffic inference.';

COMMIT;
