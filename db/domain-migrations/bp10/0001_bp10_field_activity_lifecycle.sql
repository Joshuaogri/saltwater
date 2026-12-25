-- BP10 field-activity lifecycle over canonical BP08 deployments.
-- BP08 remains assignment/deployment authority; BP10 records actual field work.
-- BP12 receives only the incident chronology mirror for a verified arrival.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES
  ('FIELD_ACTIVITY_STARTED','BP10 event: field activity started'),
  ('FIELD_ACTIVITY_ARRIVED','BP10 event: field activity arrived'),
  ('FIELD_ACTIVITY_COMPLETED','BP10 event: field activity completed'),
  ('FIELD_ACTIVITY_ATTENDANCE_RECORDED','BP10 event: field activity attendance recorded'),
  ('FIELD_ACTIVITY_MOVEMENT_CHECKPOINT','BP10 event: field activity movement checkpoint'),
  ('FIELD_ACTIVITY_OBSERVATION_RECORDED','BP10 event: field activity observation recorded'),
  ('FIELD_ACTIVITY_HANDED_OVER','BP10 event: field activity handed over'),
  ('FIELD_ACTIVITY_CANCELLED','BP10 event: field activity cancelled'),
  ('FIELD_ACTIVITY_UNABLE','BP10 event: field activity unable'),
  ('FIELD_ACTIVITY_HANDOVER_OFFERED','BP10 event: field activity handover offered'),
  ('FIELD_ACTIVITY_HANDOVER_DECLINED','BP10 event: field activity handover declined'),
  ('FIELD_ACTIVITY_HANDOVER_WITHDRAWN','BP10 event: field activity handover withdrawn'),
  ('FIELD_ACTIVITY_PAUSED','BP10 event: field activity paused'),
  ('FIELD_ACTIVITY_RESUMED','BP10 event: field activity resumed'),
  ('PATROL_BEAT_REGISTERED','BP10 event: patrol beat registered'),
  ('PATROL_BEAT_RETIRED','BP10 event: patrol beat retired'),
  ('PATROL_COVERAGE_PLAN_CREATED','BP10 event: patrol coverage plan created'),
  ('PATROL_COVERAGE_PLAN_ACTIVATED','BP10 event: patrol coverage plan activated'),
  ('PATROL_COVERAGE_PLAN_CANCELLED','BP10 event: patrol coverage plan cancelled'),
  ('PATROL_COVERAGE_PLAN_SUPERSEDED','BP10 event: patrol coverage plan superseded'),
  ('FIELD_ACTIVITY_CONTACT_STARTED','BP10 event: field activity contact started'),
  ('FIELD_ACTIVITY_CONTACT_ENDED','BP10 event: field activity contact ended'),
  ('FIELD_ACTIVITY_TRAFFIC_STARTED','BP10 event: field activity traffic started'),
  ('FIELD_ACTIVITY_TRAFFIC_ENDED','BP10 event: field activity traffic ended'),
  ('FIELD_ACTIVITY_ASSISTANCE_REQUESTED','BP10 event: field activity assistance requested'),
  ('PATROL_CHECKPOINT_REACHED','BP10 event: patrol checkpoint reached'),
  ('PATROL_CHECKPOINT_MISSED','BP10 event: patrol checkpoint missed'),
  ('PATROL_ACCESS_NODE_CONNECTOR_REGISTERED','BP10 event: patrol access node connector registered'),
  ('FIELD_ACTIVITY_REPORT_SUBMITTED','BP10 event: field activity report submitted'),
  ('FIELD_ACTIVITY_REPORT_ACCEPTED','BP10 event: field activity report accepted'),
  ('FIELD_ACTIVITY_REPORT_RETURNED','BP10 event: field activity report returned'),
  ('FIELD_ACTIVITY_EXTERNAL_HANDOFF_REQUESTED','BP10 event: field activity external handoff requested')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_bp10_event(
  p_event_type_code text,
  p_owner_domain text,
  p_handler_key text,
  p_handler_version integer,
  p_schema_version integer,
  p_due_tick bigint,
  p_priority integer,
  p_idempotency_key text,
  p_actor_ref text,
  p_source_division text,
  p_source_ref text,
  p_prerequisite_event_id bigint,
  p_correlation_id uuid,
  p_subject_kind text,
  p_subject_id bigint
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10_event$
DECLARE
  v_event_type_id smallint;
  v_event_id bigint;
  v_existing_type_id smallint;
  v_existing_tick bigint;
  v_existing_causation bigint;
  v_existing_correlation uuid;
  v_existing_subject_kind text;
  v_existing_subject_id bigint;
  v_existing_source_ref text;
  v_world_tick bigint;
  v_state smallint;
  v_player_present boolean;
BEGIN
  IF p_event_type_code IS NULL OR p_event_type_code !~ '^[A-Z][A-Z0-9_]{1,63}$'
     OR p_owner_domain IS DISTINCT FROM 'police'
     OR p_handler_key IS NULL OR length(btrim(p_handler_key)) NOT BETWEEN 1 AND 120
     OR p_handler_version IS NULL OR p_handler_version<1
     OR p_schema_version IS NULL OR p_schema_version<1
     OR p_due_tick IS NULL OR p_due_tick<0
     OR p_priority IS NULL OR p_priority NOT BETWEEN 0 AND 100
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 8 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
     OR p_source_division IS DISTINCT FROM 'bp10'
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 3 AND 200
     OR p_correlation_id IS NULL
     OR p_subject_kind IS NULL OR length(btrim(p_subject_kind)) NOT BETWEEN 1 AND 80
     OR p_subject_id IS NULL OR p_subject_id<0 THEN
    RAISE EXCEPTION 'invalid BP10 event envelope';
  END IF;

  v_world_tick:=sw_runtime.lock_committed_world_tick(p_due_tick);
  SELECT state,player_present INTO v_state,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF v_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'BP10 event requires a running, player-present simulation';
  END IF;

  SELECT event_type_id INTO v_event_type_id
  FROM sw_core.event_type WHERE event_code=p_event_type_code;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP10 event type is not registered: %',p_event_type_code;
  END IF;

  SELECT event_id,event_type_id,world_tick,causation_event_id,correlation_id,
         subject_kind,subject_id,source_ref
  INTO v_event_id,v_existing_type_id,v_existing_tick,v_existing_causation,
       v_existing_correlation,v_existing_subject_kind,v_existing_subject_id,
       v_existing_source_ref
  FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key
  FOR SHARE;
  IF FOUND THEN
    IF v_existing_type_id<>v_event_type_id OR v_existing_tick<>v_world_tick
       OR v_existing_causation IS DISTINCT FROM p_prerequisite_event_id
       OR v_existing_correlation IS DISTINCT FROM p_correlation_id
       OR v_existing_subject_kind IS DISTINCT FROM p_subject_kind
       OR v_existing_subject_id IS DISTINCT FROM p_subject_id
       OR v_existing_source_ref IS DISTINCT FROM p_source_ref THEN
      RAISE EXCEPTION 'BP10 event idempotency key conflicts with prior event';
    END IF;
    RETURN v_event_id;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,causation_event_id,correlation_id,
    idempotency_key,subject_kind,subject_id,source_ref,attributes
  ) VALUES (
    v_event_type_id,clock_timestamp(),v_world_tick,p_prerequisite_event_id,
    p_correlation_id,p_idempotency_key,p_subject_kind,p_subject_id,p_source_ref,
    jsonb_build_object(
      'owner_domain',p_owner_domain,
      'handler_key',p_handler_key,
      'handler_version',p_handler_version,
      'schema_version',p_schema_version,
      'due_tick',p_due_tick,
      'priority',p_priority,
      'actor_ref',p_actor_ref,
      'source_division',p_source_division,
      'source_ref',p_source_ref,
      'prerequisite_event_id',p_prerequisite_event_id
    )
  )
  RETURNING event_id INTO v_event_id;
  RETURN v_event_id;
