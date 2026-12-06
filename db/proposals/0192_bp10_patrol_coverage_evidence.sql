-- BP10 read-only measurement of verified patrol checkpoint coverage.
-- This is an evidence-backed spatial coverage measure, not an estimate of minutes.
BEGIN;

CREATE FUNCTION sw_police.patrol_coverage_evidence(p_plan_id uuid)
RETURNS TABLE(
 plan_id uuid,
 beat_id uuid,
 beat_code text,
 target_presence_minutes integer,
 planned_checkpoint_count integer,
 reached_checkpoint_count integer,
 missed_checkpoint_count integer,
 distinct_activities_with_presence integer,
 first_verified_tick bigint,
 last_verified_tick bigint,
 checkpoint_coverage_percent numeric,
 evidence_state text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT pb.plan_id,pb.beat_id,b.beat_code,pb.target_presence_minutes,
        cardinality(pb.checkpoint_refs)::integer,
        count(DISTINCT c.checkpoint_ref) FILTER(WHERE c.checkpoint_result='reached')::integer,
        count(DISTINCT c.checkpoint_ref) FILTER(WHERE c.checkpoint_result='missed')::integer,
        count(DISTINCT c.field_activity_id) FILTER(WHERE c.checkpoint_result='reached')::integer,
        min(c.effective_tick) FILTER(WHERE c.checkpoint_result='reached'),
        max(c.effective_tick) FILTER(WHERE c.checkpoint_result='reached'),
        CASE WHEN cardinality(pb.checkpoint_refs)=0 THEN NULL
             ELSE round(
               100.0 * count(DISTINCT c.checkpoint_ref)
                 FILTER(WHERE c.checkpoint_result='reached')
               / cardinality(pb.checkpoint_refs),1)
        END,
        CASE WHEN cardinality(pb.checkpoint_refs)=0 THEN 'no_checkpoints_configured'
             WHEN count(DISTINCT c.checkpoint_ref)
                    FILTER(WHERE c.checkpoint_result='reached')=0
               THEN 'no_verified_presence'
             ELSE 'verified_checkpoint_presence'
        END
 FROM sw_police.patrol_coverage_plan_beat pb
 JOIN sw_police.patrol_beat b USING(beat_id)
 LEFT JOIN sw_police.patrol_checkpoint_event c
   ON c.plan_id=pb.plan_id AND c.beat_id=pb.beat_id
  AND c.checkpoint_ref=ANY(pb.checkpoint_refs)
 WHERE pb.plan_id=p_plan_id
 GROUP BY pb.plan_id,pb.beat_id,b.beat_code,pb.target_presence_minutes,pb.checkpoint_refs
 ORDER BY pb.target_order;
$bp10$;

REVOKE ALL ON FUNCTION sw_police.patrol_coverage_evidence(uuid)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.patrol_coverage_evidence(uuid)
 TO sw_game_readonly,sw_game_command;

COMMIT;
