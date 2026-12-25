-- BP10 fictional release-wide player approval and deterministic connector batch.
-- Proposal for game-runtime branch only. Requires migrations 0045, 0046, 0067
-- and proposal 0193. Does not alter the canonical BP02 geography.
--
-- The player decision is explicitly a game-world authorization. It must never
-- be represented as a real-world inspection, property right, or legal finding.
BEGIN;

CREATE TABLE sw_police.bp10_release_gameworld_approval (
  approval_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  geography_release_id text NOT NULL,
  approved_access_point_count integer NOT NULL CHECK(approved_access_point_count>0),
  approval_kind text NOT NULL CHECK(approval_kind='PLAYER_GAMEWORLD_APPROVAL'),
  player_person_id integer NOT NULL,
  player_session_id uuid NOT NULL REFERENCES sw_auth.session(session_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL,
  rationale text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(geography_release_id,approval_kind)
);

CREATE FUNCTION sw_police.reject_bp10_gameworld_approval_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $fn$
BEGIN
  RAISE EXCEPTION 'BP10 game-world approval is append-only';
END
$fn$;

CREATE TRIGGER bp10_gameworld_approval_immutable
BEFORE UPDATE OR DELETE ON sw_police.bp10_release_gameworld_approval
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp10_gameworld_approval_mutation();

CREATE TABLE sw_police.bp10_access_point_mapping_review (
  access_point_source_id text PRIMARY KEY REFERENCES sw_geo.bp02_access_point(source_id),
  geography_release_id text NOT NULL,
  review_state text NOT NULL CHECK(review_state IN ('AUTO_MAPPED','NPC_EXCEPTION')),
  road_segment_source_id text,
  road_node_source_id text,
  projected_x numeric,
  projected_y numeric,
  offset_metres numeric,
  reason_code text,
  approval_id uuid NOT NULL REFERENCES sw_police.bp10_release_gameworld_approval(approval_id),
  reviewed_tick bigint NOT NULL CHECK(reviewed_tick>=0),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (review_state='AUTO_MAPPED' AND road_segment_source_id IS NOT NULL
      AND road_node_source_id IS NOT NULL AND offset_metres IS NOT NULL
      AND offset_metres<=50 AND reason_code IS NULL)
    OR
    (review_state='NPC_EXCEPTION' AND reason_code IS NOT NULL)
  )
);

CREATE FUNCTION sw_police.reject_bp10_mapping_review_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $fn$
BEGIN
  RAISE EXCEPTION 'BP10 mapping review is append-only';
END
$fn$;

CREATE TRIGGER bp10_mapping_review_immutable
BEFORE UPDATE OR DELETE ON sw_police.bp10_access_point_mapping_review
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp10_mapping_review_mutation();

-- Player-authenticated approval entry point. The API must pass the active
-- session UUID from its authenticated server-side session, never from a
-- user-editable request body. EXECUTE is restricted to the trusted command role.
CREATE FUNCTION sw_police.authorise_bp02_gameworld_access_points(
  p_player_session_id uuid,
  p_source_ref text,
  p_rationale text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_auth,sw_runtime
AS $fn$
DECLARE
  v_player_person_id integer;
  v_tick bigint;
  v_count integer;
  v_approval uuid;
BEGIN
  IF p_player_session_id IS NULL
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_rationale,''))) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'authenticated player session, source reference and rationale are required';
  END IF;

  v_player_person_id := sw_auth.active_session_person(p_player_session_id);
  IF v_player_person_id IS NULL
     OR NOT sw_auth.is_player_person_bound(v_player_person_id) THEN
    RAISE EXCEPTION 'session does not resolve to the active player identity';
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present;

  SELECT count(*) INTO v_count FROM sw_geo.bp02_access_point ap;
  IF v_count<>2948 THEN
    RAISE EXCEPTION 'expected 2,948 access points in the accepted BP02 release; found %',v_count;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_geo.bp02_release
    WHERE release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
      AND gameplay_release_accepted
  ) THEN
    RAISE EXCEPTION 'accepted BP02 release is unavailable';
  END IF;

  INSERT INTO sw_police.bp10_release_gameworld_approval(
    geography_release_id,approved_access_point_count,approval_kind,
    player_person_id,player_session_id,effective_tick,source_ref,rationale
  ) VALUES (
    'SW-BP02-OPERATIONAL-GEOGRAPHY-V1',v_count,'PLAYER_GAMEWORLD_APPROVAL',
    v_player_person_id,p_player_session_id,v_tick,p_source_ref,p_rationale
  )
  ON CONFLICT(geography_release_id,approval_kind) DO NOTHING
  RETURNING approval_id INTO v_approval;

  IF v_approval IS NULL THEN
    SELECT approval_id INTO STRICT v_approval
    FROM sw_police.bp10_release_gameworld_approval
    WHERE geography_release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
      AND approval_kind='PLAYER_GAMEWORLD_APPROVAL'
      AND player_person_id=v_player_person_id;
  END IF;
  RETURN v_approval;
