-- BP11 route decision evidence, linked atomically to the BP08 deployment writer.
-- BP02 owns road geometry; BP10 owns travel policy; this table stores only the
-- exact route assessment used to authorise a dispatch.
BEGIN;

CREATE TABLE sw_police.dispatch_route_assessment (
  assessment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
  incident_id integer NOT NULL REFERENCES sw_incident.incident(incident_id),
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  actor_ref text NOT NULL CHECK(actor_ref ~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})$'),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  release_id text NOT NULL,
  graph_version text NOT NULL,
  policy_ref text NOT NULL,
  policy_version integer NOT NULL CHECK(policy_version>0),
  mode text NOT NULL CHECK(mode IN ('pedestrian','motor_vehicle','bicycle')),
  origin_node_ref text NOT NULL,
  destination_node_ref text NOT NULL,
  route_edge_refs text[] NOT NULL DEFAULT '{}',
  route_leg_ticks bigint[] NOT NULL,
  total_ticks bigint NOT NULL CHECK(total_ticks>=0),
  evidence jsonb NOT NULL CHECK(jsonb_typeof(evidence)='object'),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX dispatch_route_assessment_history_idx
  ON sw_police.dispatch_route_assessment(deployment_id,effective_tick DESC,recorded_at DESC,assessment_id DESC);

CREATE FUNCTION sw_police.reject_dispatch_route_assessment_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP11 dispatch route assessments are append-only'; END
$guard$;

CREATE TRIGGER dispatch_route_assessment_append_only
BEFORE UPDATE OR DELETE ON sw_police.dispatch_route_assessment
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_route_assessment_mutation();

