-- BP10 append-only field observations tied to a live, attended field activity.
-- No duplicate person, vehicle, property, address, or geography entities are created.
BEGIN;

CREATE TABLE sw_police.field_activity_observation (
  observation_id uuid PRIMARY KEY,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  observation_type text NOT NULL CHECK(observation_type IN (
    'community_contact','suspicious_activity','vehicle_observation',
    'premises_observation','road_hazard','public_safety_hazard',
    'welfare_concern','traffic_condition','other'
  )),
  description text NOT NULL CHECK(length(trim(description)) BETWEEN 1 AND 2000),
  subject_ref text,
  location_ref text NOT NULL CHECK(length(trim(location_ref)) BETWEEN 1 AND 200),
  observed_tick bigint NOT NULL CHECK(observed_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 500),
  source_ref text NOT NULL CHECK(length(trim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(subject_ref IS NULL OR length(trim(subject_ref)) BETWEEN 1 AND 200)
);
CREATE INDEX field_activity_observation_history_idx
  ON sw_police.field_activity_observation(field_activity_id,observed_tick,observation_id);

CREATE TRIGGER field_activity_observation_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_observation
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_OBSERVATION_RECORDED','Officer field observation recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_field_activity_observation(
  p_observation_id uuid,
  p_field_activity_id uuid,
  p_observation_type text,
  p_description text,
  p_subject_ref text,
  p_location_ref text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(observation_id uuid,field_activity_id uuid,observation_type text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.field_activity_observation%ROWTYPE;
  v_location_ref text;
  v_event_id bigint;
  v_actor_present boolean;
BEGIN
  IF p_observation_id IS NULL OR p_field_activity_id IS NULL
     OR p_observation_type IS NULL OR p_observation_type NOT IN (
       'community_contact','suspicious_activity','vehicle_observation',
       'premises_observation','road_hazard','public_safety_hazard',
       'welfare_concern','traffic_condition','other')
     OR p_description IS NULL OR length(trim(p_description))=0 OR length(p_description)>2000
     OR p_subject_ref IS NOT NULL AND (length(trim(p_subject_ref))=0 OR length(p_subject_ref)>200)
     OR p_location_ref IS NOT NULL AND (length(trim(p_location_ref))=0 OR length(p_location_ref)>200)
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity observation request';
  END IF;

  SELECT * INTO v_existing FROM sw_police.field_activity_observation
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.observation_id<>p_observation_id
       OR v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.observation_type<>p_observation_type
       OR v_existing.description<>p_description
       OR v_existing.subject_ref IS DISTINCT FROM p_subject_ref
       OR v_existing.location_ref IS DISTINCT FROM coalesce(p_location_ref,
          (SELECT fa.arrival_location_ref FROM sw_police.field_activity fa
           WHERE fa.field_activity_id=p_field_activity_id))
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.observed_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field activity observation idempotency key conflicts with prior record';
    END IF;
    RETURN QUERY SELECT v_existing.observation_id,v_existing.field_activity_id,
      v_existing.observation_type,v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT fa.* INTO v_activity FROM sw_police.field_activity AS fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND OR v_activity.status<>'on_scene' THEN
    RAISE EXCEPTION 'field observation requires an on-scene field activity';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field observation requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.arrived_tick THEN
    RAISE EXCEPTION 'field observation is earlier than the committed clock or arrival';
  END IF;

  v_location_ref:=coalesce(p_location_ref,v_activity.arrival_location_ref);
  IF v_location_ref IS NULL THEN
    RAISE EXCEPTION 'field observation requires a recorded location reference';
  END IF;

  SELECT EXISTS(
    SELECT 1
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
    JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
    JOIN sw_police.field_activity_attendance a
      ON a.field_activity_id=p_field_activity_id AND a.membership_id=dm.membership_id
    WHERE dm.deployment_id=v_activity.deployment_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
      AND p.person_id=substring(p_actor_ref from 16)::integer
      AND a.attendance_status='present'
      AND a.effective_tick<=p_effective_tick
  ) INTO v_actor_present;
  IF NOT v_actor_present THEN
    RAISE EXCEPTION 'field observation actor must be an active assigned crew member recorded present';
  END IF;

  v_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_OBSERVATION_RECORDED','police','bp10:field-activity:observation',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  INSERT INTO sw_police.field_activity_observation(
    observation_id,source_event_id,field_activity_id,observation_type,
    description,subject_ref,location_ref,observed_tick,actor_ref,
    authority_ref,reason,source_ref,idempotency_key
  ) VALUES (
    p_observation_id,v_event_id,p_field_activity_id,p_observation_type,
    p_description,p_subject_ref,v_location_ref,p_effective_tick,p_actor_ref,
    v_activity.authority_ref,p_reason,p_source_ref,p_idempotency_key
  );
  RETURN QUERY SELECT p_observation_id,p_field_activity_id,p_observation_type,v_event_id;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.field_activity_observation
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_field_activity_observation(uuid,uuid,text,text,text,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_field_activity_observation(uuid,uuid,text,text,text,text,text,text,text,text,bigint)
  TO sw_game_command;

COMMIT;
