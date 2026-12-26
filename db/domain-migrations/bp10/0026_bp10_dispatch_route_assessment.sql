BEGIN;
SET LOCAL ROLE sw_police_owner;
CREATE TABLE sw_police.dispatch_route_assessment (
 assessment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
 incident_id integer NOT NULL CHECK(incident_id>0),
 unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
 actor_ref text NOT NULL CHECK(actor_ref ~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 total_ticks bigint NOT NULL CHECK(total_ticks>=0),
 evidence jsonb NOT NULL CHECK(jsonb_typeof(evidence)='object'),
 idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
 recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX dispatch_route_assessment_history_idx ON sw_police.dispatch_route_assessment(deployment_id,effective_tick DESC,recorded_at DESC);
CREATE FUNCTION sw_police.reject_dispatch_route_assessment_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,sw_police
AS $bp10_route$ BEGIN RAISE EXCEPTION 'dispatch route assessments are append-only'; END $bp10_route$;
CREATE TRIGGER dispatch_route_assessment_append_only BEFORE UPDATE OR DELETE ON sw_police.dispatch_route_assessment
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_route_assessment_mutation();
CREATE FUNCTION sw_police.record_dispatch_route_assessment(
 p_deployment_id uuid,p_incident_id integer,p_unit_id text,p_actor_ref text,
 p_effective_tick bigint,p_evidence jsonb,p_idempotency_key text
) RETURNS TABLE(assessment_id uuid,total_ticks bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp10_route$
DECLARE
 v_tick bigint; v_state smallint; v_player_present boolean;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_prior sw_police.dispatch_route_assessment%ROWTYPE; v_total bigint;
BEGIN
 IF p_deployment_id IS NULL OR p_incident_id IS NULL OR p_incident_id<1
 OR p_unit_id IS NULL OR length(trim(p_unit_id))=0 OR p_actor_ref IS NULL
 OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 OR p_evidence IS NULL
 OR jsonb_typeof(p_evidence)<>'object' OR pg_column_size(p_evidence)>65536
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^dispatch-route:[a-f0-9]{40}$' THEN
  RAISE EXCEPTION 'invalid BP10 dispatch route assessment';
 END IF;
 IF p_evidence->>'feasible' IS DISTINCT FROM 'true'
 OR coalesce(p_evidence->>'world_tick','') !~ '^[0-9]+$'
 OR (p_evidence->>'world_tick')::bigint<>p_effective_tick
 OR coalesce(p_evidence->>'total_ticks','') !~ '^[0-9]+$'
 OR jsonb_typeof(p_evidence->'route_edge_refs') IS DISTINCT FROM 'array'
 OR jsonb_typeof(p_evidence->'route_leg_ticks') IS DISTINCT FROM 'array'
 OR jsonb_array_length(p_evidence->'route_edge_refs')<>jsonb_array_length(p_evidence->'route_leg_ticks')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(p_evidence->'route_leg_ticks') x WHERE x.value !~ '^[0-9]+$')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(p_evidence->'route_edge_refs') x WHERE length(trim(x.value))=0)
 OR EXISTS(SELECT 1 FROM unnest(ARRAY['release_id','graph_version','policy_ref','policy_version','mode','origin_node_ref','destination_node_ref']) k WHERE coalesce(p_evidence->>k,'')='') THEN
  RAISE EXCEPTION 'BP02/BP10 route evidence is incomplete or not feasible at the dispatch tick';
 END IF;
 v_total:=(p_evidence->>'total_ticks')::bigint;
 SELECT world_tick,state,player_present INTO v_tick,v_state,v_player_present
 FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
 IF v_tick IS NULL OR v_tick<>p_effective_tick OR v_state<>2 OR NOT v_player_present THEN
  RAISE EXCEPTION 'route evidence requires the current running player-present world tick';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment WHERE deployment_id=p_deployment_id FOR SHARE;
 IF NOT FOUND OR v_deployment.unit_id<>p_unit_id
 OR v_deployment.status NOT IN ('authorised','issued','acknowledged','mobilising','active','paused')
     OR v_deployment.start_tick>p_effective_tick THEN
  RAISE EXCEPTION 'route assessment must reference the matching active deployment';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_deployment_event e WHERE e.deployment_id=p_deployment_id AND e.event_kind='authorised' AND e.actor_ref=p_actor_ref) THEN
  RAISE EXCEPTION 'route assessment actor does not match deployment authorisation';
 END IF;
 SELECT a.* INTO v_prior FROM sw_police.dispatch_route_assessment a WHERE a.idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF (v_prior.deployment_id,v_prior.incident_id,v_prior.unit_id,v_prior.actor_ref,v_prior.effective_tick,v_prior.total_ticks,v_prior.evidence)
   IS DISTINCT FROM (p_deployment_id,p_incident_id,p_unit_id,p_actor_ref,p_effective_tick,v_total,p_evidence) THEN
   RAISE EXCEPTION 'route assessment idempotency key conflicts with prior evidence';
  END IF;
  RETURN QUERY SELECT v_prior.assessment_id,v_prior.total_ticks,true; RETURN;
 END IF;
 INSERT INTO sw_police.dispatch_route_assessment(deployment_id,incident_id,unit_id,actor_ref,effective_tick,total_ticks,evidence,idempotency_key)
 VALUES(p_deployment_id,p_incident_id,p_unit_id,p_actor_ref,p_effective_tick,v_total,p_evidence,p_idempotency_key)
 RETURNING dispatch_route_assessment.assessment_id,dispatch_route_assessment.total_ticks INTO assessment_id,total_ticks;
 replayed:=false; RETURN NEXT;
