\set ON_ERROR_STOP on
BEGIN;
-- Use a transaction-local table shaped like the canonical ledger, without its
-- foreign keys. This isolates the actual production trigger while leaving all
-- production tables and rows untouched.
CREATE TEMP TABLE bp08_attachment_duration_probe
 (LIKE sw_police.unit_temporary_attachment INCLUDING DEFAULTS INCLUDING CONSTRAINTS)
 ON COMMIT DROP;
CREATE TRIGGER bp08_attachment_duration_probe_guard
 BEFORE INSERT OR UPDATE ON pg_temp.bp08_attachment_duration_probe
 FOR EACH ROW EXECUTE FUNCTION sw_police.guard_unit_temporary_attachment_duration();

DO $bp08_attachment_runtime$
DECLARE
 v_person uuid := gen_random_uuid();
 v_home text := 'test-home';
 v_host text := 'test-host';
 v_tick bigint;
 v_day bigint;
 v_id uuid := gen_random_uuid();
 v_error text;
BEGIN
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 v_day := sw_police.bp08_attachment_ticks_per_day();

 INSERT INTO pg_temp.bp08_attachment_duration_probe(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  extension_count,request_fingerprint,source_ref,idempotency_key
 ) VALUES (
  v_id,v_person,v_home,v_host,'disposable duration acceptance',
  'test:bp08:duration',v_person,v_tick,v_tick+(30*v_day),'active',
  'test:home-authority','test:host-authority','test:home-actor','test:host-actor',
  0,'bp08-duration-runtime-test','test:bp08','bp08-duration-runtime-'||v_id::text
 );

 -- Exactly one additional 30-day extension is allowed (60 days total).
 UPDATE pg_temp.bp08_attachment_duration_probe
 SET planned_end_tick=v_tick+(60*v_day),extension_count=1
 WHERE attachment_id=v_id;

 -- A second extension must fail, even if it adds only one tick.
 BEGIN
  UPDATE pg_temp.bp08_attachment_duration_probe
  SET planned_end_tick=v_tick+(60*v_day)+1,extension_count=1
  WHERE attachment_id=v_id;
  RAISE EXCEPTION 'second attachment extension unexpectedly accepted';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
  IF v_error<>'BP08 attachment extension exceeds 30 additional days or 60 days total' THEN
   RAISE;
  END IF;
 END;

 -- A fresh attachment longer than 30 BP37 days must fail.
 BEGIN
  INSERT INTO pg_temp.bp08_attachment_duration_probe(
   attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
   supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
   home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
   extension_count,request_fingerprint,source_ref,idempotency_key
  ) VALUES (
   gen_random_uuid(),v_person,v_home,v_host,'disposable overlength rejection',
   'test:bp08:overlength',v_person,v_tick,v_tick+(30*v_day)+1,'active',
   'test:home-authority','test:host-authority','test:home-actor','test:host-actor',
   0,'bp08-duration-runtime-test','test:bp08','bp08-duration-runtime-overlength-'||v_id::text
  );
  RAISE EXCEPTION 'initial attachment longer than 30 days unexpectedly accepted';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
  IF v_error<>'initial BP08 temporary attachment cannot exceed 30 BP37 simulation days' THEN
   RAISE;
  END IF;
 END;

 -- A new row cannot claim an extension that never happened.
 BEGIN
  INSERT INTO pg_temp.bp08_attachment_duration_probe(
   attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
   supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
   home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
   extension_count,request_fingerprint,source_ref,idempotency_key
  ) VALUES (
   gen_random_uuid(),v_person,v_home,v_host,'disposable forged extension rejection',
   'test:bp08:forged-extension',v_person,v_tick,v_tick+(30*v_day), 'active',
   'test:home-authority','test:host-authority','test:home-actor','test:host-actor',
   1,'bp08-duration-runtime-test','test:bp08','bp08-duration-runtime-forged-'||v_id::text
  );
  RAISE EXCEPTION 'new attachment with extension count one unexpectedly accepted';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
  IF v_error<>'new BP08 attachment cannot begin with an extension' THEN
   RAISE;
  END IF;
 END;
END
$bp08_attachment_runtime$;
ROLLBACK;
SELECT 'BP08 active-BP37 attachment duration runtime acceptance passed' AS result;
