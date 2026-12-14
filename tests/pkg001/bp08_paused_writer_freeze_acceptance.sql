\set ON_ERROR_STOP on
-- UNIT-037: prove BP08 state-changing command writers fail closed while the
-- canonical simulation is paused. All fixture state is rolled back.
BEGIN;
DO $bp08_paused$
DECLARE
 v_state integer; v_present boolean; v_bootstrap boolean; v_tick bigint;
 v_before_coverage integer; v_before_attachments integer;
 v_before_status integer; v_before_lifecycle integer;
 v_before_roster_assignments integer; v_before_roster_events integer;
 v_unit text; v_host text; v_error text; v_rejected boolean;
BEGIN
 SELECT state,player_present,bootstrap_open,world_tick
 INTO STRICT v_state,v_present,v_bootstrap,v_tick
 FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 SELECT unit_id INTO STRICT v_unit FROM sw_police.unit_profile
 WHERE lifecycle_state='active' ORDER BY unit_id LIMIT 1;
 SELECT unit_id INTO STRICT v_host FROM sw_police.unit_profile
 WHERE lifecycle_state='active' AND unit_id<>v_unit ORDER BY unit_id LIMIT 1;
 SELECT count(*) INTO v_before_coverage FROM sw_police.unit_geographic_responsibility;
 SELECT count(*) INTO v_before_attachments FROM sw_police.unit_temporary_attachment;
 SELECT count(*) INTO v_before_status FROM sw_police.unit_status_event;
 SELECT count(*) INTO v_before_lifecycle FROM sw_police.unit_lifecycle_event;
 SELECT count(*) INTO v_before_roster_assignments FROM sw_police.duty_roster_assignment;
 SELECT count(*) INTO v_before_roster_events FROM sw_police.duty_roster_plan_event;
 UPDATE sw_runtime.state SET state=3,player_present=false,bootstrap_open=false WHERE singleton=1;

 -- Coverage creation must stop at the paused-runtime gate before BP02 lookup.
 v_rejected:=false;
 BEGIN
  PERFORM * FROM sw_police.assign_unit_geographic_responsibility(
   gen_random_uuid(),v_unit,'bp02:bp02_neighbourhood:BP08-PAUSED-TEST',
   'BP02-PAUSED-TEST','primary',v_tick,'officer-person:999999',
   'BP08:TEST:PAUSED','Paused coverage test','BP08:TEST:PAUSED-COVERAGE',
   'BP08:TEST:PAUSED-COVERAGE'
  );
  RAISE EXCEPTION 'paused runtime accepted geographic coverage assignment';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  IF v_error<>'coverage assignment requires running simulation and current tick' THEN RAISE; END IF;
  v_rejected:=true;
 END;
 IF NOT v_rejected THEN RAISE EXCEPTION 'paused coverage writer did not reject'; END IF;

 -- Attachment creation must stop before personnel, membership or command checks.
 v_rejected:=false;
 BEGIN
  PERFORM * FROM sw_police.create_unit_temporary_attachment(
   gen_random_uuid(),gen_random_uuid(),v_unit,v_host,'Paused attachment test',
   'BP08:TEST:PAUSED-ATTACHMENT',gen_random_uuid(),v_tick,v_tick+60,
   'officer-person:999999','officer-person:999998','BP08:TEST:HOME',
   'BP08:TEST:HOST','BP08:TEST:PAUSED','BP08:TEST:PAUSED-ATTACHMENT'
  );
  RAISE EXCEPTION 'paused runtime accepted temporary attachment';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  IF v_error<>'attachment requires running simulation and current tick' THEN RAISE; END IF;
  v_rejected:=true;
 END;
 IF NOT v_rejected THEN RAISE EXCEPTION 'paused attachment writer did not reject'; END IF;

 -- Roster assignment release/cancellation must also freeze while paused.
 -- The writer's strict running/player-present tick lookup must fail before it
 -- can inspect or mutate an assignment, even if a caller supplies an ID.
 v_rejected:=false;
 BEGIN
  PERFORM sw_police.close_npc_roster_assignment(
   gen_random_uuid(),'cancel',gen_random_uuid(),
   'BP08:TEST:PAUSED-ROSTER','Paused roster closure test',
   'BP08:TEST:PAUSED-ROSTER','BP08:TEST:PAUSED-ROSTER'
  );
  RAISE EXCEPTION 'paused runtime accepted roster assignment closure';
 EXCEPTION WHEN no_data_found THEN
  v_rejected:=true;
 END;
 IF NOT v_rejected THEN
  RAISE EXCEPTION 'paused roster assignment lifecycle writer did not reject';
 END IF;

 -- New NPC assignment must stop at the same running/player-present gate.
 v_rejected:=false;
 BEGIN
  PERFORM sw_police.assign_npc_to_roster_slot(
   gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),
   'BP08:TEST:PAUSED','Paused roster assignment test',
   'BP08:TEST:PAUSED-ROSTER-ASSIGN','BP08:TEST:PAUSED-ROSTER-ASSIGN'
  );
  RAISE EXCEPTION 'paused runtime accepted NPC roster assignment';
 EXCEPTION WHEN no_data_found THEN
  v_rejected:=true;
 END;
 IF NOT v_rejected THEN RAISE EXCEPTION 'paused roster assignment writer did not reject'; END IF;

 -- The Director's submit/authorise/assign/publish orchestration must not start
 -- while paused, even when a caller supplies an arbitrary plan identifier.
 v_rejected:=false;
 BEGIN
  PERFORM sw_police.publish_duty_roster_plan_automatically(
   gen_random_uuid(),gen_random_uuid(),'BP08:TEST:PAUSED',
   'BP08:TEST:PAUSED-DIRECTOR-PUBLISH','BP08:TEST:PAUSED-DIRECTOR-PUBLISH'
  );
  RAISE EXCEPTION 'paused runtime accepted Director roster publication';
 EXCEPTION WHEN no_data_found THEN
  v_rejected:=true;
 END;
 IF NOT v_rejected THEN RAISE EXCEPTION 'paused Director roster publication did not reject'; END IF;

 -- BP37-driven attachment expiry must not advance a due attachment on pause.
 v_rejected:=false;
 BEGIN
  PERFORM sw_police.expire_due_unit_temporary_attachments(
   v_tick,'BP08:TEST:PAUSED-ATTACHMENT-EXPIRY'
  );
  RAISE EXCEPTION 'paused runtime accepted time-based attachment expiry';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  IF v_error<>'BP08 attachment expiry requires the exact current BP37 simulation tick' THEN RAISE; END IF;
  v_rejected:=true;
 END;
 IF NOT v_rejected THEN RAISE EXCEPTION 'paused attachment expiry did not reject'; END IF;

 -- Operational status and dissolution controls must also freeze.
 v_rejected:=false;
 BEGIN
  PERFORM * FROM sw_police.set_unit_operational_status(
   v_unit,'available','officer-person:999999','BP08:TEST:PAUSED',
   'Paused status test',NULL,'BP08:TEST:PAUSED','BP08:TEST:PAUSED-STATUS',v_tick
  );
  RAISE EXCEPTION 'paused runtime accepted unit status change';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  IF v_error<>'unit status changes require running simulation and current tick' THEN RAISE; END IF;
  v_rejected:=true;
 END;
 IF NOT v_rejected THEN RAISE EXCEPTION 'paused status writer did not reject'; END IF;

 v_rejected:=false;
 BEGIN
  PERFORM * FROM sw_police.change_unit_lifecycle_state(
   v_unit,'suspended','officer-person:999999','BP08:TEST:PAUSED',
   'Paused lifecycle test','BP08:TEST:PAUSED','BP08:TEST:PAUSED-LIFECYCLE',v_tick
  );
  RAISE EXCEPTION 'paused runtime accepted unit lifecycle change';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  IF v_error<>'unit lifecycle changes require running simulation and current tick' THEN RAISE; END IF;
  v_rejected:=true;
 END;
 IF NOT v_rejected THEN RAISE EXCEPTION 'paused lifecycle writer did not reject'; END IF;

 IF (SELECT count(*) FROM sw_police.unit_geographic_responsibility)<>v_before_coverage
 OR (SELECT count(*) FROM sw_police.unit_temporary_attachment)<>v_before_attachments
 OR (SELECT count(*) FROM sw_police.unit_status_event)<>v_before_status
 OR (SELECT count(*) FROM sw_police.unit_lifecycle_event)<>v_before_lifecycle
 OR (SELECT count(*) FROM sw_police.duty_roster_assignment)<>v_before_roster_assignments
 OR (SELECT count(*) FROM sw_police.duty_roster_plan_event)<>v_before_roster_events THEN
  RAISE EXCEPTION 'paused BP08 writer rejection left a partial operational record';
 END IF;
 UPDATE sw_runtime.state SET state=v_state,player_present=v_present,bootstrap_open=v_bootstrap
 WHERE singleton=1;
END
$bp08_paused$;
ROLLBACK;
SELECT 'BP08 paused-runtime writer freeze acceptance passed' AS result;
