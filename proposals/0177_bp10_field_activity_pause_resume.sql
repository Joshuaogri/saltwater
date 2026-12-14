-- BP10 pause/resume lifecycle for active field activities.
-- Pausing preserves the prior phase; it does not end a deployment or task.
-- Proposal only: not applied to Neon; acceptance tests remain deferred.
BEGIN;

-- Replace only the original status and terminal chronology checks.
DO $bp10$
DECLARE r record;
BEGIN
 FOR r IN
  SELECT conname,pg_get_constraintdef(oid) AS definition
  FROM pg_constraint
  WHERE conrelid='sw_police.field_activity'::regclass
    AND contype='c'
 LOOP
  IF (r.definition LIKE '%status = ANY%' AND r.definition NOT LIKE '%arrived_tick%')
     OR (r.definition LIKE '%arrived_tick IS NULL%' AND r.definition LIKE '%completed_tick IS NULL%') THEN
   EXECUTE format('ALTER TABLE sw_police.field_activity DROP CONSTRAINT %I',r.conname);
  END IF;
 END LOOP;
END
$bp10$;

DROP INDEX IF EXISTS sw_police.field_activity_one_open_per_deployment;
CREATE UNIQUE INDEX field_activity_one_open_per_deployment
 ON sw_police.field_activity(deployment_id)
 WHERE status IN ('en_route','on_scene','paused');

ALTER TABLE sw_police.field_activity
 ADD CONSTRAINT field_activity_status_check
 CHECK(status IN ('en_route','on_scene','paused','completed','cancelled','handed_over','unable')),
 ADD CONSTRAINT field_activity_chronology_check
 CHECK(
  (status='en_route' AND arrived_tick IS NULL AND completed_tick IS NULL)
  OR (status='on_scene' AND arrived_tick IS NOT NULL AND completed_tick IS NULL)
  OR (status='paused' AND completed_tick IS NULL)
  OR (status IN ('completed','cancelled','handed_over','unable')
      AND completed_tick IS NOT NULL)
 );

