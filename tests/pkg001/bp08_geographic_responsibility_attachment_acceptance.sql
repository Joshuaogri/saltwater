\set ON_ERROR_STOP on
DO $bp08_geography_attachment$
DECLARE
 v_tick bigint;
 v_reader_count integer;
 v_helper_definition text;
 v_assign_definition text;
 v_attachment_definition text;
 v_expiry_definition text;
BEGIN
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 IF to_regclass('sw_police.unit_geographic_responsibility') IS NULL
 OR to_regclass('sw_police.unit_geographic_responsibility_event') IS NULL
 OR to_regclass('sw_police.unit_temporary_attachment') IS NULL
 OR to_regclass('sw_police.unit_temporary_attachment_event') IS NULL THEN
  RAISE EXCEPTION 'BP08 geographic responsibility or attachment ledger missing';
 END IF;
 IF to_regprocedure('sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text)') IS NULL
 OR to_regprocedure('sw_police.end_unit_geographic_responsibility(uuid,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text)') IS NULL
 OR to_regprocedure('sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.unit_geographic_responsibility_at_tick(bigint)') IS NULL THEN
  RAISE EXCEPTION 'BP08 geographic or attachment controlled lifecycle function missing';
 END IF;
 IF (SELECT count(*) FROM sw_police.unit_geographic_responsibility)<>0
 OR (SELECT count(*) FROM sw_police.unit_temporary_attachment)<>0 THEN
  RAISE EXCEPTION 'BP08 opening fixture must not invent geographic coverage or temporary attachments';
 END IF;
 SELECT count(*) INTO v_reader_count FROM sw_police.unit_geographic_responsibility_at_tick(v_tick);
 IF v_reader_count<>0 THEN RAISE EXCEPTION 'empty opening fixture unexpectedly reports geographic responsibility'; END IF;
 SELECT pg_get_functiondef('sw_police.bp08_command_authority_holds_unit(text,text,bigint)'::regprocedure)
 INTO v_helper_definition;
 IF position('unit_command_roles_at_tick' IN v_helper_definition)=0
 OR position('acting_command_holder_personnel_id' IN v_helper_definition)=0
 OR position('substantive_holder_personnel_id' IN v_helper_definition)=0 THEN
  RAISE EXCEPTION 'BP08 coverage and attachment authority must resolve BP05 substantive or acting command roles';
 END IF;
 IF to_regprocedure('sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)') IS NULL THEN
  RAISE EXCEPTION 'BP08 command approval reference matcher missing';
 END IF;
 SELECT pg_get_functiondef('sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text)'::regprocedure)
 INTO v_assign_definition;
 IF position('resolve_bp02_location' IN v_assign_definition)=0
 OR position('pg_advisory_xact_lock' IN v_assign_definition)=0
 OR position('a primary unit already owns this BP02 area' IN v_assign_definition)=0 THEN
  RAISE EXCEPTION 'BP08 geographic writer must resolve canonical BP02 areas and serialize exclusive primary coverage';
 END IF;
 SELECT pg_get_functiondef('sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text)'::regprocedure)
 INTO v_attachment_definition;
 IF to_regprocedure('sw_police.expire_due_unit_temporary_attachments(bigint,text)') IS NULL THEN
  RAISE EXCEPTION 'BP08 BP37-driven attachment expiry handler missing';
 END IF;
 SELECT pg_get_functiondef('sw_police.expire_due_unit_temporary_attachments(bigint,text)'::regprocedure)
 INTO v_expiry_definition;
 IF position('planned_end_tick<=p_effective_tick' IN v_expiry_definition)=0
 OR position('UNIT_ATTACHMENT_EXPIRED' IN v_expiry_definition)=0
 OR position('lifecycle_state=''expired''' IN v_expiry_definition)=0 THEN
  RAISE EXCEPTION 'BP08 attachment expiry must close due attachments through immutable BP37-tick events';
 END IF;

 IF position('request_fingerprint' IN v_attachment_definition)=0
 OR position('authorised_post_component_owner_at' IN v_attachment_definition)=0
 OR position('both home and host BP05 command approvals are required' IN v_attachment_definition)=0
 OR position('active NPC primary home-unit post' IN v_attachment_definition)=0
 OR position('attachment supervisor must be an active NPC primary member' IN v_attachment_definition)=0 THEN
  RAISE EXCEPTION 'BP08 attachment writer must preserve home unit, require host supervision and dual command approvals';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='unit_geographic_responsibility_event_immutable' AND NOT tgisinternal)
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='unit_temporary_attachment_event_immutable' AND NOT tgisinternal) THEN
  RAISE EXCEPTION 'BP08 geographic and attachment event ledgers must be append-only';
 END IF;
 BEGIN
  PERFORM * FROM sw_police.unit_geographic_responsibility_at_tick(-1);
  RAISE EXCEPTION 'negative BP08 geography reader tick accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM<>'BP08 geographic reader requires a non-negative tick' THEN RAISE; END IF;
 END;
 IF has_function_privilege('sw_game_readonly',
  'sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text)','EXECUTE')
 OR has_function_privilege('sw_game_readonly',
  'sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text)','EXECUTE') THEN
  RAISE EXCEPTION 'read-only role must not execute BP08 state-changing writers';
 END IF;
END
$bp08_geography_attachment$;
SELECT 'BP08 geographic responsibility and temporary attachment acceptance passed' AS result;
