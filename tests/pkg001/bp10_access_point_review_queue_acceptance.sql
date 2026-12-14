BEGIN;
DO $bp10_review_queue$
DECLARE
  view_def text;
BEGIN
  IF to_regclass('sw_police.patrol_access_node_review') IS NULL
     OR to_regclass('sw_police.patrol_access_node_exception_queue') IS NULL
     OR to_regclass('sw_police.patrol_access_node_auto_approval_queue') IS NULL THEN
    RAISE EXCEPTION 'BP10 durable review and exception queues are not installed';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_trigger
    WHERE tgname='patrol_access_node_review_immutable' AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'BP10 review outcomes are not append-only';
  END IF;
  view_def:=pg_get_viewdef('sw_police.patrol_access_node_exception_queue'::regclass,true);
  IF position('NPC_REVIEW_REQUIRED' IN view_def)=0 THEN
    RAISE EXCEPTION 'BP10 exception queue does not isolate NPC review outcomes';
  END IF;
  view_def:=pg_get_viewdef('sw_police.patrol_access_node_auto_approval_queue'::regclass,true);
  IF position('AUTO_APPROVAL_READY' IN view_def)=0
     OR position('patrol_access_node_connector' IN view_def)=0 THEN
    RAISE EXCEPTION 'BP10 auto-approval queue does not filter ready/unconnected candidates';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.patrol_access_node_review','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.patrol_access_node_review','SELECT') THEN
    RAISE EXCEPTION 'BP10 review ledger exposes direct game-role writes or reads';
  END IF;
END
$bp10_review_queue$;
ROLLBACK;
