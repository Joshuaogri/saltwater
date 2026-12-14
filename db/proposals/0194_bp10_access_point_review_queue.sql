-- BP10 durable automated review outcomes and NPC exception queue.
-- Proposal only: apply after the BP10 worker identity and DB adapter are wired.
BEGIN;

CREATE TABLE sw_police.patrol_access_node_review (
  review_id uuid PRIMARY KEY,
  access_point_source_id text NOT NULL,
  geography_release_id text NOT NULL,
  policy_version text NOT NULL,
  review_outcome text NOT NULL CHECK (
    review_outcome IN ('AUTO_APPROVAL_READY','NPC_REVIEW_REQUIRED')
  ),
  reason_codes jsonb NOT NULL CHECK(jsonb_typeof(reason_codes)='array'),
  evidence_refs jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(evidence_refs)='object'),
  delegation_ref text,
  reviewed_tick bigint NOT NULL CHECK(reviewed_tick>=0),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 128),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (review_outcome='AUTO_APPROVAL_READY' AND jsonb_array_length(reason_codes)=0
      AND delegation_ref IS NOT NULL)
    OR review_outcome='NPC_REVIEW_REQUIRED'
  ),
  FOREIGN KEY(access_point_source_id) REFERENCES sw_geo.bp02_access_point(source_id)
);

CREATE INDEX patrol_access_node_review_latest_idx
  ON sw_police.patrol_access_node_review(access_point_source_id,reviewed_tick DESC,created_at DESC);
CREATE INDEX patrol_access_node_review_exception_idx
  ON sw_police.patrol_access_node_review(reviewed_tick,access_point_source_id)
  WHERE review_outcome='NPC_REVIEW_REQUIRED';

CREATE FUNCTION sw_police.reject_patrol_access_node_review_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $review_immutable$
BEGIN
  RAISE EXCEPTION 'patrol_access_node_review is append-only; record a new review';
END
$review_immutable$;

CREATE TRIGGER patrol_access_node_review_immutable
BEFORE UPDATE OR DELETE ON sw_police.patrol_access_node_review
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_patrol_access_node_review_mutation();

CREATE VIEW sw_police.patrol_access_node_exception_queue AS
SELECT DISTINCT ON (r.access_point_source_id)
  r.review_id,r.access_point_source_id,r.geography_release_id,
  r.policy_version,r.reason_codes,r.evidence_refs,r.reviewed_tick,
  r.source_ref,r.created_at
FROM sw_police.patrol_access_node_review r
WHERE r.review_outcome='NPC_REVIEW_REQUIRED'
  AND NOT EXISTS (
    SELECT 1 FROM sw_police.patrol_access_node_review newer
    WHERE newer.access_point_source_id=r.access_point_source_id
      AND (newer.reviewed_tick,newer.created_at)>(r.reviewed_tick,r.created_at)
  )
ORDER BY r.access_point_source_id,r.reviewed_tick DESC,r.created_at DESC;

CREATE VIEW sw_police.patrol_access_node_auto_approval_queue AS
SELECT DISTINCT ON (r.access_point_source_id)
  r.review_id,r.access_point_source_id,r.geography_release_id,
  r.policy_version,r.evidence_refs,r.delegation_ref,r.reviewed_tick,
  r.source_ref,r.created_at
FROM sw_police.patrol_access_node_review r
WHERE r.review_outcome='AUTO_APPROVAL_READY'
  AND NOT EXISTS (
    SELECT 1 FROM sw_police.patrol_access_node_review newer
    WHERE newer.access_point_source_id=r.access_point_source_id
      AND (newer.reviewed_tick,newer.created_at)>(r.reviewed_tick,r.created_at)
  )
  AND NOT EXISTS (
    SELECT 1 FROM sw_police.patrol_access_node_connector c
    WHERE c.access_point_source_id=r.access_point_source_id
      AND c.review_state='approved' AND c.effective_to_tick IS NULL
  )
ORDER BY r.access_point_source_id,r.reviewed_tick DESC,r.created_at DESC;

REVOKE ALL ON sw_police.patrol_access_node_review,
  sw_police.patrol_access_node_exception_queue,
  sw_police.patrol_access_node_auto_approval_queue
  FROM PUBLIC,sw_game_command,sw_game_readonly;

COMMIT;