CREATE FUNCTION sw_police.record_dispatch_route_assessment(
  p_deployment_id uuid,
  p_incident_id integer,
  p_unit_id text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_route_evidence jsonb,
  p_idempotency_key text
) RETURNS TABLE(assessment_id uuid,total_ticks bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_incident,sw_runtime
AS $route$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_incident_ref text;
  v_existing sw_police.dispatch_route_assessment%ROWTYPE;
  v_total bigint;
  v_leg_total bigint;
  v_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 route assessment role denied';
  END IF;
  IF p_deployment_id IS NULL OR p_incident_id IS NULL OR p_incident_id<1
    OR p_unit_id IS NULL OR length(btrim(p_unit_id))=0
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_route_evidence IS NULL OR jsonb_typeof(p_route_evidence)<>'object'
    OR p_idempotency_key IS NULL
      OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 route assessment request';
  END IF;

  IF p_route_evidence->>'release_id' IS NULL
    OR p_route_evidence->>'graph_version' IS NULL
    OR p_route_evidence->>'policy_ref' IS NULL
    OR p_route_evidence->>'policy_version' IS NULL
    OR p_route_evidence->>'mode' IS NULL
    OR p_route_evidence->>'mode' NOT IN ('pedestrian','motor_vehicle','bicycle')
    OR p_route_evidence->>'origin_node_ref' IS NULL
    OR p_route_evidence->>'destination_node_ref' IS NULL
    OR p_route_evidence->>'feasible' IS DISTINCT FROM 'true'
    OR p_route_evidence->'route_edge_refs' IS NULL
    OR jsonb_typeof(p_route_evidence->'route_edge_refs')<>'array'
    OR p_route_evidence->'route_leg_ticks' IS NULL
    OR jsonb_typeof(p_route_evidence->'route_leg_ticks')<>'array'
    OR p_route_evidence->>'world_tick' IS NULL
    OR (p_route_evidence->>'world_tick')::bigint<>p_effective_tick
    OR p_route_evidence->>'total_ticks' IS NULL THEN
    RAISE EXCEPTION 'BP11 route evidence is incomplete or not tick-bound';
  END IF;

  v_total:=(p_route_evidence->>'total_ticks')::bigint;
  SELECT COALESCE(sum(value::bigint),0) INTO v_leg_total
  FROM jsonb_array_elements_text(p_route_evidence->'route_leg_ticks') AS t(value);
  IF v_total<0 OR v_leg_total<>v_total
    OR jsonb_array_length(p_route_evidence->'route_leg_ticks')<1 THEN
    RAISE EXCEPTION 'BP11 route leg ticks do not reconcile to total travel ticks';
  END IF;

  SELECT * INTO STRICT v_runtime FROM sw_runtime.state runtime
  WHERE runtime.singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
    OR v_runtime.world_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 route assessment requires the current running player-present tick';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP11:ROUTE:'||p_deployment_id::text,0));
  SELECT * INTO v_existing FROM sw_police.dispatch_route_assessment a
  WHERE a.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.deployment_id<>p_deployment_id
      OR v_existing.incident_id<>p_incident_id OR v_existing.unit_id<>p_unit_id
      OR v_existing.actor_ref<>p_actor_ref OR v_existing.effective_tick<>p_effective_tick
      OR v_existing.evidence<>p_route_evidence
      OR v_existing.idempotency_key<>p_idempotency_key THEN
      RAISE EXCEPTION 'BP11 route assessment idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.assessment_id,v_existing.total_ticks,true;
    RETURN;
  END IF;

  SELECT * INTO v_deployment FROM sw_police.unit_deployment d
  WHERE d.deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.unit_id<>p_unit_id
    OR v_deployment.start_tick<>p_effective_tick
    OR v_deployment.status NOT IN ('authorised','issued','acknowledged','mobilising','active') THEN
    RAISE EXCEPTION 'BP11 route assessment does not match an active deployment';
  END IF;
  SELECT i.incident_ref INTO STRICT v_incident_ref
  FROM sw_incident.incident i WHERE i.incident_id=p_incident_id;
  IF v_deployment.task_ref IS DISTINCT FROM v_incident_ref THEN
    RAISE EXCEPTION 'BP11 route assessment incident does not match deployment task';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_deployment_id AND e.event_kind='authorised'
      AND e.resulting_status='authorised'
      AND e.effective_tick=v_deployment.start_tick
  ) THEN
    RAISE EXCEPTION 'BP11 route assessment has no canonical deployment authorisation event';
  END IF;

  INSERT INTO sw_police.dispatch_route_assessment(
    deployment_id,incident_id,unit_id,actor_ref,effective_tick,
    release_id,graph_version,policy_ref,policy_version,mode,
    origin_node_ref,destination_node_ref,route_edge_refs,route_leg_ticks,
    total_ticks,evidence,idempotency_key
  ) VALUES (
    p_deployment_id,p_incident_id,p_unit_id,p_actor_ref,p_effective_tick,
    p_route_evidence->>'release_id',p_route_evidence->>'graph_version',
    p_route_evidence->>'policy_ref',(p_route_evidence->>'policy_version')::integer,
    p_route_evidence->>'mode',p_route_evidence->>'origin_node_ref',
    p_route_evidence->>'destination_node_ref',
    ARRAY(SELECT jsonb_array_elements_text(p_route_evidence->'route_edge_refs')),
    ARRAY(SELECT value::bigint FROM jsonb_array_elements_text(p_route_evidence->'route_leg_ticks') AS t(value)),
    v_total,p_route_evidence,p_idempotency_key
  ) RETURNING sw_police.dispatch_route_assessment.assessment_id INTO v_id;

  RETURN QUERY SELECT v_id,v_total,false;
END
$route$;

REVOKE ALL ON TABLE sw_police.dispatch_route_assessment FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON TABLE sw_police.dispatch_route_assessment
  FROM sw_game_command,sw_game_readonly;
GRANT SELECT ON TABLE sw_police.dispatch_route_assessment
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.record_dispatch_route_assessment(
  uuid,integer,text,text,bigint,jsonb,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_route_assessment(
  uuid,integer,text,text,bigint,jsonb,text
) TO sw_game_command;

COMMENT ON TABLE sw_police.dispatch_route_assessment IS
  'Append-only route decision evidence for a BP11 dispatch. BP02 geometry and BP10 policy remain authoritative; this stores only the assessed route/version/tick used for the deployment.';

COMMIT;
