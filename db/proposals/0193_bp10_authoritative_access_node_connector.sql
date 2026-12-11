-- BP10 authoritative access-point to BP02 road-node connector.
-- This is an evidence-gated bridge, not a geometry inference or access grant.
BEGIN;

CREATE TABLE sw_police.patrol_access_node_connector (
  connector_id uuid PRIMARY KEY,
  access_point_source_id text NOT NULL,
  road_node_source_id text NOT NULL,
  geography_release_id text NOT NULL,
  physical_access_state text NOT NULL CHECK (
    physical_access_state IN ('unverified','verified_pass','verified_fail')
  ),
  legal_access_state text NOT NULL CHECK (
    legal_access_state IN ('unverified','authorised','prohibited')
  ),
  review_state text NOT NULL CHECK (
    review_state IN ('proposed','approved','rejected','superseded')
  ),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick>=0),
  effective_to_tick bigint,
  evidence_ref text NOT NULL CHECK(length(btrim(evidence_ref)) BETWEEN 3 AND 200),
  approval_ref text NOT NULL CHECK(length(btrim(approval_ref)) BETWEEN 3 AND 200),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  created_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE,
  CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick),
  CHECK(review_state<>'approved' OR (
    physical_access_state='verified_pass'
    AND legal_access_state='authorised'
  ))
);

CREATE UNIQUE INDEX patrol_access_node_one_approved_current
  ON sw_police.patrol_access_node_connector(access_point_source_id)
  WHERE review_state='approved' AND effective_to_tick IS NULL;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PATROL_ACCESS_NODE_CONNECTOR_REGISTERED','Reviewed BP02 access point linked to a canonical road node')
ON CONFLICT(event_code) DO NOTHING;

-- Keep this connector's audit protection self-contained. Do not require the
-- wider BP10 field-activity subsystem merely to make this table append-only.
CREATE FUNCTION sw_police.reject_patrol_access_node_connector_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $connector_immutable$
BEGIN
  RAISE EXCEPTION 'patrol_access_node_connector is append-only; register a superseding connector instead';
END
$connector_immutable$;

CREATE TRIGGER patrol_access_node_connector_immutable
BEFORE UPDATE OR DELETE ON sw_police.patrol_access_node_connector
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_patrol_access_node_connector_mutation();

