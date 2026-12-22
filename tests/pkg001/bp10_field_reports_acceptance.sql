\set ON_ERROR_STOP on
BEGIN;
DO $bp10_reports$
DECLARE
  submit_def text;
  review_def text;
BEGIN
  IF to_regclass('sw_police.field_activity_report') IS NULL
     OR to_regclass('sw_police.field_activity_report_review') IS NULL THEN
    RAISE EXCEPTION 'BP10 append-only field report and review ledgers are missing';
  END IF;
  IF to_regprocedure('sw_police.submit_field_activity_report(uuid,uuid,integer,uuid,text,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.review_field_activity_report(uuid,uuid,text,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.field_activity_report_history(uuid,integer)') IS NULL THEN
    RAISE EXCEPTION 'BP10 field report command or history reader is missing';
  END IF;
  submit_def:=pg_get_functiondef(
    'sw_police.submit_field_activity_report(uuid,uuid,integer,uuid,text,text,text,text,text,bigint)'::regprocedure
  );
  review_def:=pg_get_functiondef(
    'sw_police.review_field_activity_report(uuid,uuid,text,text,text,text,text,bigint)'::regprocedure
  );
  IF position('v_activity.status NOT IN' IN submit_def)=0
     OR position('v_activity.actor_ref<>p_actor_ref' IN submit_def)=0
     OR position('v_existing' IN submit_def)=0
     OR position('v_latest.report_version+1' IN submit_def)=0
     OR position('r.decision=''returned''' IN submit_def)=0
     OR position('p_effective_tick<>v_tick' IN submit_def)=0 THEN
    RAISE EXCEPTION 'BP10 report submitter lacks terminal, accountable-author, idempotency, amendment or no-backdating gates';
  END IF;
  IF position('p_reviewer_actor_ref=v_report.author_actor_ref' IN review_def)=0
     OR position('personnel_service_current' IN review_def)=0
     OR position('active officer with BP42 review authority' IN review_def)=0
     OR position('p_effective_tick<>v_tick' IN review_def)=0
     OR position('FIELD_ACTIVITY_REPORT_ACCEPTED' IN review_def)=0
     OR position('FIELD_ACTIVITY_REPORT_RETURNED' IN review_def)=0 THEN
    RAISE EXCEPTION 'BP10 report reviewer lacks independence, current membership or auditable decision gates';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_trigger
    WHERE tgname='field_activity_report_immutable' AND NOT tgisinternal)
     OR NOT EXISTS(SELECT 1 FROM pg_trigger
    WHERE tgname='field_activity_report_review_immutable' AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'BP10 report and review append-only guards are missing';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.field_activity_report','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.field_activity_report','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.field_activity_report_review','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.field_activity_report_review','SELECT')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.submit_field_activity_report(uuid,uuid,integer,uuid,text,text,text,text,text,bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.review_field_activity_report(uuid,uuid,text,text,text,text,text,bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.field_activity_report_history(uuid,integer)','EXECUTE') THEN
    RAISE EXCEPTION 'BP10 report/review table and controlled-function grants are incorrect';
  END IF;
END
$bp10_reports$;
ROLLBACK;
SELECT 'BP10 field report and review schema acceptance passed' AS result;
