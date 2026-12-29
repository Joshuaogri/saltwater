-- BP44-02: least-privilege access for the trusted game-command runtime.
BEGIN;
CREATE OR REPLACE FUNCTION sw_change_control.validate_change_event()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,sw_change_control AS $bp44$
DECLARE v_previous text; v_hash text; v_allowed boolean := false;
BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('bp44:' || NEW.change_id,0));
 PERFORM 1 FROM sw_change_control.change_request WHERE change_id=NEW.change_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'unknown BP44 change request %',NEW.change_id; END IF;
 SELECT status INTO v_previous FROM sw_change_control.change_event WHERE change_id=NEW.change_id ORDER BY event_id DESC LIMIT 1;
 IF v_previous IS NULL THEN
  v_allowed := NEW.status='proposed';
 ELSE
  v_allowed := CASE v_previous
   WHEN 'proposed' THEN NEW.status IN ('triaged','deferred','withdrawn')
   WHEN 'triaged' THEN NEW.status IN ('impact_assessed','deferred','withdrawn')
   WHEN 'impact_assessed' THEN NEW.status IN ('reviewed','pending_approval','deferred','withdrawn')
   WHEN 'reviewed' THEN NEW.status IN ('pending_approval','deferred','withdrawn')
   WHEN 'pending_approval' THEN NEW.status IN ('approved','rejected','deferred','withdrawn')
   WHEN 'approved' THEN NEW.status IN ('scheduled','implemented','cancelled')
   WHEN 'scheduled' THEN NEW.status IN ('implemented','cancelled')
   WHEN 'implemented' THEN NEW.status='tested'
   WHEN 'tested' THEN NEW.status='verified'
   WHEN 'verified' THEN NEW.status='released'
   WHEN 'released' THEN NEW.status='monitored'
   WHEN 'monitored' THEN NEW.status='closed'
   ELSE false END;
 END IF;
 IF NOT v_allowed THEN RAISE EXCEPTION 'invalid BP44 change transition: % -> %',COALESCE(v_previous,'<none>'),NEW.status; END IF;
 IF NEW.status='impact_assessed' AND NOT EXISTS(SELECT 1 FROM sw_change_control.change_impact_assessment WHERE change_id=NEW.change_id) THEN
  RAISE EXCEPTION 'impact assessment evidence is required before impact_assessed';
 END IF;
 IF NEW.status IN ('approved','rejected','deferred','withdrawn') THEN
  SELECT proposed_content_sha256 INTO v_hash FROM sw_change_control.change_request WHERE change_id=NEW.change_id;
  IF NOT EXISTS(SELECT 1 FROM sw_change_control.change_approval WHERE change_id=NEW.change_id AND approved_content_sha256=v_hash AND outcome=NEW.status) THEN
   RAISE EXCEPTION 'matching immutable approval decision is required for status %',NEW.status;
  END IF;
 END IF;
 RETURN NEW;
END
$bp44$;
GRANT USAGE ON SCHEMA sw_change_control TO sw_change_control_runtime;
GRANT SELECT, INSERT ON
 sw_change_control.decision_record,
 sw_change_control.change_request,
 sw_change_control.change_impact_assessment,
 sw_change_control.change_approval,
 sw_change_control.change_event,
 sw_change_control.configuration_schema,
 sw_change_control.configuration_snapshot,
 sw_change_control.configuration_snapshot_value,
 sw_change_control.artifact_registry,
 sw_change_control.release_record
TO sw_change_control_runtime;
-- A transaction-scoped advisory lock serializes lifecycle events without granting row UPDATE.
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA sw_change_control TO sw_change_control_runtime;
COMMIT;