END
$fn$;

-- NPC Director mapping worker. It only maps candidates whose nearest projected
-- point on a canonical BP02 road segment is <= 50m. It selects the nearer
-- endpoint of that segment as the graph connector; farther/invalid candidates
-- are preserved in the NPC exception queue. No straight-line node snapping.
CREATE FUNCTION sw_police.review_bp02_access_points_gameworld(
  p_approval_id uuid
) RETURNS TABLE(auto_mapped integer,npc_exceptions integer)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime,sw_core
AS $fn$
DECLARE
  v_tick bigint;
  v_approval sw_police.bp10_release_gameworld_approval%ROWTYPE;
  v_auto integer:=0;
  v_exception integer:=0;
  r record;
  v_event bigint;
  v_connector uuid;
  v_node text;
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

  IF v_approval.effective_tick>v_tick THEN
    RAISE EXCEPTION 'player game-world approval is not yet effective';
  END IF;

  FOR r IN
    WITH access_points AS (
      SELECT ap.source_id,
        CASE WHEN jsonb_typeof(ap.record->'point_m')='array'
          THEN (ap.record->'point_m'->>0)::numeric END AS x,
        CASE WHEN jsonb_typeof(ap.record->'point_m')='array'
          THEN (ap.record->'point_m'->>1)::numeric END AS y
      FROM sw_geo.bp02_access_point ap
    ),
    candidates AS (
      SELECT ap.source_id,ap.x,ap.y,s.source_id AS segment_id,
        s.from_node_source_id,s.to_node_source_id,
        (s.geometry->0->>0)::numeric AS x1,
        (s.geometry->0->>1)::numeric AS y1,
        (s.geometry->1->>0)::numeric AS x2,
        (s.geometry->1->>1)::numeric AS y2
      FROM access_points ap
      CROSS JOIN sw_geo.bp02_segment s
      WHERE ap.x IS NOT NULL AND ap.y IS NOT NULL
        AND jsonb_typeof(s.geometry)='array'
        AND jsonb_array_length(s.geometry)=2
        AND s.access='public'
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
    SELECT ap.source_id,ap.x,ap.y,b.segment_id,b.from_node_source_id,
      b.to_node_source_id,b.offset_m,b.projected_x,b.projected_y,
      CASE
        WHEN ap.x IS NULL OR ap.y IS NULL THEN 'MISSING_OR_INVALID_COORDINATES'
        WHEN b.segment_id IS NULL THEN 'NO_ELIGIBLE_PUBLIC_ROAD_SEGMENT'
        WHEN b.offset_m>50 THEN 'ROAD_SEGMENT_MORE_THAN_50M_AWAY'
        WHEN b.from_node_source_id IS NULL OR b.to_node_source_id IS NULL
          OR nf.source_id IS NULL OR nt.source_id IS NULL
          THEN 'ROAD_SEGMENT_ENDPOINT_MISSING'
        ELSE NULL
      END AS exception_reason,
      CASE WHEN b.segment_id IS NOT NULL AND b.offset_m<=50
        THEN CASE WHEN
          power(ap.x-nf.x,2)+power(ap.y-nf.y,2)
          <= power(ap.x-nt.x,2)+power(ap.y-nt.y,2)
          THEN b.from_node_source_id ELSE b.to_node_source_id END
      END AS selected_node
    FROM access_points ap
    LEFT JOIN best b USING(source_id)
    LEFT JOIN sw_geo.bp02_node nf ON nf.source_id=b.from_node_source_id
    LEFT JOIN sw_geo.bp02_node nt ON nt.source_id=b.to_node_source_id
    ORDER BY ap.source_id
  LOOP
    IF EXISTS (
      SELECT 1 FROM sw_police.bp10_access_point_mapping_review
      WHERE access_point_source_id=r.source_id
    ) THEN
      CONTINUE;
    END IF;

    IF r.exception_reason IS NOT NULL OR r.selected_node IS NULL THEN
      INSERT INTO sw_police.bp10_access_point_mapping_review(
        access_point_source_id,geography_release_id,review_state,
        reason_code,approval_id,reviewed_tick
      ) VALUES (
        r.source_id,v_approval.geography_release_id,'NPC_EXCEPTION',
        coalesce(r.exception_reason,'ROAD_NODE_SELECTION_FAILED'),
        p_approval_id,v_tick
      );
      v_exception:=v_exception+1;
      CONTINUE;
    END IF;

    INSERT INTO sw_police.bp10_access_point_mapping_review(
      access_point_source_id,geography_release_id,review_state,
      road_segment_source_id,road_node_source_id,projected_x,projected_y,
      offset_metres,approval_id,reviewed_tick
    ) VALUES (
      r.source_id,v_approval.geography_release_id,'AUTO_MAPPED',
      r.segment_id,r.selected_node,r.projected_x,r.projected_y,
      r.offset_m,p_approval_id,v_tick
    );

    v_connector:=gen_random_uuid();
    v_idem:='bp10-gameworld:'||r.source_id||':'||v_approval.approval_id::text;
    v_event:=sw_police.record_bp10_event(
      'PATROL_ACCESS_NODE_CONNECTOR_REGISTERED',v_tick,v_idem,
      v_approval.approval_id,
      'PLAYER_GAMEWORLD_APPROVAL:'||v_approval.approval_id::text,
      jsonb_build_object(
        'operation','bp10_gameworld_access_point_connector_registered',
        'connector_id',v_connector::text,
        'access_point_source_id',r.source_id,
        'road_node_source_id',r.selected_node,
        'road_segment_source_id',r.segment_id,
        'geography_release_id',v_approval.geography_release_id,
        'approval_id',v_approval.approval_id::text,
        'player_person_id',v_approval.player_person_id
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
      'BP02_SEGMENT_PROJECTION:'||r.segment_id||':OFFSET_M='||r.offset_m::text,
      'PLAYER_GAMEWORLD_APPROVAL:'||v_approval.approval_id::text,
      'BP10_GAMEWORLD_MAPPING:'||r.source_id,v_event,v_idem
    );
    v_auto:=v_auto+1;
  END LOOP;

  RETURN QUERY SELECT v_auto,v_exception;
END
$fn$;

-- Safe summary projection for the API. The mapping ledger itself remains
-- unreadable to player/API roles; this narrow definer function exposes counts only.
CREATE OR REPLACE FUNCTION sw_police.bp10_gameworld_mapping_totals(
  p_approval_id uuid
) RETURNS TABLE(auto_mapped bigint,npc_exceptions bigint,reviewed bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $fn$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.bp10_release_gameworld_approval
    WHERE approval_id=p_approval_id
  ) THEN
    RAISE EXCEPTION 'BP10 approval reference is unavailable';
  END IF;
  RETURN QUERY
  SELECT
    count(*) FILTER(WHERE review_state='AUTO_MAPPED'),
    count(*) FILTER(WHERE review_state='NPC_EXCEPTION'),
    count(*)
  FROM sw_police.bp10_access_point_mapping_review
  WHERE approval_id=p_approval_id;
END
$fn$;

REVOKE ALL ON FUNCTION sw_police.bp10_gameworld_mapping_totals(uuid)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp10_gameworld_mapping_totals(uuid)
  TO sw_game_command;

-- Replace legacy real-world sounding states with explicitly fictional states.
ALTER TABLE sw_police.patrol_access_node_connector
  DROP CONSTRAINT patrol_access_node_connector_physical_access_state_check,
  DROP CONSTRAINT patrol_access_node_connector_legal_access_state_check,
  DROP CONSTRAINT patrol_access_node_connector_check,
  DROP CONSTRAINT patrol_access_node_connector_check1;
ALTER TABLE sw_police.patrol_access_node_connector
  ADD CONSTRAINT patrol_access_node_connector_physical_access_state_check
    CHECK(physical_access_state IN ('unverified','verified_pass','verified_fail','game_world_approved')),
  ADD CONSTRAINT patrol_access_node_connector_legal_access_state_check
    CHECK(legal_access_state IN ('unverified','authorised','prohibited','game_world_authorised')),
  ADD CONSTRAINT patrol_access_node_connector_effective_window_check
    CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick),
  ADD CONSTRAINT patrol_access_node_connector_approved_state_check
    CHECK(review_state<>'approved' OR (
      (physical_access_state='verified_pass' AND legal_access_state='authorised')
      OR (physical_access_state='game_world_approved' AND legal_access_state='game_world_authorised')
    ));

COMMENT ON COLUMN sw_police.patrol_access_node_connector.physical_access_state IS
  'Game-state classification. game_world_approved records fictional player authorization only; it is not real-world physical verification.';
COMMENT ON COLUMN sw_police.patrol_access_node_connector.legal_access_state IS
  'Game-state classification. game_world_authorised records fictional game-world authority only; it is not a real-world legal finding.';

CREATE OR REPLACE FUNCTION sw_police.resolve_patrol_access_node(
  p_access_point_source_id text,p_effective_tick bigint
) RETURNS TABLE(
  access_point_source_id text,road_node_source_id text,
  geography_release_id text,connector_id uuid,evidence_ref text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime
AS $fn$
DECLARE v_release text; v_matches integer;
BEGIN
  IF p_access_point_source_id IS NULL OR length(btrim(p_access_point_source_id))=0
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'canonical access-point identity and non-negative tick are required';
  END IF;
  SELECT release_id INTO v_release FROM sw_geo.bp02_release
  WHERE release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1' AND gameplay_release_accepted;
  IF v_release IS NULL THEN RAISE EXCEPTION 'accepted BP02 release unavailable'; END IF;
  SELECT count(*) INTO v_matches
  FROM sw_police.patrol_access_node_connector c
  JOIN sw_geo.bp02_access_point ap ON ap.source_id=c.access_point_source_id
  JOIN sw_geo.bp02_node n ON n.source_id=c.road_node_source_id
  WHERE c.access_point_source_id=p_access_point_source_id
    AND c.geography_release_id=v_release AND c.review_state='approved'
    AND ((c.physical_access_state='verified_pass' AND c.legal_access_state='authorised')
      OR (c.physical_access_state='game_world_approved'
        AND c.legal_access_state='game_world_authorised'))
    AND c.effective_from_tick<=p_effective_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_tick);
  IF v_matches<>1 THEN
    RAISE EXCEPTION 'access point has no single approved BP02 road-node connector';
  END IF;
  RETURN QUERY
  SELECT c.access_point_source_id,c.road_node_source_id,c.geography_release_id,
    c.connector_id,c.evidence_ref
  FROM sw_police.patrol_access_node_connector c
  WHERE c.access_point_source_id=p_access_point_source_id
    AND c.geography_release_id=v_release AND c.review_state='approved'
    AND ((c.physical_access_state='verified_pass' AND c.legal_access_state='authorised')
      OR (c.physical_access_state='game_world_approved'
        AND c.legal_access_state='game_world_authorised'))
    AND c.effective_from_tick<=p_effective_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_tick);
END
$fn$;

REVOKE ALL ON sw_police.bp10_release_gameworld_approval,
  sw_police.bp10_access_point_mapping_review FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.authorise_bp02_gameworld_access_points(uuid,text,text)
  FROM PUBLIC,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.review_bp02_access_points_gameworld(uuid)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.review_bp02_access_points_gameworld(uuid)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.authorise_bp02_gameworld_access_points(uuid,text,text)
  TO sw_game_command;
-- The NPC worker is called only by the trusted backend job role. Grant its
-- EXECUTE to that role after the actual runtime worker role is confirmed.
REVOKE ALL ON FUNCTION sw_police.resolve_patrol_access_node(text,bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.resolve_patrol_access_node(text,bigint)
  TO sw_game_command,sw_game_readonly;

COMMIT;