CREATE TABLE sw_police.field_activity_pause (
 pause_id uuid PRIMARY KEY,
 field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
 prior_status text NOT NULL CHECK(prior_status IN ('en_route','on_scene')),
 pause_state text NOT NULL CHECK(pause_state IN ('paused','resumed')),
 paused_tick bigint NOT NULL CHECK(paused_tick>=0),
 resumed_tick bigint,
 paused_by_actor_ref text NOT NULL CHECK(paused_by_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
 resumed_by_actor_ref text CHECK(resumed_by_actor_ref IS NULL OR resumed_by_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
 pause_reason text NOT NULL CHECK(length(btrim(pause_reason)) BETWEEN 3 AND 1000),
 resume_reason text,
 pause_source_ref text NOT NULL CHECK(length(btrim(pause_source_ref)) BETWEEN 1 AND 200),
 resume_source_ref text,
 pause_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 resume_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
 pause_idempotency_key text NOT NULL UNIQUE,
 resume_idempotency_key text UNIQUE,
 CHECK((pause_state='paused' AND resumed_tick IS NULL AND resume_event_id IS NULL)
    OR (pause_state='resumed' AND resumed_tick IS NOT NULL AND resume_event_id IS NOT NULL)),
 CHECK(resumed_tick IS NULL OR resumed_tick>=paused_tick)
);
CREATE UNIQUE INDEX field_activity_one_open_pause
 ON sw_police.field_activity_pause(field_activity_id)
 WHERE pause_state='paused';

CREATE TABLE sw_police.field_activity_pause_event (
 pause_event_row_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 pause_id uuid NOT NULL REFERENCES sw_police.field_activity_pause(pause_id),
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 event_kind text NOT NULL CHECK(event_kind IN ('paused','resumed')),
 prior_state text,
 resulting_state text NOT NULL,
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL
);
CREATE TRIGGER field_activity_pause_event_immutable
 BEFORE UPDATE OR DELETE ON sw_police.field_activity_pause_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_PAUSED','Active field activity paused with preserved prior phase'),
 ('FIELD_ACTIVITY_RESUMED','Paused field activity resumed into its preserved prior phase')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.pause_field_activity(
 p_pause_id uuid,p_field_activity_id uuid,p_actor_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(pause_id uuid,pause_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_activity sw_police.field_activity%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_existing sw_police.field_activity_pause%ROWTYPE;
 v_event_id bigint;
 v_crew_count integer;
 v_actor_assigned boolean;
BEGIN
 IF p_pause_id IS NULL OR p_field_activity_id IS NULL
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid field activity pause request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD:PAUSE:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.field_activity_pause
 WHERE pause_idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.pause_id<>p_pause_id OR v_existing.field_activity_id<>p_field_activity_id
  OR v_existing.paused_by_actor_ref<>p_actor_ref OR v_existing.pause_reason<>p_reason
  OR v_existing.pause_source_ref<>p_source_ref
  OR v_existing.paused_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'pause idempotency key conflicts with prior request';
  END IF;
  RETURN QUERY SELECT v_existing.pause_id,v_existing.pause_state,v_existing.pause_event_id;
  RETURN;
 END IF;
 SELECT * INTO v_activity FROM sw_police.field_activity
 WHERE field_activity_id=p_field_activity_id FOR UPDATE;
 IF NOT FOUND OR v_activity.status NOT IN ('en_route','on_scene') THEN
  RAISE EXCEPTION 'only an active, unpaused field activity can be paused';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
  RAISE EXCEPTION 'pause requires running player-present simulation';
 END IF;
 IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick
 OR (v_activity.arrived_tick IS NOT NULL AND p_effective_tick<v_activity.arrived_tick) THEN
  RAISE EXCEPTION 'pause time violates committed clock or activity chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'pause requires linked BP08 deployment to remain active';
 END IF;
 SELECT count(*)::integer,
        coalesce(bool_or(p.person_id=substring(p_actor_ref from 16)::integer),false)
 INTO v_crew_count,v_actor_assigned
 FROM sw_police.unit_deployment_member dm
 JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
 JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
 WHERE dm.deployment_id=v_activity.deployment_id
 AND dm.assigned_tick<=p_effective_tick
 AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
 AND m.effective_from_tick<=p_effective_tick
 AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
 AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
 AND p.service_state IN ('active','probationary');
 IF v_crew_count<(SELECT minimum_crew_size FROM sw_police.unit_profile WHERE unit_id=v_deployment.unit_id)
 OR NOT v_actor_assigned THEN
  RAISE EXCEPTION 'pausing officer or deployment crew is no longer eligible';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'FIELD_ACTIVITY_PAUSED','police','bp10:field-activity:pause',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_field_activity_id,'police_operational',5
 );
 INSERT INTO sw_police.field_activity_pause(
  pause_id,field_activity_id,prior_status,pause_state,paused_tick,paused_by_actor_ref,
  pause_reason,pause_source_ref,pause_event_id,pause_idempotency_key
 ) VALUES (
  p_pause_id,p_field_activity_id,v_activity.status,'paused',p_effective_tick,p_actor_ref,
  p_reason,p_source_ref,v_event_id,p_idempotency_key
 );
 UPDATE sw_police.field_activity SET status='paused'
 WHERE field_activity_id=p_field_activity_id;
 INSERT INTO sw_police.field_activity_pause_event(
  pause_id,source_event_id,event_kind,prior_state,resulting_state,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_pause_id,v_event_id,'paused',v_activity.status,'paused',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_pause_id,'paused'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.resume_field_activity(
 p_pause_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(pause_id uuid,pause_state text,event_id bigint,field_activity_status text)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_pause sw_police.field_activity_pause%ROWTYPE;
 v_activity sw_police.field_activity%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_crew_count integer;
 v_actor_assigned boolean;
BEGIN
 IF p_pause_id IS NULL
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid field activity resume request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD:RESUME:'||p_idempotency_key,0));
 SELECT * INTO v_pause FROM sw_police.field_activity_pause
 WHERE pause_id=p_pause_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'field activity pause record not found'; END IF;
 IF v_pause.pause_state='resumed' THEN
  IF v_pause.resume_idempotency_key=p_idempotency_key
  AND v_pause.resumed_tick=p_effective_tick
  AND v_pause.resumed_by_actor_ref=p_actor_ref
  AND v_pause.resume_reason=p_reason AND v_pause.resume_source_ref=p_source_ref THEN
   RETURN QUERY SELECT v_pause.pause_id,v_pause.pause_state,v_pause.resume_event_id,
    (SELECT status FROM sw_police.field_activity WHERE field_activity_id=v_pause.field_activity_id);
   RETURN;
  END IF;
  RAISE EXCEPTION 'pause has already been resolved';
 END IF;
 SELECT * INTO v_activity FROM sw_police.field_activity
 WHERE field_activity_id=v_pause.field_activity_id FOR UPDATE;
 IF v_activity.status<>'paused' THEN
  RAISE EXCEPTION 'field activity is not currently paused';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
  RAISE EXCEPTION 'resume requires running player-present simulation';
 END IF;
 IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_pause.paused_tick THEN
  RAISE EXCEPTION 'resume time precedes committed clock or pause';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'resume requires linked BP08 deployment to remain active';
 END IF;
 SELECT count(*)::integer,
        coalesce(bool_or(p.person_id=substring(p_actor_ref from 16)::integer),false)
 INTO v_crew_count,v_actor_assigned
 FROM sw_police.unit_deployment_member dm
 JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
 JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
 WHERE dm.deployment_id=v_activity.deployment_id
 AND dm.assigned_tick<=p_effective_tick
 AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
 AND m.effective_from_tick<=p_effective_tick
 AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
 AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
 AND p.service_state IN ('active','probationary');
 IF v_crew_count<(SELECT minimum_crew_size FROM sw_police.unit_profile WHERE unit_id=v_deployment.unit_id)
 OR NOT v_actor_assigned THEN
  RAISE EXCEPTION 'resuming officer or deployment crew is no longer eligible';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'FIELD_ACTIVITY_RESUMED','police','bp10:field-activity:resume',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_pause_id,'police_operational',5
 );
 UPDATE sw_police.field_activity_pause
 SET pause_state='resumed',resumed_tick=p_effective_tick,resumed_by_actor_ref=p_actor_ref,
     resume_reason=p_reason,resume_source_ref=p_source_ref,resume_event_id=v_event_id,
     resume_idempotency_key=p_idempotency_key
 WHERE pause_id=p_pause_id;
 UPDATE sw_police.field_activity SET status=v_pause.prior_status
 WHERE field_activity_id=v_activity.field_activity_id;
 INSERT INTO sw_police.field_activity_pause_event(
  pause_id,source_event_id,event_kind,prior_state,resulting_state,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_pause_id,v_event_id,'resumed','paused',v_pause.prior_status,p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_pause_id,'resumed'::text,v_event_id,v_pause.prior_status;
END
$bp10$;

DROP FUNCTION sw_police.current_field_activities(integer);
CREATE FUNCTION sw_police.current_field_activities(p_limit integer DEFAULT 50)
RETURNS TABLE(
  field_activity_id uuid, deployment_id uuid, unit_id text,
  activity_type text, status text, started_tick bigint, arrived_tick bigint,
  start_location_ref text, arrival_location_ref text, actor_ref text, authority_ref text,
  paused_tick bigint
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
  SELECT fa.field_activity_id, fa.deployment_id, d.unit_id, fa.activity_type,
         fa.status, fa.started_tick, fa.arrived_tick, fa.start_location_ref,
         fa.arrival_location_ref, fa.actor_ref, fa.authority_ref, pause.paused_tick
  FROM sw_police.field_activity AS fa
  JOIN sw_police.unit_deployment AS d USING(deployment_id)
  LEFT JOIN LATERAL (
    SELECT p.paused_tick FROM sw_police.field_activity_pause p
    WHERE p.field_activity_id=fa.field_activity_id AND p.pause_state='paused'
    ORDER BY p.paused_tick DESC,p.pause_id DESC LIMIT 1
  ) pause ON true
  WHERE fa.status IN ('en_route','on_scene','paused')
  ORDER BY fa.started_tick,fa.field_activity_id
  LIMIT CASE WHEN p_limit BETWEEN 1 AND 100 THEN p_limit ELSE 50 END;
$bp10$;
REVOKE ALL ON FUNCTION sw_police.current_field_activities(integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.current_field_activities(integer)
  TO sw_game_readonly,sw_game_command;

REVOKE ALL ON TABLE sw_police.field_activity_pause,sw_police.field_activity_pause_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.pause_field_activity(uuid,uuid,text,text,text,text,bigint),
 sw_police.resume_field_activity(uuid,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.pause_field_activity(uuid,uuid,text,text,text,text,bigint),
 sw_police.resume_field_activity(uuid,text,text,text,text,bigint)
 TO sw_game_command;

COMMIT;
