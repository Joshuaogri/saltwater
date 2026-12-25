-- BP10 second-pass resolution for the 1,012 distance-only NPC exceptions.
-- Uses the existing accepted BP02 public road graph; no new roads or geometry.
-- Distances are retained as explicit connector offsets. This is game-world mapping,
-- not real-world physical/legal verification.
BEGIN;

CREATE TABLE sw_police.bp10_access_point_mapping_resolution (
  access_point_source_id text PRIMARY KEY REFERENCES sw_geo.bp02_access_point(source_id),
  approval_id uuid NOT NULL REFERENCES sw_police.bp10_release_gameworld_approval(approval_id),
  road_segment_source_id text NOT NULL,
  road_node_source_id text NOT NULL REFERENCES sw_geo.bp02_node(source_id),
  projected_x numeric NOT NULL,
  projected_y numeric NOT NULL,
  offset_metres numeric NOT NULL CHECK(offset_metres>=0),
  resolution_kind text NOT NULL CHECK(resolution_kind='NEAREST_PUBLIC_ROAD_SEGMENT'),
  resolved_tick bigint NOT NULL CHECK(resolved_tick>=0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE FUNCTION sw_police.reject_bp10_mapping_resolution_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $fn$
BEGIN
  RAISE EXCEPTION 'BP10 mapping resolution is append-only';
END
$fn$;

CREATE TRIGGER bp10_mapping_resolution_immutable
BEFORE UPDATE OR DELETE ON sw_police.bp10_access_point_mapping_resolution
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp10_mapping_resolution_mutation();

CREATE FUNCTION sw_police.resolve_bp10_distance_exceptions(p_approval_id uuid)
RETURNS TABLE(resolved integer, unresolved integer)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime,sw_core
AS $fn$
DECLARE
  v_approval sw_police.bp10_release_gameworld_approval%ROWTYPE;
  v_tick bigint;
  v_resolved integer:=0;
  v_unresolved integer:=0;
  r record;
  v_connector uuid;
  v_event bigint;
  v_idem text;
BEGIN
  SELECT * INTO STRICT v_approval
  FROM sw_police.bp10_release_gameworld_approval
  WHERE approval_id=p_approval_id
    AND geography_release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
    AND approval_kind='PLAYER_GAMEWORLD_APPROVAL';

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;

  FOR r IN
    WITH ap AS (
      SELECT a.source_id,
        (a.record->'point_m'->>0)::numeric AS x,
        (a.record->'point_m'->>1)::numeric AS y
      FROM sw_geo.bp02_access_point a
      JOIN sw_police.bp10_access_point_mapping_review m
        ON m.access_point_source_id=a.source_id
      WHERE m.review_state='NPC_EXCEPTION'
        AND m.reason_code='ROAD_SEGMENT_MORE_THAN_50M_AWAY'
        AND NOT EXISTS (
          SELECT 1 FROM sw_police.bp10_access_point_mapping_resolution z
          WHERE z.access_point_source_id=a.source_id
        )
    ),
    candidates AS (
      SELECT a.source_id,a.x,a.y,s.source_id AS segment_id,
        s.from_node_source_id,s.to_node_source_id,
        (s.geometry->0->>0)::numeric AS x1,
        (s.geometry->0->>1)::numeric AS y1,
        (s.geometry->1->>0)::numeric AS x2,
        (s.geometry->1->>1)::numeric AS y2
      FROM ap a
      CROSS JOIN sw_geo.bp02_segment s
      WHERE s.access='public'
        AND jsonb_typeof(s.geometry)='array'
        AND jsonb_array_length(s.geometry)=2
    ),
    projected AS (
      SELECT c.*,
        greatest(0::numeric,least(1::numeric,
          ((x-x1)*(x2-x1)+(y-y1)*(y2-y1)) /
          nullif(power(x2-x1,2)+power(y2-y1,2),0)
        )) AS t
      FROM candidates c
    ),
    ranked AS (
      SELECT p.*,
        sqrt(power(x-(x1+t*(x2-x1)),2)+power(y-(y1+t*(y2-y1)),2)) AS offset_m,
        x1+t*(x2-x1) AS projected_x,
        y1+t*(y2-y1) AS projected_y
      FROM projected p
    ),
    best AS (
      SELECT DISTINCT ON(source_id) *
      FROM ranked
      ORDER BY source_id,offset_m,segment_id
    )
    SELECT b.*,
      CASE WHEN power(b.x-nf.x,2)+power(b.y-nf.y,2)
          <= power(b.x-nt.x,2)+power(b.y-nt.y,2)
        THEN b.from_node_source_id ELSE b.to_node_source_id END AS selected_node
    FROM best b
    JOIN sw_geo.bp02_node nf ON nf.source_id=b.from_node_source_id
    JOIN sw_geo.bp02_node nt ON nt.source_id=b.to_node_source_id
    ORDER BY b.source_id
  LOOP
    v_connector:=gen_random_uuid();
    v_idem:='bp10-gameworld-distance-resolution:'||r.source_id||':'||v_approval.approval_id::text;

    INSERT INTO sw_police.bp10_access_point_mapping_resolution(
      access_point_source_id,approval_id,road_segment_source_id,
      road_node_source_id,projected_x,projected_y,offset_metres,
      resolution_kind,resolved_tick
    ) VALUES (
      r.source_id,p_approval_id,r.segment_id,r.selected_node,
      r.projected_x,r.projected_y,r.offset_m,
      'NEAREST_PUBLIC_ROAD_SEGMENT',v_tick
    ) ON CONFLICT(access_point_source_id) DO NOTHING;

    IF NOT FOUND THEN CONTINUE; END IF;

    v_event:=sw_police.record_bp10_event(
      'PATROL_ACCESS_NODE_CONNECTOR_REGISTERED',v_tick,v_idem,
      v_approval.approval_id,
      'PLAYER_GAMEWORLD_APPROVAL:'||v_approval.approval_id::text,
      jsonb_build_object(
        'operation','bp10_distance_exception_connector_registered',
        'connector_id',v_connector::text,
        'access_point_source_id',r.source_id,
        'road_node_source_id',r.selected_node,
        'road_segment_source_id',r.segment_id,
        'geography_release_id',v_approval.geography_release_id,
        'approval_id',v_approval.approval_id::text
      )
    );

    INSERT INTO sw_police.patrol_access_node_connector(
      connector_id,access_point_source_id,road_node_source_id,
      geography_release_id,physical_access_state,legal_access_state,
      review_state,effective_from_tick,evidence_ref,approval_ref,source_ref,
      created_event_id,idempotency_key
    ) VALUES (
      v_connector,r.source_id,r.selected_node,v_approval.geography_release_id,
      'game_world_approved','game_world_authorised','approved',v_tick,
      'BP02_NEAREST_SEGMENT:'||r.segment_id||':OFFSET_M='||round(r.offset_m,2)::text,
      'PLAYER_GAMEWORLD_APPROVAL:'||v_approval.approval_id::text,
      'BP10_DISTANCE_EXCEPTION_RESOLUTION:'||r.source_id,v_event,v_idem
    );
    v_resolved:=v_resolved+1;
  END LOOP;

  SELECT count(*) INTO v_unresolved
  FROM sw_police.bp10_access_point_mapping_review m
  WHERE m.review_state='NPC_EXCEPTION'
    AND m.reason_code='ROAD_SEGMENT_MORE_THAN_50M_AWAY'
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.bp10_access_point_mapping_resolution z
      WHERE z.access_point_source_id=m.access_point_source_id
    );

  RETURN QUERY SELECT v_resolved,v_unresolved;
END
$fn$;

REVOKE ALL ON sw_police.bp10_access_point_mapping_resolution FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.resolve_bp10_distance_exceptions(uuid) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.resolve_bp10_distance_exceptions(uuid) TO sw_game_command;

COMMIT;