END
$bp10_event$;

REVOKE ALL ON FUNCTION sw_police.record_bp10_event(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,bigint
) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_bp10_event(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,bigint
) TO sw_police_owner;

CREATE TABLE sw_police.field_activity (
  field_activity_id uuid PRIMARY KEY,
  deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
  activity_type text NOT NULL CHECK(activity_type IN
    ('incident_response','general_patrol','directed_patrol','foot_patrol','mobile_patrol',
     'public_contact','welfare_check','traffic_activity','scene_security','assistance','other')),
  status text NOT NULL CHECK(status IN ('en_route','on_scene','completed','cancelled','handed_over','unable')),
  started_tick bigint NOT NULL CHECK(started_tick>=0),
  arrived_tick bigint,
  completed_tick bigint,
  start_location_ref text,
  arrival_location_ref text,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  start_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  arrival_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
  arrival_idempotency_key text UNIQUE,
  arrival_source_ref text,
  arrival_actor_ref text,
  completion_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(arrived_tick IS NULL OR arrived_tick>=started_tick),
  CHECK(completed_tick IS NULL OR completed_tick>=coalesce(arrived_tick,started_tick)),
  CHECK((status='en_route' AND arrived_tick IS NULL AND completed_tick IS NULL)
     OR (status='on_scene' AND arrived_tick IS NOT NULL AND completed_tick IS NULL)
     OR (status IN ('completed','cancelled','handed_over','unable') AND completed_tick IS NOT NULL))
);
CREATE UNIQUE INDEX field_activity_one_open_per_deployment
  ON sw_police.field_activity(deployment_id)
  WHERE status IN ('en_route','on_scene');
CREATE INDEX field_activity_deployment_history_idx
  ON sw_police.field_activity(deployment_id,started_tick,field_activity_id);

CREATE TABLE sw_police.field_activity_event (
  field_activity_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  event_kind text NOT NULL CHECK(event_kind IN ('started','arrived','completed')),
  prior_status text,
  resulting_status text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  location_ref text,
  reason text NOT NULL,
  source_ref text NOT NULL,
  UNIQUE(field_activity_id,event_kind)
);

