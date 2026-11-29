-- BP10 append-only movement checkpoints over existing location references.
-- No coordinates, GPS stream, road graph or duplicate geography records are created.
BEGIN;

CREATE TABLE sw_police.field_activity_movement_event (
  movement_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  sequence_no integer NOT NULL CHECK(sequence_no>0),
  from_location_ref text NOT NULL CHECK(length(trim(from_location_ref)) BETWEEN 1 AND 200),
  to_location_ref text NOT NULL CHECK(length(trim(to_location_ref)) BETWEEN 1 AND 200),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 500),
  source_ref text NOT NULL CHECK(length(trim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE,
  UNIQUE(field_activity_id,sequence_no),
  CHECK(from_location_ref<>to_location_ref)
);
CREATE INDEX field_activity_movement_history_idx
  ON sw_police.field_activity_movement_event(field_activity_id,sequence_no);

CREATE TRIGGER field_activity_movement_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_movement_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_MOVEMENT_CHECKPOINT','Police field activity movement checkpoint recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_field_activity_movement(
  p_field_activity_id uuid,
  p_from_location_ref text,
  p_to_location_ref text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(field_activity_id uuid,movement_event_id bigint,sequence_no integer,
                from_location_ref text,to_location_ref text,effective_tick bigint,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.field_activity_movement_event%ROWTYPE;
  v_current_location text;
  v_sequence integer;
  v_event_id bigint;
  v_movement_id bigint;
  v_actor_present boolean;
BEGIN
  IF p_field_activity_id IS NULL
     OR p_from_location_ref IS NULL OR length(trim(p_from_location_ref))=0 OR length(p_from_location_ref)>200
     OR p_to_location_ref IS NULL OR length(trim(p_to_location_ref))=0 OR length(p_to_location_ref)>200
     OR p_from_location_ref=p_to_location_ref
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity movement request';
  END IF;

  SELECT * INTO v_existing FROM sw_police.field_activity_movement_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.from_location_ref<>p_from_location_ref
       OR v_existing.to_location_ref<>p_to_location_ref
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'field activity movement idempotency key conflicts with prior record';
    END IF;
    RETURN QUERY SELECT v_existing.field_activity_id,v_existing.movement_event_id,
      v_existing.sequence_no,v_existing.from_location_ref,v_existing.to_location_ref,
      v_existing.effective_tick,v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT fa.* INTO v_activity FROM sw_police.field_activity AS fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND OR v_activity.status<>'en_route' THEN
    RAISE EXCEPTION 'movement checkpoint requires an en-route field activity';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity movement requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick THEN
    RAISE EXCEPTION 'field activity movement is earlier than the committed clock or departure';
  END IF;

  SELECT me.to_location_ref INTO v_current_location
  FROM sw_police.field_activity_movement_event AS me
  WHERE me.field_activity_id=p_field_activity_id
  ORDER BY me.sequence_no DESC LIMIT 1;
  v_current_location:=coalesce(v_current_location,v_activity.start_location_ref);
  IF v_current_location IS NULL OR v_current_location<>p_from_location_ref THEN
    RAISE EXCEPTION 'movement checkpoint does not continue from the recorded current location';
  END IF;

  SELECT coalesce(max(me.sequence_no),0)+1 INTO v_sequence
  FROM sw_police.field_activity_movement_event AS me
  WHERE me.field_activity_id=p_field_activity_id;
  IF EXISTS (
    SELECT 1 FROM sw_police.field_activity_movement_event AS me
    WHERE me.field_activity_id=p_field_activity_id
      AND me.effective_tick>p_effective_tick
  ) THEN
    RAISE EXCEPTION 'movement checkpoint tick cannot move backwards';
  END IF;

  SELECT EXISTS(
    SELECT 1
    FROM sw_police.unit_deployment_member AS dm
    JOIN sw_police.unit_membership AS m ON m.membership_id=dm.membership_id
    JOIN sw_police.personnel_service_current AS p ON p.personnel_id=m.personnel_id
    JOIN sw_police.field_activity_attendance AS a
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
    RAISE EXCEPTION 'movement actor must be an active assigned crew member recorded present';
  END IF;

  v_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_MOVEMENT_CHECKPOINT','police','bp10:field-activity:movement',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );

  INSERT INTO sw_police.field_activity_movement_event AS inserted_movement(
    source_event_id,field_activity_id,sequence_no,from_location_ref,to_location_ref,
    effective_tick,actor_ref,authority_ref,reason,source_ref,idempotency_key
  ) VALUES (
    v_event_id,p_field_activity_id,v_sequence,p_from_location_ref,p_to_location_ref,
    p_effective_tick,p_actor_ref,v_activity.authority_ref,p_reason,p_source_ref,p_idempotency_key
  ) RETURNING inserted_movement.movement_event_id INTO v_movement_id;

  RETURN QUERY SELECT p_field_activity_id,v_movement_id,v_sequence,
    p_from_location_ref,p_to_location_ref,p_effective_tick,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.guard_field_activity_arrival_movement_continuity()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp10$
DECLARE
  v_last_location text;
BEGIN
  IF OLD.status='en_route' AND NEW.status='on_scene' THEN
    SELECT me.to_location_ref INTO v_last_location
    FROM sw_police.field_activity_movement_event AS me
    WHERE me.field_activity_id=NEW.field_activity_id
    ORDER BY me.sequence_no DESC LIMIT 1;
    IF v_last_location IS NOT NULL AND NEW.arrival_location_ref IS DISTINCT FROM v_last_location THEN
      RAISE EXCEPTION 'field activity arrival location does not match the last movement checkpoint';
    END IF;
  END IF;
  RETURN NEW;
END
$bp10$;
CREATE TRIGGER field_activity_arrival_movement_continuity
BEFORE UPDATE OF status ON sw_police.field_activity
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_field_activity_arrival_movement_continuity();

REVOKE ALL ON TABLE sw_police.field_activity_movement_event
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_field_activity_movement(uuid,text,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_field_activity_movement(uuid,text,text,text,text,text,text,bigint)
  TO sw_game_command;

COMMIT;
