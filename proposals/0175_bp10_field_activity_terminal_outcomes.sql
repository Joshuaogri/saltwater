-- BP10 controlled cancellation and unable-to-complete outcomes for field activities.
-- BP08 remains deployment authority; BP12 incident ownership is unchanged.
-- Proposal only: not applied to Neon; acceptance tests remain deferred.
BEGIN;

ALTER TABLE sw_police.field_activity
  ADD COLUMN terminal_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
  ADD COLUMN terminal_idempotency_key text UNIQUE,
  ADD COLUMN terminal_source_ref text,
  ADD COLUMN terminal_actor_ref text;

ALTER TABLE sw_police.field_activity_event
  DROP CONSTRAINT field_activity_event_event_kind_check;
ALTER TABLE sw_police.field_activity_event
  ADD CONSTRAINT field_activity_event_event_kind_check
  CHECK(event_kind IN ('started','arrived','completed','cancelled','unable'));

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_CANCELLED','Police field activity cancelled with reason'),
 ('FIELD_ACTIVITY_UNABLE','Police field activity unable to complete')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.terminate_field_activity(
  p_field_activity_id uuid,
  p_outcome text,
  p_actor_ref text,
  p_reason text,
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
  v_event_code text;
  v_crew_count integer;
  v_actor_assigned boolean;
BEGIN
  IF p_field_activity_id IS NULL
     OR p_outcome IS NULL OR p_outcome NOT IN ('cancelled','unable')
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL
        OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field activity termination request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:FIELD:TERMINATE:'||p_idempotency_key,0));
  SELECT fa.* INTO v_activity
  FROM sw_police.field_activity fa
  WHERE fa.field_activity_id=p_field_activity_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'field activity not found'; END IF;

  IF v_activity.terminal_event_id IS NOT NULL THEN
    IF v_activity.status<>p_outcome
       OR v_activity.terminal_idempotency_key<>p_idempotency_key
       OR v_activity.terminal_source_ref<>p_source_ref
       OR v_activity.terminal_actor_ref<>p_actor_ref
       OR v_activity.completed_tick<>p_effective_tick
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.field_activity_event e
         WHERE e.field_activity_id=p_field_activity_id
           AND e.event_kind=p_outcome AND e.reason=p_reason
           AND e.source_ref=p_source_ref AND e.actor_ref=p_actor_ref
       ) THEN
      RAISE EXCEPTION 'field activity already has a different terminal outcome';
    END IF;
    RETURN QUERY SELECT p_field_activity_id,v_activity.status,v_activity.terminal_event_id;
    RETURN;
  END IF;

  IF v_activity.status NOT IN ('en_route','on_scene') THEN
    RAISE EXCEPTION 'only an active field activity can be cancelled or marked unable';
  END IF;

  SELECT * INTO v_runtime
  FROM sw_runtime.state
  WHERE singleton=1
  FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field activity termination requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick
     OR p_effective_tick<v_activity.started_tick
     OR (v_activity.arrived_tick IS NOT NULL AND p_effective_tick<v_activity.arrived_tick) THEN
    RAISE EXCEPTION 'termination time precedes committed clock or activity chronology';
  END IF;

  SELECT * INTO v_deployment
  FROM sw_police.unit_deployment
  WHERE deployment_id=v_activity.deployment_id
  FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'active' THEN RAISE EXCEPTION 'linked BP08 deployment is not active'; END IF;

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
  IF v_crew_count < (
    SELECT minimum_crew_size FROM sw_police.unit_profile
    WHERE unit_id=v_deployment.unit_id
  ) THEN
    RAISE EXCEPTION 'field activity deployment crew is below minimum or no longer eligible';
  END IF;
  IF NOT v_actor_assigned THEN
    RAISE EXCEPTION 'termination actor is not assigned to deployment crew';
  END IF;

  v_event_code:=CASE p_outcome
    WHEN 'cancelled' THEN 'FIELD_ACTIVITY_CANCELLED'
    ELSE 'FIELD_ACTIVITY_UNABLE'
  END;
  v_event_id:=sw_runtime.submit_event_work(
    v_event_code,'police','bp10:field-activity:terminate',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );

  UPDATE sw_police.field_activity fa
  SET status=p_outcome,
      completed_tick=p_effective_tick,
      terminal_event_id=v_event_id,
      terminal_idempotency_key=p_idempotency_key,
      terminal_source_ref=p_source_ref,
      terminal_actor_ref=p_actor_ref
  WHERE fa.field_activity_id=p_field_activity_id;

  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,p_outcome,v_activity.status,p_outcome,
    p_effective_tick,p_actor_ref,
    coalesce(v_activity.arrival_location_ref,v_activity.start_location_ref),
    p_reason,p_source_ref
  );

  RETURN QUERY SELECT p_field_activity_id,p_outcome,v_event_id;
END
$bp10$;

REVOKE ALL ON FUNCTION sw_police.terminate_field_activity(uuid,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.terminate_field_activity(uuid,text,text,text,text,text,bigint)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.terminate_field_activity(uuid,text,text,text,text,text,bigint) IS
 'Records an attributable cancellation or unable-to-complete outcome for an active BP10 field activity. Does not close BP08 deployment or BP12 incident.';

COMMIT;