END
$bp10_route$;
REVOKE ALL ON TABLE sw_police.dispatch_route_assessment FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON TABLE sw_police.dispatch_route_assessment TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text) TO sw_game_command;
COMMIT;
),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 total_ticks bigint NOT NULL CHECK(total_ticks>=0),
 evidence jsonb NOT NULL CHECK(jsonb_typeof(evidence)='object'),
 idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
 recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX dispatch_route_assessment_deployment_tick_idx ON sw_police.dispatch_route_assessment(deployment_id,effective_tick DESC,recorded_at DESC);
CREATE FUNCTION sw_police.reject_dispatch_route_assessment_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,sw_police
AS $bp10_route$ BEGIN RAISE EXCEPTION 'dispatch route assessments are append-only'; END $bp10_route$;
CREATE TRIGGER dispatch_route_assessment_immutable BEFORE UPDATE OR DELETE ON sw_police.dispatch_route_assessment
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_route_assessment_mutation();
CREATE FUNCTION sw_police.record_dispatch_route_assessment(
 p_deployment_id uuid,p_incident_id integer,p_unit_id text,p_actor_ref text,
 p_effective_tick bigint,p_evidence jsonb,p_idempotency_key text
) RETURNS TABLE(assessment_id uuid,total_ticks bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp10_route$
DECLARE
 v_tick bigint; v_state smallint; v_player_present boolean;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_prior sw_police.dispatch_route_assessment%ROWTYPE; v_total bigint;
BEGIN
 IF p_deployment_id IS NULL OR p_incident_id IS NULL OR p_incident_id<1
 OR p_unit_id IS NULL OR length(trim(p_unit_id))=0 OR p_actor_ref IS NULL
 OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 OR p_evidence IS NULL
 OR jsonb_typeof(p_evidence)<>'object' OR pg_column_size(p_evidence)>65536
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^dispatch-route:[a-f0-9]{40}$' THEN
  RAISE EXCEPTION 'invalid BP10 dispatch route assessment';
 END IF;
 IF p_evidence->>'feasible' IS DISTINCT FROM 'true'
 OR coalesce(p_evidence->>'world_tick','') !~ '^[0-9]+$'
 OR (p_evidence->>'world_tick')::bigint<>p_effective_tick
 OR coalesce(p_evidence->>'total_ticks','') !~ '^[0-9]+$'
 OR jsonb_typeof(p_evidence->'route_edge_refs') IS DISTINCT FROM 'array'
 OR jsonb_typeof(p_evidence->'route_leg_ticks') IS DISTINCT FROM 'array'
 OR jsonb_array_length(p_evidence->'route_edge_refs')<>jsonb_array_length(p_evidence->'route_leg_ticks')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(p_evidence->'route_leg_ticks') x WHERE x.value !~ '^[0-9]+$')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(p_evidence->'route_edge_refs') x WHERE length(trim(x.value))=0)
 OR EXISTS(SELECT 1 FROM unnest(ARRAY['release_id','graph_version','policy_ref','policy_version','mode','origin_node_ref','destination_node_ref']) k WHERE coalesce(p_evidence->>k,'')='') THEN
  RAISE EXCEPTION 'BP02/BP10 route evidence is incomplete or not feasible at the dispatch tick';
 END IF;
 v_total:=(p_evidence->>'total_ticks')::bigint;
 SELECT world_tick,state,player_present INTO v_tick,v_state,v_player_present
 FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
 IF v_tick IS NULL OR v_tick<>p_effective_tick OR v_state<>2 OR NOT v_player_present THEN
  RAISE EXCEPTION 'route evidence requires the current running player-present world tick';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment WHERE deployment_id=p_deployment_id FOR SHARE;
 IF NOT FOUND OR v_deployment.unit_id<>p_unit_id
 OR v_deployment.status NOT IN ('authorised','issued','acknowledged','mobilising','active','paused') THEN
  RAISE EXCEPTION 'route assessment must reference the matching active deployment';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_deployment_event e WHERE e.deployment_id=p_deployment_id AND e.event_kind='authorised' AND e.actor_ref=p_actor_ref) THEN
  RAISE EXCEPTION 'route assessment actor does not match deployment authorisation';
 END IF;
 SELECT * INTO v_prior FROM sw_police.dispatch_route_assessment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF (v_prior.deployment_id,v_prior.incident_id,v_prior.unit_id,v_prior.actor_ref,v_prior.effective_tick,v_prior.total_ticks,v_prior.evidence)
   IS DISTINCT FROM (p_deployment_id,p_incident_id,p_unit_id,p_actor_ref,p_effective_tick,v_total,p_evidence) THEN
   RAISE EXCEPTION 'route assessment idempotency key conflicts with prior evidence';
  END IF;
  RETURN QUERY SELECT v_prior.assessment_id,v_prior.total_ticks,true; RETURN;
 END IF;
 INSERT INTO sw_police.dispatch_route_assessment(deployment_id,incident_id,unit_id,actor_ref,effective_tick,total_ticks,evidence,idempotency_key)
 VALUES(p_deployment_id,p_incident_id,p_unit_id,p_actor_ref,p_effective_tick,v_total,p_evidence,p_idempotency_key)
 RETURNING dispatch_route_assessment.assessment_id,dispatch_route_assessment.total_ticks INTO assessment_id,total_ticks;
 replayed:=false; RETURN NEXT;
END
$bp10_route$;
REVOKE ALL ON TABLE sw_police.dispatch_route_assessment FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON TABLE sw_police.dispatch_route_assessment TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text) TO sw_game_command;
COMMIT;
