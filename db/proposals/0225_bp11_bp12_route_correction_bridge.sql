-- BP11: append a corrected primary location in BP12 and its route assessment atomically.
-- BP12 owns incident-location history; BP02/BP10 own route geometry and policy.
-- This wrapper does not overwrite the prior location or route.
BEGIN;

CREATE FUNCTION sw_police.record_dispatch_route_correction(
  p_deployment_id uuid,
  p_incident_id integer,
  p_unit_id text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_route_evidence jsonb,
  p_location_ref text,
  p_location_type text,
  p_raw_description text,
  p_confidence text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS TABLE(location_id bigint,assessment_id uuid,total_ticks bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_incident,sw_runtime
AS $correction$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_location_id bigint;
  v_assessment_id uuid;
  v_total_ticks bigint;
  v_replayed boolean;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 route correction role denied';
  END IF;
  IF p_deployment_id IS NULL OR p_incident_id IS NULL OR p_incident_id<1
     OR p_unit_id IS NULL OR length(btrim(p_unit_id))=0
     OR p_actor_ref IS NULL
       OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})$'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_route_evidence IS NULL OR jsonb_typeof(p_route_evidence)<>'object'
     OR p_location_ref IS NULL OR length(btrim(p_location_ref))=0
     OR p_location_type NOT IN ('property','premises','road','landmark','public_space','raw','external')
     OR p_raw_description IS NULL OR length(btrim(p_raw_description))=0
     OR p_confidence NOT IN ('high','medium','low','unverified','unknown')
     OR p_source_ref IS NULL OR length(btrim(p_source_ref))=0
     OR p_idempotency_key IS NULL
       OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_route_evidence->>'destination_location_ref' IS DISTINCT FROM p_location_ref THEN
    RAISE EXCEPTION 'invalid BP11 corrected destination request';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.world_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 route correction requires the current running player-present tick';
  END IF;

  SELECT * INTO v_deployment
  FROM sw_police.unit_deployment d
  WHERE d.deployment_id=p_deployment_id
  FOR UPDATE;
  IF NOT FOUND OR v_deployment.unit_id<>p_unit_id
     OR v_deployment.deployment_type<>'incident'
     OR v_deployment.status NOT IN ('authorised','issued','acknowledged','mobilising','active') THEN
    RAISE EXCEPTION 'BP11 route correction requires the matching active incident deployment';
  END IF;
  IF v_deployment.task_ref IS DISTINCT FROM (
    SELECT i.incident_ref FROM sw_incident.incident i
    WHERE i.incident_id=p_incident_id
  ) THEN
    RAISE EXCEPTION 'BP11 corrected destination incident does not match deployment task';
  END IF;

  v_location_id:=sw_incident.add_incident_location(
    p_incident_id,'primary',p_location_type,p_location_ref,NULL,
    p_raw_description,p_confidence,p_actor_ref,v_deployment.authority_ref,
    p_source_ref,p_source_ref,
    'route-location:'||md5(p_idempotency_key)
  );

  SELECT assessment_id,total_ticks,replayed
  INTO STRICT v_assessment_id,v_total_ticks,v_replayed
  FROM sw_police.record_dispatch_route_assessment(
    p_deployment_id,p_incident_id,p_unit_id,p_actor_ref,
    p_effective_tick,p_route_evidence,p_idempotency_key
  );

  RETURN QUERY SELECT v_location_id,v_assessment_id,v_total_ticks,v_replayed;
END
$correction$;

REVOKE ALL ON FUNCTION sw_police.record_dispatch_route_correction(
  uuid,integer,text,text,bigint,jsonb,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_route_correction(
  uuid,integer,text,text,bigint,jsonb,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.record_dispatch_route_correction(
  uuid,integer,text,text,bigint,jsonb,text,text,text,text,text,text
) IS
 'Atomically appends a corrected BP12 primary incident location and a current feasible BP02/BP10 route assessment for an active BP08 deployment. Previous incident locations and route assessments remain unchanged.';

COMMIT;