CREATE FUNCTION sw_police.reject_field_activity_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp10$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new field activity event',TG_TABLE_NAME;
END
$bp10$;
CREATE TRIGGER field_activity_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_STARTED','Police field activity departure recorded'),
 ('FIELD_ACTIVITY_ARRIVED','Police field activity arrival recorded'),
 ('FIELD_ACTIVITY_COMPLETED','Police field activity completion recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.start_field_activity(
  p_field_activity_id uuid,
  p_deployment_id uuid,
  p_activity_type text,
  p_actor_ref text,
  p_start_location_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.field_activity%ROWTYPE;
  v_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL OR p_deployment_id IS NULL
     OR p_activity_type IS NULL OR p_activity_type NOT IN ('incident_response','general_patrol','directed_patrol',
       'foot_patrol','mobile_patrol','public_contact','welfare_check','traffic_activity',
       'scene_security','assistance','other')
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_start_location_ref IS NOT NULL AND length(trim(p_start_location_ref))=0
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity start request';
  END IF;
  SELECT * INTO v_existing FROM sw_police.field_activity
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.deployment_id<>p_deployment_id
       OR v_existing.activity_type<>p_activity_type
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.start_location_ref IS DISTINCT FROM p_start_location_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'field activity start idempotency key conflicts with prior record';
    END IF;
    RETURN QUERY SELECT v_existing.field_activity_id,v_existing.status,v_existing.start_event_id;
    RETURN;
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'field activity start is behind world clock';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'field activity requires an active BP08 deployment';
  END IF;
  IF v_deployment.deployment_type='incident'
     AND to_regclass('sw_incident.incident') IS NULL THEN
    RAISE EXCEPTION 'BP12 incident owner is not installed; incident field activity is unavailable';
  END IF;
  SELECT count(*)::integer,
         coalesce(bool_or(p.person_id=substring(p_actor_ref from 16)::integer),false)
  INTO v_crew_count,v_actor_assigned
  FROM sw_police.unit_deployment_member dm
  JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
  JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
  WHERE dm.deployment_id=p_deployment_id
    AND dm.assigned_tick<=p_effective_tick
    AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
    AND m.effective_from_tick<=p_effective_tick
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
    AND p.service_state IN ('active','probationary');
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_STARTED','police','bp10:field-activity:start',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity(
    field_activity_id,deployment_id,activity_type,status,started_tick,
    start_location_ref,actor_ref,authority_ref,reason,source_ref,
    start_event_id,idempotency_key
  ) VALUES (
    p_field_activity_id,p_deployment_id,p_activity_type,'en_route',p_effective_tick,
    p_start_location_ref,p_actor_ref,v_deployment.authority_ref,p_reason,p_source_ref,
    v_event_id,p_idempotency_key
  );
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'started',NULL,'en_route',
    p_effective_tick,p_actor_ref,p_start_location_ref,p_reason,p_source_ref
  );
  RETURN QUERY SELECT p_field_activity_id,'en_route'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.record_field_activity_arrival(
  p_field_activity_id uuid,
  p_actor_ref text,
  p_location_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint,incident_event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime,sw_incident
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_id bigint;
  v_incident_id integer;
  v_incident_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_location_ref IS NULL OR length(trim(p_location_ref))=0 OR length(p_location_ref)>200
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity arrival request';
  END IF;
  SELECT fa.* INTO v_activity FROM sw_police.field_activity AS fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'field activity not found'; END IF;
  IF v_activity.arrival_event_id IS NOT NULL THEN
    IF v_activity.arrival_location_ref<>p_location_ref
       OR v_activity.arrival_source_ref<>p_source_ref
       OR v_activity.arrival_actor_ref<>p_actor_ref
       OR v_activity.arrival_idempotency_key<>p_idempotency_key
       OR NOT EXISTS (SELECT 1 FROM sw_police.field_activity_event e
         WHERE e.field_activity_id=p_field_activity_id AND e.event_kind='arrived'
           AND e.reason=p_reason AND e.source_ref=p_source_ref
           AND e.actor_ref=p_actor_ref) THEN
      RAISE EXCEPTION 'field activity arrival already recorded with different details';
    END IF;
    SELECT se.event_id INTO v_incident_event_id FROM sw_core.simulation_event AS se
    WHERE se.idempotency_key='bp12:field-arrival:'||md5(p_idempotency_key);
    RETURN QUERY SELECT p_field_activity_id,v_activity.status,v_activity.arrival_event_id,v_incident_event_id;
    RETURN;
  END IF;
  IF v_activity.status<>'en_route' THEN
    RAISE EXCEPTION 'field activity must be en route before arrival';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity arrival requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick THEN
    RAISE EXCEPTION 'field activity arrival is earlier than the committed clock or departure';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'arrival requires the linked BP08 deployment to remain active';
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
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_ARRIVED','police','bp10:field-activity:arrival',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  UPDATE sw_police.field_activity AS fa
  SET status='on_scene',arrived_tick=p_effective_tick,
      arrival_location_ref=p_location_ref,arrival_event_id=v_event_id,
      arrival_idempotency_key=p_idempotency_key,arrival_source_ref=p_source_ref,
      arrival_actor_ref=p_actor_ref
  WHERE fa.field_activity_id=p_field_activity_id;
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'arrived','en_route','on_scene',
    p_effective_tick,p_actor_ref,p_location_ref,p_reason,p_source_ref
  );
  IF v_deployment.deployment_type='incident' THEN
    IF to_regclass('sw_incident.incident') IS NULL THEN
      RAISE EXCEPTION 'BP12 incident owner is not installed; incident arrival is unavailable';
    END IF;
    SELECT incident_id INTO v_incident_id FROM sw_incident.incident
    WHERE incident_ref=v_deployment.task_ref FOR UPDATE;
    IF v_incident_id IS NULL THEN
      RAISE EXCEPTION 'incident deployment has no matching BP12 incident';
    END IF;
    v_incident_event_id:=sw_incident.record_operational_timeline_event(
      v_incident_id,'UNIT_ARRIVED',p_actor_ref,v_activity.authority_ref,
      p_source_ref,'deployment:'||v_deployment.deployment_id::text,
      v_deployment.unit_id,v_deployment.deployment_id::text,
      v_activity.field_activity_id::text,p_reason,
      'bp12:field-arrival:'||md5(p_idempotency_key)
    );
  END IF;
  RETURN QUERY SELECT p_field_activity_id,'on_scene'::text,v_event_id,v_incident_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.complete_field_activity(
  p_field_activity_id uuid,
  p_actor_ref text,
  p_result text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_result IS NULL OR length(trim(p_result))=0 OR length(p_result)>1000
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity completion request';
  END IF;
  SELECT fa.* INTO v_activity FROM sw_police.field_activity AS fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'field activity not found'; END IF;
  IF v_activity.status='completed' AND v_activity.completion_event_id IS NOT NULL THEN
    IF EXISTS(SELECT 1 FROM sw_core.simulation_event AS se
              WHERE se.event_id=v_activity.completion_event_id
                AND se.idempotency_key=p_idempotency_key)
       AND EXISTS(SELECT 1 FROM sw_police.field_activity_event e
         WHERE e.field_activity_id=p_field_activity_id AND e.event_kind='completed'
           AND e.actor_ref=p_actor_ref AND e.reason=p_result AND e.source_ref=p_source_ref) THEN
      RETURN QUERY SELECT p_field_activity_id,v_activity.status,v_activity.completion_event_id;
      RETURN;
    END IF;
    RAISE EXCEPTION 'field activity has already been completed';
  END IF;
  IF v_activity.status<>'on_scene' THEN
    RAISE EXCEPTION 'field activity must be on scene before completion';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'completion requires the linked BP08 deployment to remain active';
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
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity completion requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.arrived_tick THEN
    RAISE EXCEPTION 'field activity completion is earlier than the committed clock or arrival';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_COMPLETED','police','bp10:field-activity:complete',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  UPDATE sw_police.field_activity AS fa
  SET status='completed',completed_tick=p_effective_tick,completion_event_id=v_event_id
  WHERE fa.field_activity_id=p_field_activity_id;
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'completed','on_scene','completed',
    p_effective_tick,p_actor_ref,v_activity.arrival_location_ref,p_result,p_source_ref
  );
  RETURN QUERY SELECT p_field_activity_id,'completed'::text,v_event_id;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.field_activity,sw_police.field_activity_event FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.start_field_activity(uuid,uuid,text,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_field_activity_arrival(uuid,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.complete_field_activity(uuid,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.start_field_activity(uuid,uuid,text,text,text,text,text,text,bigint),
  sw_police.record_field_activity_arrival(uuid,text,text,text,text,text,bigint),
  sw_police.complete_field_activity(uuid,text,text,text,text,bigint)
  TO sw_game_command;

COMMIT;

     OR p_owner_domain<>'police'
     OR p_source_division<>'bp10'
     OR p_handler_key !~ '^bp10:[A-Za-z0-9:._/-]{1,127}
CREATE TABLE sw_police.field_activity (
  field_activity_id uuid PRIMARY KEY,
  deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
  activity_type text NOT NULL CHECK(activity_type IN
    ('incident_response','general_patrol','directed_patrol','foot_patrol','mobile_patrol',
     'public_contact','welfare_check','traffic_activity','scene_security','assistance','other')),
  status text NOT NULL CHECK(status IN ('en_route','on_scene','completed','cancelled','handed_over','unable')),
  started_tick bigint NOT NULL CHECK(started_tick>=0),
  arrived_tick bigint,
  completed_tick bigint,
  start_location_ref text,
  arrival_location_ref text,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  start_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  arrival_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
  arrival_idempotency_key text UNIQUE,
  arrival_source_ref text,
  arrival_actor_ref text,
  completion_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(arrived_tick IS NULL OR arrived_tick>=started_tick),
  CHECK(completed_tick IS NULL OR completed_tick>=coalesce(arrived_tick,started_tick)),
  CHECK((status='en_route' AND arrived_tick IS NULL AND completed_tick IS NULL)
     OR (status='on_scene' AND arrived_tick IS NOT NULL AND completed_tick IS NULL)
     OR (status IN ('completed','cancelled','handed_over','unable') AND completed_tick IS NOT NULL))
);
CREATE UNIQUE INDEX field_activity_one_open_per_deployment
  ON sw_police.field_activity(deployment_id)
  WHERE status IN ('en_route','on_scene');
CREATE INDEX field_activity_deployment_history_idx
  ON sw_police.field_activity(deployment_id,started_tick,field_activity_id);

CREATE TABLE sw_police.field_activity_event (
  field_activity_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  event_kind text NOT NULL CHECK(event_kind IN ('started','arrived','completed')),
  prior_status text,
  resulting_status text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  location_ref text,
  reason text NOT NULL,
  source_ref text NOT NULL,
  UNIQUE(field_activity_id,event_kind)
);

CREATE FUNCTION sw_police.reject_field_activity_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp10$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new field activity event',TG_TABLE_NAME;
END
$bp10$;
CREATE TRIGGER field_activity_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_STARTED','Police field activity departure recorded'),
 ('FIELD_ACTIVITY_ARRIVED','Police field activity arrival recorded'),
 ('FIELD_ACTIVITY_COMPLETED','Police field activity completion recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.start_field_activity(
  p_field_activity_id uuid,
  p_deployment_id uuid,
  p_activity_type text,
  p_actor_ref text,
  p_start_location_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.field_activity%ROWTYPE;
  v_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL OR p_deployment_id IS NULL
     OR p_activity_type IS NULL OR p_activity_type NOT IN ('incident_response','general_patrol','directed_patrol',
       'foot_patrol','mobile_patrol','public_contact','welfare_check','traffic_activity',
       'scene_security','assistance','other')
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_start_location_ref IS NOT NULL AND length(trim(p_start_location_ref))=0
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity start request';
  END IF;
  SELECT * INTO v_existing FROM sw_police.field_activity
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.deployment_id<>p_deployment_id
       OR v_existing.activity_type<>p_activity_type
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.start_location_ref IS DISTINCT FROM p_start_location_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'field activity start idempotency key conflicts with prior record';
    END IF;
    RETURN QUERY SELECT v_existing.field_activity_id,v_existing.status,v_existing.start_event_id;
    RETURN;
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'field activity start is behind world clock';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'field activity requires an active BP08 deployment';
  END IF;
  IF v_deployment.deployment_type='incident'
     AND to_regclass('sw_incident.incident') IS NULL THEN
    RAISE EXCEPTION 'BP12 incident owner is not installed; incident field activity is unavailable';
  END IF;
  SELECT count(*)::integer,
         coalesce(bool_or(p.person_id=substring(p_actor_ref from 16)::integer),false)
  INTO v_crew_count,v_actor_assigned
  FROM sw_police.unit_deployment_member dm
  JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
  JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
  WHERE dm.deployment_id=p_deployment_id
    AND dm.assigned_tick<=p_effective_tick
    AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
    AND m.effective_from_tick<=p_effective_tick
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
    AND p.service_state IN ('active','probationary');
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_STARTED','police','bp10:field-activity:start',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity(
    field_activity_id,deployment_id,activity_type,status,started_tick,
    start_location_ref,actor_ref,authority_ref,reason,source_ref,
    start_event_id,idempotency_key
  ) VALUES (
    p_field_activity_id,p_deployment_id,p_activity_type,'en_route',p_effective_tick,
    p_start_location_ref,p_actor_ref,v_deployment.authority_ref,p_reason,p_source_ref,
    v_event_id,p_idempotency_key
  );
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'started',NULL,'en_route',
    p_effective_tick,p_actor_ref,p_start_location_ref,p_reason,p_source_ref
  );
  RETURN QUERY SELECT p_field_activity_id,'en_route'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.record_field_activity_arrival(
  p_field_activity_id uuid,
  p_actor_ref text,
  p_location_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint,incident_event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime,sw_incident
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_id bigint;
  v_incident_id integer;
  v_incident_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_location_ref IS NULL OR length(trim(p_location_ref))=0 OR length(p_location_ref)>200
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity arrival request';
  END IF;
  SELECT fa.* INTO v_activity FROM sw_police.field_activity AS fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'field activity not found'; END IF;
  IF v_activity.arrival_event_id IS NOT NULL THEN
    IF v_activity.arrival_location_ref<>p_location_ref
       OR v_activity.arrival_source_ref<>p_source_ref
       OR v_activity.arrival_actor_ref<>p_actor_ref
       OR v_activity.arrival_idempotency_key<>p_idempotency_key
       OR NOT EXISTS (SELECT 1 FROM sw_police.field_activity_event e
         WHERE e.field_activity_id=p_field_activity_id AND e.event_kind='arrived'
           AND e.reason=p_reason AND e.source_ref=p_source_ref
           AND e.actor_ref=p_actor_ref) THEN
      RAISE EXCEPTION 'field activity arrival already recorded with different details';
    END IF;
    SELECT se.event_id INTO v_incident_event_id FROM sw_core.simulation_event AS se
    WHERE se.idempotency_key='bp12:field-arrival:'||md5(p_idempotency_key);
    RETURN QUERY SELECT p_field_activity_id,v_activity.status,v_activity.arrival_event_id,v_incident_event_id;
    RETURN;
  END IF;
  IF v_activity.status<>'en_route' THEN
    RAISE EXCEPTION 'field activity must be en route before arrival';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity arrival requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick THEN
    RAISE EXCEPTION 'field activity arrival is earlier than the committed clock or departure';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'arrival requires the linked BP08 deployment to remain active';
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
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_ARRIVED','police','bp10:field-activity:arrival',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  UPDATE sw_police.field_activity AS fa
  SET status='on_scene',arrived_tick=p_effective_tick,
      arrival_location_ref=p_location_ref,arrival_event_id=v_event_id,
      arrival_idempotency_key=p_idempotency_key,arrival_source_ref=p_source_ref,
      arrival_actor_ref=p_actor_ref
  WHERE fa.field_activity_id=p_field_activity_id;
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'arrived','en_route','on_scene',
    p_effective_tick,p_actor_ref,p_location_ref,p_reason,p_source_ref
  );
  IF v_deployment.deployment_type='incident' THEN
    IF to_regclass('sw_incident.incident') IS NULL THEN
      RAISE EXCEPTION 'BP12 incident owner is not installed; incident arrival is unavailable';
    END IF;
    SELECT incident_id INTO v_incident_id FROM sw_incident.incident
    WHERE incident_ref=v_deployment.task_ref FOR UPDATE;
    IF v_incident_id IS NULL THEN
      RAISE EXCEPTION 'incident deployment has no matching BP12 incident';
    END IF;
    v_incident_event_id:=sw_incident.record_operational_timeline_event(
      v_incident_id,'UNIT_ARRIVED',p_actor_ref,v_activity.authority_ref,
      p_source_ref,'deployment:'||v_deployment.deployment_id::text,
      v_deployment.unit_id,v_deployment.deployment_id::text,
      v_activity.field_activity_id::text,p_reason,
      'bp12:field-arrival:'||md5(p_idempotency_key)
    );
  END IF;
  RETURN QUERY SELECT p_field_activity_id,'on_scene'::text,v_event_id,v_incident_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.complete_field_activity(
  p_field_activity_id uuid,
  p_actor_ref text,
  p_result text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_result IS NULL OR length(trim(p_result))=0 OR length(p_result)>1000
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity completion request';
  END IF;
  SELECT fa.* INTO v_activity FROM sw_police.field_activity AS fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'field activity not found'; END IF;
  IF v_activity.status='completed' AND v_activity.completion_event_id IS NOT NULL THEN
    IF EXISTS(SELECT 1 FROM sw_core.simulation_event AS se
              WHERE se.event_id=v_activity.completion_event_id
                AND se.idempotency_key=p_idempotency_key)
       AND EXISTS(SELECT 1 FROM sw_police.field_activity_event e
         WHERE e.field_activity_id=p_field_activity_id AND e.event_kind='completed'
           AND e.actor_ref=p_actor_ref AND e.reason=p_result AND e.source_ref=p_source_ref) THEN
      RETURN QUERY SELECT p_field_activity_id,v_activity.status,v_activity.completion_event_id;
      RETURN;
    END IF;
    RAISE EXCEPTION 'field activity has already been completed';
  END IF;
  IF v_activity.status<>'on_scene' THEN
    RAISE EXCEPTION 'field activity must be on scene before completion';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'completion requires the linked BP08 deployment to remain active';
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
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity completion requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.arrived_tick THEN
    RAISE EXCEPTION 'field activity completion is earlier than the committed clock or arrival';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_COMPLETED','police','bp10:field-activity:complete',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  UPDATE sw_police.field_activity AS fa
  SET status='completed',completed_tick=p_effective_tick,completion_event_id=v_event_id
  WHERE fa.field_activity_id=p_field_activity_id;
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'completed','on_scene','completed',
    p_effective_tick,p_actor_ref,v_activity.arrival_location_ref,p_result,p_source_ref
  );
  RETURN QUERY SELECT p_field_activity_id,'completed'::text,v_event_id;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.field_activity,sw_police.field_activity_event FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.start_field_activity(uuid,uuid,text,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_field_activity_arrival(uuid,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.complete_field_activity(uuid,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.start_field_activity(uuid,uuid,text,text,text,text,text,text,bigint),
  sw_police.record_field_activity_arrival(uuid,text,text,text,text,text,bigint),
  sw_police.complete_field_activity(uuid,text,text,text,text,bigint)
  TO sw_game_command;

COMMIT;

     OR p_handler_version<1 OR p_schema_version<1
     OR p_due_tick<0 OR p_priority NOT BETWEEN -1000 AND 1000
     OR p_idempotency_key IS NULL
     OR length(btrim(p_idempotency_key)) NOT BETWEEN 1 AND 128
     OR p_subject_kind<>'police_operational' OR p_subject_id<>5 THEN
    RAISE EXCEPTION 'invalid BP10 event envelope';
  END IF;

  SELECT event_type_id INTO v_event_type_id
  FROM sw_core.event_type WHERE event_code=p_event_type_code;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP10 event type is not registered: %',p_event_type_code;
  END IF;

  v_attributes:=jsonb_build_object(
    'event_type_code',p_event_type_code,
    'owner_domain',p_owner_domain,
    'handler_key',p_handler_key,
    'handler_version',p_handler_version,
    'schema_version',p_schema_version,
    'priority',p_priority,
    'actor_ref',p_actor_ref,
    'source_division',p_source_division,
    'prerequisite_event_id',p_prerequisite_event_id,
    'due_tick',p_due_tick
  );

  SELECT * INTO v_existing
  FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.event_type_id IS DISTINCT FROM v_event_type_id
       OR v_existing.causation_event_id IS DISTINCT FROM p_prerequisite_event_id
       OR v_existing.correlation_id IS DISTINCT FROM p_correlation_id
       OR v_existing.subject_kind IS DISTINCT FROM p_subject_kind
       OR v_existing.subject_id IS DISTINCT FROM p_subject_id
       OR v_existing.source_ref IS DISTINCT FROM p_source_ref
       OR v_existing.attributes IS DISTINCT FROM v_attributes THEN
      RAISE EXCEPTION 'BP10 event idempotency key conflicts with an existing event';
    END IF;
    RETURN v_existing.event_id;
  END IF;

  SELECT world_tick INTO v_world_tick
  FROM sw_runtime.state WHERE singleton=1;
  PERFORM sw_runtime.lock_committed_world_tick(v_world_tick);
  SELECT state,player_present,world_tick
    INTO v_state,v_player_present,v_world_tick
  FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'BP10 event requires an active player-present runtime';
  END IF;
  IF p_due_tick<v_world_tick THEN
    RAISE EXCEPTION 'BP10 event due tick cannot precede the committed world tick';
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,causation_event_id,correlation_id,
    idempotency_key,subject_kind,subject_id,source_ref,attributes
  ) VALUES (
    v_event_type_id,clock_timestamp(),v_world_tick,p_prerequisite_event_id,
    p_correlation_id,p_idempotency_key,p_subject_kind,p_subject_id,
    p_source_ref,v_attributes
  )
  RETURNING event_id INTO v_event_id;
  RETURN v_event_id;
END
$bp10_event$;

REVOKE ALL ON FUNCTION sw_police.record_bp10_event(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,bigint
) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_bp10_event(
  text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,bigint
) TO sw_police_owner;


CREATE TABLE sw_police.field_activity (
  field_activity_id uuid PRIMARY KEY,
  deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
  activity_type text NOT NULL CHECK(activity_type IN
    ('incident_response','general_patrol','directed_patrol','foot_patrol','mobile_patrol',
     'public_contact','welfare_check','traffic_activity','scene_security','assistance','other')),
  status text NOT NULL CHECK(status IN ('en_route','on_scene','completed','cancelled','handed_over','unable')),
  started_tick bigint NOT NULL CHECK(started_tick>=0),
  arrived_tick bigint,
  completed_tick bigint,
  start_location_ref text,
  arrival_location_ref text,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  start_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  arrival_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
  arrival_idempotency_key text UNIQUE,
  arrival_source_ref text,
  arrival_actor_ref text,
  completion_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(arrived_tick IS NULL OR arrived_tick>=started_tick),
  CHECK(completed_tick IS NULL OR completed_tick>=coalesce(arrived_tick,started_tick)),
  CHECK((status='en_route' AND arrived_tick IS NULL AND completed_tick IS NULL)
     OR (status='on_scene' AND arrived_tick IS NOT NULL AND completed_tick IS NULL)
     OR (status IN ('completed','cancelled','handed_over','unable') AND completed_tick IS NOT NULL))
);
CREATE UNIQUE INDEX field_activity_one_open_per_deployment
  ON sw_police.field_activity(deployment_id)
  WHERE status IN ('en_route','on_scene');
CREATE INDEX field_activity_deployment_history_idx
  ON sw_police.field_activity(deployment_id,started_tick,field_activity_id);

CREATE TABLE sw_police.field_activity_event (
  field_activity_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  event_kind text NOT NULL CHECK(event_kind IN ('started','arrived','completed')),
  prior_status text,
  resulting_status text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  location_ref text,
  reason text NOT NULL,
  source_ref text NOT NULL,
  UNIQUE(field_activity_id,event_kind)
);

CREATE FUNCTION sw_police.reject_field_activity_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp10$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new field activity event',TG_TABLE_NAME;
END
$bp10$;
CREATE TRIGGER field_activity_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_STARTED','Police field activity departure recorded'),
 ('FIELD_ACTIVITY_ARRIVED','Police field activity arrival recorded'),
 ('FIELD_ACTIVITY_COMPLETED','Police field activity completion recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.start_field_activity(
  p_field_activity_id uuid,
  p_deployment_id uuid,
  p_activity_type text,
  p_actor_ref text,
  p_start_location_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.field_activity%ROWTYPE;
  v_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL OR p_deployment_id IS NULL
     OR p_activity_type IS NULL OR p_activity_type NOT IN ('incident_response','general_patrol','directed_patrol',
       'foot_patrol','mobile_patrol','public_contact','welfare_check','traffic_activity',
       'scene_security','assistance','other')
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_start_location_ref IS NOT NULL AND length(trim(p_start_location_ref))=0
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity start request';
  END IF;
  SELECT * INTO v_existing FROM sw_police.field_activity
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.deployment_id<>p_deployment_id
       OR v_existing.activity_type<>p_activity_type
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.start_location_ref IS DISTINCT FROM p_start_location_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'field activity start idempotency key conflicts with prior record';
    END IF;
    RETURN QUERY SELECT v_existing.field_activity_id,v_existing.status,v_existing.start_event_id;
    RETURN;
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'field activity start is behind world clock';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'field activity requires an active BP08 deployment';
  END IF;
  IF v_deployment.deployment_type='incident'
     AND to_regclass('sw_incident.incident') IS NULL THEN
    RAISE EXCEPTION 'BP12 incident owner is not installed; incident field activity is unavailable';
  END IF;
  SELECT count(*)::integer,
         coalesce(bool_or(p.person_id=substring(p_actor_ref from 16)::integer),false)
  INTO v_crew_count,v_actor_assigned
  FROM sw_police.unit_deployment_member dm
  JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
  JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
  WHERE dm.deployment_id=p_deployment_id
    AND dm.assigned_tick<=p_effective_tick
    AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
    AND m.effective_from_tick<=p_effective_tick
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
    AND p.service_state IN ('active','probationary');
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_STARTED','police','bp10:field-activity:start',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity(
    field_activity_id,deployment_id,activity_type,status,started_tick,
    start_location_ref,actor_ref,authority_ref,reason,source_ref,
    start_event_id,idempotency_key
  ) VALUES (
    p_field_activity_id,p_deployment_id,p_activity_type,'en_route',p_effective_tick,
    p_start_location_ref,p_actor_ref,v_deployment.authority_ref,p_reason,p_source_ref,
    v_event_id,p_idempotency_key
  );
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'started',NULL,'en_route',
    p_effective_tick,p_actor_ref,p_start_location_ref,p_reason,p_source_ref
  );
  RETURN QUERY SELECT p_field_activity_id,'en_route'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.record_field_activity_arrival(
  p_field_activity_id uuid,
  p_actor_ref text,
  p_location_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint,incident_event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime,sw_incident
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_id bigint;
  v_incident_id integer;
  v_incident_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_location_ref IS NULL OR length(trim(p_location_ref))=0 OR length(p_location_ref)>200
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity arrival request';
  END IF;
  SELECT fa.* INTO v_activity FROM sw_police.field_activity AS fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'field activity not found'; END IF;
  IF v_activity.arrival_event_id IS NOT NULL THEN
    IF v_activity.arrival_location_ref<>p_location_ref
       OR v_activity.arrival_source_ref<>p_source_ref
       OR v_activity.arrival_actor_ref<>p_actor_ref
       OR v_activity.arrival_idempotency_key<>p_idempotency_key
       OR NOT EXISTS (SELECT 1 FROM sw_police.field_activity_event e
         WHERE e.field_activity_id=p_field_activity_id AND e.event_kind='arrived'
           AND e.reason=p_reason AND e.source_ref=p_source_ref
           AND e.actor_ref=p_actor_ref) THEN
      RAISE EXCEPTION 'field activity arrival already recorded with different details';
    END IF;
    SELECT se.event_id INTO v_incident_event_id FROM sw_core.simulation_event AS se
    WHERE se.idempotency_key='bp12:field-arrival:'||md5(p_idempotency_key);
    RETURN QUERY SELECT p_field_activity_id,v_activity.status,v_activity.arrival_event_id,v_incident_event_id;
    RETURN;
  END IF;
  IF v_activity.status<>'en_route' THEN
    RAISE EXCEPTION 'field activity must be en route before arrival';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity arrival requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick THEN
    RAISE EXCEPTION 'field activity arrival is earlier than the committed clock or departure';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'arrival requires the linked BP08 deployment to remain active';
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
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_ARRIVED','police','bp10:field-activity:arrival',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  UPDATE sw_police.field_activity AS fa
  SET status='on_scene',arrived_tick=p_effective_tick,
      arrival_location_ref=p_location_ref,arrival_event_id=v_event_id,
      arrival_idempotency_key=p_idempotency_key,arrival_source_ref=p_source_ref,
      arrival_actor_ref=p_actor_ref
  WHERE fa.field_activity_id=p_field_activity_id;
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'arrived','en_route','on_scene',
    p_effective_tick,p_actor_ref,p_location_ref,p_reason,p_source_ref
  );
  IF v_deployment.deployment_type='incident' THEN
    IF to_regclass('sw_incident.incident') IS NULL THEN
      RAISE EXCEPTION 'BP12 incident owner is not installed; incident arrival is unavailable';
    END IF;
    SELECT incident_id INTO v_incident_id FROM sw_incident.incident
    WHERE incident_ref=v_deployment.task_ref FOR UPDATE;
    IF v_incident_id IS NULL THEN
      RAISE EXCEPTION 'incident deployment has no matching BP12 incident';
    END IF;
    v_incident_event_id:=sw_incident.record_operational_timeline_event(
      v_incident_id,'UNIT_ARRIVED',p_actor_ref,v_activity.authority_ref,
      p_source_ref,'deployment:'||v_deployment.deployment_id::text,
      v_deployment.unit_id,v_deployment.deployment_id::text,
      v_activity.field_activity_id::text,p_reason,
      'bp12:field-arrival:'||md5(p_idempotency_key)
    );
  END IF;
  RETURN QUERY SELECT p_field_activity_id,'on_scene'::text,v_event_id,v_incident_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.complete_field_activity(
  p_field_activity_id uuid,
  p_actor_ref text,
  p_result text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_event_id bigint;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_result IS NULL OR length(trim(p_result))=0 OR length(p_result)>1000
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity completion request';
  END IF;
  SELECT fa.* INTO v_activity FROM sw_police.field_activity AS fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'field activity not found'; END IF;
  IF v_activity.status='completed' AND v_activity.completion_event_id IS NOT NULL THEN
    IF EXISTS(SELECT 1 FROM sw_core.simulation_event AS se
              WHERE se.event_id=v_activity.completion_event_id
                AND se.idempotency_key=p_idempotency_key)
       AND EXISTS(SELECT 1 FROM sw_police.field_activity_event e
         WHERE e.field_activity_id=p_field_activity_id AND e.event_kind='completed'
           AND e.actor_ref=p_actor_ref AND e.reason=p_result AND e.source_ref=p_source_ref) THEN
      RETURN QUERY SELECT p_field_activity_id,v_activity.status,v_activity.completion_event_id;
      RETURN;
    END IF;
    RAISE EXCEPTION 'field activity has already been completed';
  END IF;
  IF v_activity.status<>'on_scene' THEN
    RAISE EXCEPTION 'field activity must be on scene before completion';
  END IF;
  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN
    RAISE EXCEPTION 'completion requires the linked BP08 deployment to remain active';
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
  IF v_crew_count < (SELECT minimum_crew_size FROM sw_police.unit_profile
                     WHERE unit_id=v_deployment.unit_id) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'field activity actor is not assigned to deployment crew';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity completion requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.arrived_tick THEN
    RAISE EXCEPTION 'field activity completion is earlier than the committed clock or arrival';
  END IF;
  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_COMPLETED','police','bp10:field-activity:complete',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  UPDATE sw_police.field_activity AS fa
  SET status='completed',completed_tick=p_effective_tick,completion_event_id=v_event_id
  WHERE fa.field_activity_id=p_field_activity_id;
  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'completed','on_scene','completed',
    p_effective_tick,p_actor_ref,v_activity.arrival_location_ref,p_result,p_source_ref
  );
  RETURN QUERY SELECT p_field_activity_id,'completed'::text,v_event_id;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.field_activity,sw_police.field_activity_event FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.start_field_activity(uuid,uuid,text,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_field_activity_arrival(uuid,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.complete_field_activity(uuid,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.start_field_activity(uuid,uuid,text,text,text,text,text,text,bigint),
  sw_police.record_field_activity_arrival(uuid,text,text,text,text,text,bigint),
  sw_police.complete_field_activity(uuid,text,text,text,text,bigint)
  TO sw_game_command;

COMMIT;
