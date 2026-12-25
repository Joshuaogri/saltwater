-- BP10 explicit crew roll-call over BP08 deployment membership.
-- Attendance is recorded, never inferred from assignment or deployment status.
BEGIN;

CREATE TABLE sw_police.field_activity_attendance (
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  membership_id uuid NOT NULL REFERENCES sw_police.unit_membership(membership_id),
  attendance_status text NOT NULL CHECK(attendance_status IN ('present','absent','excused')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  last_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(field_activity_id,membership_id)
);
CREATE INDEX field_activity_attendance_status_idx
  ON sw_police.field_activity_attendance(field_activity_id,attendance_status);

CREATE TABLE sw_police.field_activity_attendance_event (
  attendance_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  membership_id uuid NOT NULL REFERENCES sw_police.unit_membership(membership_id),
  prior_status text CHECK(prior_status IS NULL OR prior_status IN ('present','absent','excused')),
  resulting_status text NOT NULL CHECK(resulting_status IN ('present','absent','excused')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE
);
CREATE INDEX field_activity_attendance_event_history_idx
  ON sw_police.field_activity_attendance_event(field_activity_id,membership_id,attendance_event_id);

CREATE FUNCTION sw_police.reject_field_activity_attendance_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp10$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new attendance event',TG_TABLE_NAME;
END
$bp10$;
CREATE TRIGGER field_activity_attendance_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_attendance_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_attendance_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_ATTENDANCE_RECORDED','Explicit field activity crew attendance recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_field_activity_attendance(
  p_field_activity_id uuid,
  p_membership_id uuid,
  p_attendance_status text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,membership_id uuid,attendance_status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_prior_status text;
  v_prior_tick bigint;
  v_existing sw_police.field_activity_attendance_event%ROWTYPE;
  v_event_id bigint;
  v_actor_assigned boolean;
  v_member_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL OR p_membership_id IS NULL
     OR p_attendance_status IS NULL OR p_attendance_status NOT IN ('present','absent','excused')
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity attendance request';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.field_activity_attendance_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.membership_id<>p_membership_id
       OR v_existing.resulting_status<>p_attendance_status
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field activity attendance idempotency key conflicts with prior record';
    END IF;
    RETURN QUERY SELECT p_field_activity_id,p_membership_id,
      v_existing.resulting_status,v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_activity FROM sw_police.field_activity
  WHERE field_activity.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND OR v_activity.status<>'en_route' THEN
    RAISE EXCEPTION 'crew attendance can only be recorded before field activity arrival';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity attendance requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick THEN
    RAISE EXCEPTION 'field activity attendance is earlier than the committed clock or departure';
  END IF;

  SELECT EXISTS(
    SELECT 1
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
    JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
    WHERE dm.deployment_id=v_activity.deployment_id
      AND dm.membership_id=p_membership_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
  ) INTO v_member_assigned;
  IF NOT v_member_assigned THEN
    RAISE EXCEPTION 'attendance subject is not an active member of this deployment crew';
  END IF;

  SELECT EXISTS(
    SELECT 1
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
    JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
    WHERE dm.deployment_id=v_activity.deployment_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
      AND p.person_id=substring(p_actor_ref from 16)::integer
  ) INTO v_actor_assigned;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'attendance recorder is not an active member of this deployment crew';
  END IF;

  SELECT a.attendance_status,a.effective_tick INTO v_prior_status,v_prior_tick
  FROM sw_police.field_activity_attendance AS a
  WHERE a.field_activity_id=p_field_activity_id AND a.membership_id=p_membership_id
  FOR UPDATE;
  IF v_prior_tick IS NOT NULL AND p_effective_tick<v_prior_tick THEN
    RAISE EXCEPTION 'attendance effective tick cannot move backwards';
  END IF;

  v_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_ATTENDANCE_RECORDED','police','bp10:field-activity:attendance',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );

  INSERT INTO sw_police.field_activity_attendance(
    field_activity_id,membership_id,attendance_status,effective_tick,
    actor_ref,reason,source_ref,last_event_id
  ) VALUES (
    p_field_activity_id,p_membership_id,p_attendance_status,p_effective_tick,
    p_actor_ref,p_reason,p_source_ref,v_event_id
  )
  ON CONFLICT ON CONSTRAINT field_activity_attendance_pkey DO UPDATE SET
    attendance_status=EXCLUDED.attendance_status,
    effective_tick=EXCLUDED.effective_tick,
    actor_ref=EXCLUDED.actor_ref,
    reason=EXCLUDED.reason,
    source_ref=EXCLUDED.source_ref,
    last_event_id=EXCLUDED.last_event_id,
    updated_at=now();

  INSERT INTO sw_police.field_activity_attendance_event(
    source_event_id,field_activity_id,membership_id,prior_status,resulting_status,
    effective_tick,actor_ref,reason,source_ref,idempotency_key
  ) VALUES (
    v_event_id,p_field_activity_id,p_membership_id,v_prior_status,p_attendance_status,
    p_effective_tick,p_actor_ref,p_reason,p_source_ref,p_idempotency_key
  );

  RETURN QUERY SELECT p_field_activity_id,p_membership_id,p_attendance_status,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.guard_field_activity_arrival_attendance()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp10$
DECLARE
  v_assigned_count integer;
  v_recorded_count integer;
  v_present_count integer;
  v_actor_present boolean;
  v_minimum_crew smallint;
BEGIN
  IF OLD.status='en_route' AND NEW.status='on_scene' THEN
    SELECT minimum_crew_size INTO STRICT v_minimum_crew
    FROM sw_police.unit_profile WHERE unit_id=(
      SELECT unit_id FROM sw_police.unit_deployment
      WHERE deployment_id=NEW.deployment_id
    );

    SELECT count(DISTINCT dm.membership_id)::integer,
           count(DISTINCT dm.membership_id) FILTER(WHERE a.membership_id IS NOT NULL)::integer,
           count(DISTINCT m.personnel_id) FILTER(WHERE a.attendance_status='present')::integer,
           coalesce(bool_or(a.attendance_status='present'
             AND p.person_id=substring(NEW.arrival_actor_ref from 16)::integer),false)
    INTO v_assigned_count,v_recorded_count,v_present_count,v_actor_present
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
    JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
    LEFT JOIN sw_police.field_activity_attendance a
      ON a.field_activity_id=NEW.field_activity_id AND a.membership_id=dm.membership_id
    WHERE dm.deployment_id=NEW.deployment_id
      AND dm.assigned_tick<=NEW.arrived_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>=NEW.arrived_tick)
      AND m.effective_from_tick<=NEW.arrived_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=NEW.arrived_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=NEW.arrived_tick)
      AND p.service_state IN ('active','probationary');

    IF v_assigned_count=0 OR v_recorded_count<>v_assigned_count THEN
      RAISE EXCEPTION 'crew attendance must be recorded for every active assigned member before arrival';
    END IF;
    IF v_present_count<v_minimum_crew THEN
      RAISE EXCEPTION 'field activity crew attendance is below minimum';
    END IF;
    IF NOT v_actor_present THEN
      RAISE EXCEPTION 'arriving officer must be recorded present in crew attendance';
    END IF;
  END IF;
  RETURN NEW;
END
$bp10$;
CREATE TRIGGER field_activity_arrival_requires_attendance
BEFORE UPDATE OF status ON sw_police.field_activity
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_field_activity_arrival_attendance();

REVOKE ALL ON TABLE sw_police.field_activity_attendance,
  sw_police.field_activity_attendance_event
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_field_activity_attendance(uuid,uuid,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_field_activity_attendance(uuid,uuid,text,text,text,text,text,bigint)
  TO sw_game_command;

COMMIT;
