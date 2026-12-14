-- BP11: unit-crew acknowledgement of the latest corrected route assessment.
-- The dispatch board exposes the latest unacknowledged route assessment as a
-- pending task update; one current assigned crew member acknowledges receipt.
-- BP02/BP10 continue to own route geometry and travel policy.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES (
  'DISPATCH_ROUTE_UPDATE_ACKNOWLEDGED',
  'Assigned unit crew acknowledges receipt of the latest corrected dispatch route'
)
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.dispatch_route_update_acknowledgement (
  acknowledgement_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id uuid NOT NULL REFERENCES sw_police.dispatch_route_assessment(assessment_id),
  deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  acknowledged_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(assessment_id,acknowledged_person_id)
);

CREATE FUNCTION sw_police.reject_dispatch_route_update_ack_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 route update acknowledgements are append-only';
END
$guard$;

CREATE TRIGGER dispatch_route_update_ack_append_only
BEFORE UPDATE OR DELETE ON sw_police.dispatch_route_update_acknowledgement
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_route_update_ack_mutation();

CREATE VIEW sw_police.dispatch_route_update_queue AS
SELECT
  a.assessment_id,
  d.deployment_id,
  d.unit_id,
  d.task_ref AS incident_ref,
  a.destination_node_ref,
  a.effective_tick,
  a.total_ticks,
  a.graph_version,
  a.policy_ref
FROM sw_police.dispatch_route_assessment a
JOIN sw_police.unit_deployment d USING(deployment_id)
WHERE d.status IN ('authorised','issued','acknowledged','mobilising','active')
  AND (
    SELECT count(*) FROM sw_police.dispatch_route_assessment history
    WHERE history.deployment_id=d.deployment_id
  )>1
  AND NOT EXISTS (
    SELECT 1
    FROM sw_police.dispatch_route_update_acknowledgement ack
    WHERE ack.assessment_id=a.assessment_id
  )
  AND a.assessment_id=(
    SELECT latest.assessment_id
    FROM sw_police.dispatch_route_assessment latest
    WHERE latest.deployment_id=d.deployment_id
    ORDER BY latest.effective_tick DESC,latest.recorded_at DESC,latest.assessment_id DESC
    LIMIT 1
  );

CREATE FUNCTION sw_police.acknowledge_dispatch_route_update(
  p_assessment_id uuid,
  p_actor_ref text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(acknowledgement_id uuid,assessment_id uuid,
                deployment_id uuid,unit_id text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime,sw_core
AS $ack$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_assessment sw_police.dispatch_route_assessment%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_existing sw_police.dispatch_route_update_acknowledgement%ROWTYPE;
  v_person_id integer;
  v_event_id bigint;
  v_ack_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 route update acknowledgement role denied';
  END IF;
  IF p_assessment_id IS NULL
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL
       OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid BP11 route update acknowledgement';
  END IF;
  v_person_id:=substring(p_actor_ref FROM 16)::integer;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('BP11:ROUTE-ACK:'||p_assessment_id::text||':'||v_person_id::text,0)
  );
  SELECT * INTO v_existing
  FROM sw_police.dispatch_route_update_acknowledgement ack
  WHERE ack.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.assessment_id<>p_assessment_id
       OR v_existing.acknowledged_person_id<>v_person_id
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 route update acknowledgement idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.acknowledgement_id,v_existing.assessment_id,
      v_existing.deployment_id,v_existing.unit_id,true;
    RETURN;
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.world_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 route update acknowledgement requires the current running player-present tick';
  END IF;

  SELECT * INTO v_assessment
  FROM sw_police.dispatch_route_assessment a
  WHERE a.assessment_id=p_assessment_id
  FOR SHARE;
  IF NOT FOUND
     OR (SELECT count(*) FROM sw_police.dispatch_route_assessment history
         WHERE history.deployment_id=v_assessment.deployment_id)<2
     OR NOT EXISTS (
    SELECT 1 FROM sw_police.dispatch_route_assessment latest
    WHERE latest.assessment_id=p_assessment_id
      AND latest.deployment_id=v_assessment.deployment_id
      AND latest.assessment_id=(
        SELECT current_route.assessment_id
        FROM sw_police.dispatch_route_assessment current_route
        WHERE current_route.deployment_id=latest.deployment_id
        ORDER BY current_route.effective_tick DESC,current_route.recorded_at DESC,
                 current_route.assessment_id DESC
        LIMIT 1
      )
  ) THEN
    RAISE EXCEPTION 'BP11 acknowledgement must refer to the latest route assessment';
  END IF;

  SELECT * INTO v_deployment
  FROM sw_police.unit_deployment d
  WHERE d.deployment_id=v_assessment.deployment_id
  FOR UPDATE;
  IF NOT FOUND OR v_deployment.unit_id<>v_assessment.unit_id
     OR v_deployment.status NOT IN ('authorised','issued','acknowledged','mobilising','active') THEN
    RAISE EXCEPTION 'BP11 route update acknowledgement requires the active assigned deployment';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.unit_deployment_member dm
    JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
    JOIN sw_police.personnel_service_current ps USING(personnel_id)
    JOIN sw_police.personnel personnel USING(personnel_id)
    JOIN sw_people.person person ON person.person_id=personnel.person_id
    WHERE dm.deployment_id=v_deployment.deployment_id
      AND dm.released_tick IS NULL
      AND m.unit_id=v_deployment.unit_id
      AND m.effective_from_tick<=p_effective_tick
      AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
      AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
      AND ps.service_state IN ('active','probationary')
      AND person.person_id=v_person_id
  ) THEN
    RAISE EXCEPTION 'BP11 route update must be acknowledged by a current member of the assigned unit crew';
  END IF;

  v_event_id:=sw_runtime.submit_event_work(
    'DISPATCH_ROUTE_UPDATE_ACKNOWLEDGED','police','bp11:dispatch:route-update-ack',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp11',
    p_source_ref,NULL,p_assessment_id,'police_operational',5
  );
  INSERT INTO sw_police.dispatch_route_update_acknowledgement(
    assessment_id,deployment_id,unit_id,acknowledged_person_id,effective_tick,
    actor_ref,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_assessment_id,v_deployment.deployment_id,v_deployment.unit_id,
    v_person_id,p_effective_tick,p_actor_ref,p_source_ref,v_event_id,p_idempotency_key
  ) RETURNING sw_police.dispatch_route_update_acknowledgement.acknowledgement_id INTO v_ack_id;

  RETURN QUERY SELECT v_ack_id,p_assessment_id,v_deployment.deployment_id,
    v_deployment.unit_id,false;
END
$ack$;

REVOKE ALL ON TABLE sw_police.dispatch_route_update_acknowledgement FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON TABLE sw_police.dispatch_route_update_acknowledgement
  FROM sw_game_command,sw_game_readonly;
GRANT SELECT ON TABLE sw_police.dispatch_route_update_acknowledgement
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON TABLE sw_police.dispatch_route_update_queue FROM PUBLIC;
GRANT SELECT ON TABLE sw_police.dispatch_route_update_queue TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint)
  TO sw_game_command;

COMMENT ON VIEW sw_police.dispatch_route_update_queue IS
 'Pending corrected-route task-board updates for active deployments. A current assigned crew member acknowledges receipt through the controlled BP11 writer.';
COMMENT ON TABLE sw_police.dispatch_route_update_acknowledgement IS
 'Append-only acknowledgement that an assigned unit crew member received the latest BP02/BP10 route correction for a BP08 deployment.';

COMMIT;
