-- BP10 explicit, two-sided field-activity handover between active BP11 deployments.
-- BP08/BP11 deployment authority remains unchanged; this records acceptance of
-- operational responsibility and closes the outgoing BP10 field activity.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_HANDED_OVER','Police field activity responsibility accepted by a receiving deployment')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.field_activity_handover (
  handover_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  field_activity_id uuid NOT NULL UNIQUE
    REFERENCES sw_police.field_activity(field_activity_id),
  releasing_deployment_id uuid NOT NULL
    REFERENCES sw_police.unit_deployment(deployment_id),
  receiving_deployment_id uuid NOT NULL
    REFERENCES sw_police.unit_deployment(deployment_id),
  releasing_actor_ref text NOT NULL
    CHECK(releasing_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  accepting_actor_ref text NOT NULL
    CHECK(accepting_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  location_ref text NOT NULL CHECK(length(btrim(location_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 128),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(releasing_deployment_id<>receiving_deployment_id),
  CHECK(releasing_actor_ref<>accepting_actor_ref)
);

CREATE INDEX field_activity_handover_receiving_idx
  ON sw_police.field_activity_handover(receiving_deployment_id,effective_tick);

CREATE FUNCTION sw_police.accept_field_activity_handover(
  p_field_activity_id uuid,
  p_receiving_deployment_id uuid,
  p_releasing_actor_ref text,
  p_accepting_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(handover_id uuid,field_activity_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10_handover$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_from sw_police.unit_deployment%ROWTYPE;
  v_to sw_police.unit_deployment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.field_activity_handover%ROWTYPE;
  v_event_id bigint;
  v_handover_id uuid;
  v_releasing_member boolean;
  v_accepting_member boolean;
BEGIN
  IF p_field_activity_id IS NULL OR p_receiving_deployment_id IS NULL
     OR p_releasing_actor_ref IS NULL OR p_releasing_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_accepting_actor_ref IS NULL OR p_accepting_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_releasing_actor_ref=p_accepting_actor_ref
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid field-activity handover request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP10:HANDOVER:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_police.field_activity_handover
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.receiving_deployment_id<>p_receiving_deployment_id
       OR v_existing.releasing_actor_ref<>p_releasing_actor_ref
       OR v_existing.accepting_actor_ref<>p_accepting_actor_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'handover idempotency key conflicts with the original request';
    END IF;
    RETURN QUERY SELECT v_existing.handover_id,v_existing.field_activity_id,
      'handed_over'::text,v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'field-activity handover requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'handover effective tick is behind the committed world clock';
  END IF;

  SELECT * INTO v_activity FROM sw_police.field_activity fa
  WHERE fa.field_activity_id=p_field_activity_id FOR UPDATE;
  IF NOT FOUND OR v_activity.status<>'on_scene'
     OR v_activity.arrival_location_ref IS NULL THEN
    RAISE EXCEPTION 'only an on-scene field activity can be handed over';
  END IF;
  IF p_effective_tick<v_activity.arrived_tick THEN
    RAISE EXCEPTION 'handover cannot predate the recorded arrival';
  END IF;

  SELECT * INTO v_from FROM sw_police.unit_deployment
  WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
  SELECT * INTO v_to FROM sw_police.unit_deployment
  WHERE deployment_id=p_receiving_deployment_id FOR UPDATE;
  IF v_from.status<>'active' OR v_to.status<>'active'
     OR v_from.deployment_id=v_to.deployment_id
     OR v_from.unit_id=v_to.unit_id
     OR v_from.task_ref IS NULL
     OR v_from.task_ref IS DISTINCT FROM v_to.task_ref
     OR v_from.deployment_type<>v_to.deployment_type THEN
    RAISE EXCEPTION 'handover requires a distinct active receiving deployment for the same task and deployment type';
  END IF;

  SELECT EXISTS(
    SELECT 1 FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m USING(membership_id)
    JOIN sw_police.personnel_service_current p USING(personnel_id)
    WHERE dm.deployment_id=v_from.deployment_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
      AND p.person_id=substring(p_releasing_actor_ref from 16)::integer
  ) INTO v_releasing_member;
  SELECT EXISTS(
    SELECT 1 FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m USING(membership_id)
    JOIN sw_police.personnel_service_current p USING(personnel_id)
    WHERE dm.deployment_id=v_to.deployment_id
      AND dm.assigned_tick<=p_effective_tick
      AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
      AND m.effective_from_tick<=p_effective_tick
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND p.service_state IN ('active','probationary')
      AND p.person_id=substring(p_accepting_actor_ref from 16)::integer
  ) INTO v_accepting_member;
  IF NOT v_releasing_member OR NOT v_accepting_member THEN
    RAISE EXCEPTION 'handover requires an active crew member from each deployment';
  END IF;

  v_event_id:=sw_runtime.submit_event_work(
    'FIELD_ACTIVITY_HANDED_OVER','police','bp10:field-activity:handover',1,1,
    p_effective_tick,0,p_idempotency_key,p_accepting_actor_ref,'bp10',
    p_source_ref,NULL,p_field_activity_id,'police_operational',5
  );
  v_handover_id:=gen_random_uuid();

  INSERT INTO sw_police.field_activity_handover(
    handover_id,field_activity_id,releasing_deployment_id,receiving_deployment_id,
    releasing_actor_ref,accepting_actor_ref,effective_tick,location_ref,reason,
    source_ref,idempotency_key,source_event_id
  ) VALUES (
    v_handover_id,p_field_activity_id,v_from.deployment_id,v_to.deployment_id,
    p_releasing_actor_ref,p_accepting_actor_ref,p_effective_tick,
    v_activity.arrival_location_ref,p_reason,p_source_ref,p_idempotency_key,v_event_id
  );

  UPDATE sw_police.field_activity AS fa
  SET status='handed_over',completed_tick=p_effective_tick,completion_event_id=v_event_id
  WHERE fa.field_activity_id=p_field_activity_id;

  INSERT INTO sw_police.field_activity_event(
    field_activity_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,location_ref,reason,source_ref
  ) VALUES (
    p_field_activity_id,v_event_id,'completed','on_scene','handed_over',
    p_effective_tick,p_accepting_actor_ref,v_activity.arrival_location_ref,
    p_reason,p_source_ref
  );

  RETURN QUERY SELECT v_handover_id,p_field_activity_id,'handed_over'::text,v_event_id;
END
$bp10_handover$;

REVOKE ALL ON TABLE sw_police.field_activity_handover FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON TABLE sw_police.field_activity_handover TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.accept_field_activity_handover(
  uuid,uuid,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.accept_field_activity_handover(
  uuid,uuid,text,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON TABLE sw_police.field_activity_handover IS
  'Append-only accepted transfer of an on-scene BP10 activity between two active BP11 deployments. Records releasing and accepting crew members; does not merge deployment, roster assignment or attendance records.';
COMMENT ON FUNCTION sw_police.accept_field_activity_handover(
  uuid,uuid,text,text,text,text,text,bigint
) IS
  'Two-sided BP10 handover acceptance. Requires active source and receiving BP11 deployments for the same task/type, active crew members on both, and a running player-present simulation. Closes the outgoing field activity as handed_over without changing either deployment status or attendance evidence.';
COMMIT;
