\set ON_ERROR_STOP on
BEGIN;
DO $bp08_director_roster$
DECLARE v_body text;
BEGIN
 IF to_regprocedure('sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text)') IS NULL THEN
   RAISE EXCEPTION 'Single-call Director roster publication function is missing';
 END IF;
 v_body:=pg_get_functiondef('sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text)'::regprocedure);
 IF position('transition_duty_roster_plan' IN v_body)=0
 OR position('BP08:DIRECTOR_AUTO' IN v_body)=0
 OR position(':submit' IN v_body)=0
 OR position(':authorise' IN v_body)=0
 OR position(':publish' IN v_body)=0 THEN
   RAISE EXCEPTION 'Director roster publication does not execute the complete controlled lifecycle';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
 'sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text)','EXECUTE') THEN
   RAISE EXCEPTION 'Director cannot publish a roster through the single-call writer';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.duty_roster_plan_event
   WHERE action='authorised' AND authority_ref='BP08:DIRECTOR_AUTO') THEN
   RAISE EXCEPTION 'Acceptance test must not seed roster events';
 END IF;
END
$bp08_director_roster$;
ROLLBACK;
SELECT 'BP08 single-call Director roster publication acceptance passed' AS result;
