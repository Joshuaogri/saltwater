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
REVOKE ALL ON FUNCTION sw_police.resolve_patrol_access_node(text,bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.resolve_patrol_access_node(text,bigint)
  TO sw_game_command,sw_game_readonly;

COMMIT;