CREATE FUNCTION sw_police.register_patrol_access_node_connector(
  p_connector_id uuid,p_access_point_source_id text,p_road_node_source_id text,
  p_effective_from_tick bigint,p_evidence_ref text,p_approval_ref text,
  p_source_ref text,p_idempotency_key text
) RETURNS TABLE(connector_id uuid,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_core,sw_runtime,sw_governance
AS $register_access_connector$
DECLARE
  v_tick bigint;
  v_release text;
  v_event_id bigint;
  v_approver_ref text;
  v_existing sw_police.patrol_access_node_connector%ROWTYPE;
BEGIN
  IF p_connector_id IS NULL
     OR length(btrim(coalesce(p_access_point_source_id,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_road_node_source_id,''))) NOT BETWEEN 1 AND 200
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_approval_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128 THEN
    RAISE EXCEPTION 'access connector registration requires reviewed source, approval and idempotency references';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(
    'BP10:ACCESS_NODE_CONNECTOR:'||p_access_point_source_id,10193
  ));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_from_tick<>v_tick THEN
    RAISE EXCEPTION 'access connector must take effect at the current committed simulation tick';
  END IF;
  SELECT release_id INTO STRICT v_release
  FROM sw_geo.bp02_release
  WHERE release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
    AND gameplay_release_accepted;
  IF NOT EXISTS(SELECT 1 FROM sw_geo.bp02_access_point WHERE source_id=p_access_point_source_id)
     OR NOT EXISTS(SELECT 1 FROM sw_geo.bp02_node WHERE source_id=p_road_node_source_id) THEN
    RAISE EXCEPTION 'access connector endpoints must both exist in the accepted BP02 release';
  END IF;
  SELECT gd.approver_ref INTO v_approver_ref
  FROM sw_governance.governance_decision gd
  JOIN sw_governance.authority_grant ag USING(authority_grant_id)
  WHERE gd.decision_id=p_approval_ref
    AND gd.decision_class='patrol_access_node_connector'
    AND gd.decision_status='approved'
    AND gd.scope_kind='access_point'
    AND gd.scope_ref=p_access_point_source_id
    AND gd.effective_tick<=v_tick
    AND (gd.expires_tick IS NULL OR gd.expires_tick>v_tick)
    AND gd.conditions->>'evidence_ref'=p_evidence_ref
    AND gd.conditions->>'physical_access_state'='verified_pass'
    AND gd.conditions->>'legal_access_state'='authorised'
    AND gd.approver_ref=ag.recipient_ref
    AND ag.permitted_action='approve_patrol_access_node_connector'
    AND ag.scope_kind='access_point'
    AND ag.scope_ref=p_access_point_source_id
    AND ag.effective_from_tick<=v_tick
    AND (ag.effective_to_tick IS NULL OR ag.effective_to_tick>v_tick)
    AND NOT EXISTS (
      SELECT 1 FROM (
        SELECT age.event_kind
        FROM sw_governance.authority_grant_event age
        WHERE age.authority_grant_id=ag.authority_grant_id
          AND age.effective_tick<=v_tick
        ORDER BY age.effective_tick DESC,age.authority_grant_event_id DESC
        LIMIT 1
      ) latest_event
      WHERE latest_event.event_kind IN ('suspended','revoked')
    );
  IF v_approver_ref IS NULL THEN
    RAISE EXCEPTION 'connector requires a current BP30 approval backed by verified physical and authorised legal access evidence';
  END IF;
  SELECT * INTO v_existing FROM sw_police.patrol_access_node_connector
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.connector_id<>p_connector_id
       OR v_existing.access_point_source_id<>p_access_point_source_id
       OR v_existing.road_node_source_id<>p_road_node_source_id
       OR v_existing.evidence_ref<>p_evidence_ref
       OR v_existing.approval_ref<>p_approval_ref
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_from_tick<>p_effective_from_tick THEN
      RAISE EXCEPTION 'access connector idempotency key conflicts with the original reviewed mapping';
    END IF;
    RETURN QUERY SELECT v_existing.connector_id,v_existing.created_event_id;
    RETURN;
  END IF;
  v_event_id:=sw_runtime.submit_event_work(
    'PATROL_ACCESS_NODE_CONNECTOR_REGISTERED','police','bp10:access-node-connector',1,1,
    v_tick,0,p_idempotency_key,v_approver_ref,'bp10',
    p_source_ref,NULL,p_connector_id,'police_operational',5
  );
  INSERT INTO sw_police.patrol_access_node_connector(
    connector_id,access_point_source_id,road_node_source_id,geography_release_id,
    physical_access_state,legal_access_state,review_state,effective_from_tick,
    evidence_ref,approval_ref,source_ref,created_event_id,idempotency_key
  ) VALUES (
    p_connector_id,p_access_point_source_id,p_road_node_source_id,v_release,
    'verified_pass','authorised','approved',v_tick,p_evidence_ref,p_approval_ref,
    p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_connector_id,v_event_id;
END
$register_access_connector$;

CREATE FUNCTION sw_police.resolve_patrol_access_node(
  p_access_point_source_id text,
  p_effective_tick bigint
) RETURNS TABLE(
  access_point_source_id text,
  road_node_source_id text,
  geography_release_id text,
  connector_id uuid,
  evidence_ref text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime
AS $bp10$
DECLARE
  v_release text;
  v_matches integer;
BEGIN
  IF p_access_point_source_id IS NULL OR length(btrim(p_access_point_source_id))=0
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'a canonical access-point identity and non-negative tick are required';
  END IF;

  SELECT release_id INTO v_release
  FROM sw_geo.bp02_release
  WHERE release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1';
  IF v_release IS NULL THEN
    RAISE EXCEPTION 'canonical BP02 operational geography release is unavailable';
  END IF;

  SELECT count(*) INTO v_matches
  FROM sw_police.patrol_access_node_connector c
  JOIN sw_geo.bp02_access_point ap
    ON ap.source_id=c.access_point_source_id
  JOIN sw_geo.bp02_node n
    ON n.source_id=c.road_node_source_id
  WHERE c.access_point_source_id=p_access_point_source_id
    AND c.geography_release_id=v_release
    AND c.review_state='approved'
    AND c.physical_access_state='verified_pass'
    AND c.legal_access_state='authorised'
    AND c.effective_from_tick<=p_effective_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_tick);

  IF v_matches<>1 THEN
    RAISE EXCEPTION 'access point has no single approved, physically verified and legally authorised BP02 road-node connector';
  END IF;

  RETURN QUERY
  SELECT c.access_point_source_id,c.road_node_source_id,
         c.geography_release_id,c.connector_id,c.evidence_ref
  FROM sw_police.patrol_access_node_connector c
  JOIN sw_geo.bp02_access_point ap
    ON ap.source_id=c.access_point_source_id
  JOIN sw_geo.bp02_node n
    ON n.source_id=c.road_node_source_id
  WHERE c.access_point_source_id=p_access_point_source_id
    AND c.geography_release_id=v_release
    AND c.review_state='approved'
    AND c.physical_access_state='verified_pass'
    AND c.legal_access_state='authorised'
    AND c.effective_from_tick<=p_effective_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_tick);
END
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_access_node_connector
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.register_patrol_access_node_connector(
  uuid,text,text,bigint,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_access_node_connector(
  uuid,text,text,bigint,text,text,text,text
) TO sw_game_command;

REVOKE ALL ON FUNCTION sw_police.resolve_patrol_access_node(text,bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.resolve_patrol_access_node(text,bigint)
  TO sw_game_command,sw_game_readonly;

COMMIT;
