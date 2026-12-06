-- BP11 writers and audit ledgers must use the authoritative active simulation tick.
-- Read-only access audits may be recorded while paused, but never while player-absent.
BEGIN;

CREATE FUNCTION sw_comms.guard_bp11_runtime_tick()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_runtime
AS $tick_guard$
DECLARE
  v_state smallint;
  v_player_present boolean;
  v_world_tick bigint;
  v_read_audit boolean := TG_TABLE_NAME IN (
    'contact_access_event','text_record_access_event','text_record_export_event'
  );
BEGIN
  SELECT runtime.state,runtime.player_present,runtime.world_tick
  INTO v_state,v_player_present,v_world_tick
  FROM sw_runtime.state runtime
  WHERE runtime.singleton=1;

  IF NOT FOUND OR NOT v_player_present OR NEW.effective_tick IS NULL
    OR NEW.effective_tick<>v_world_tick THEN
    RAISE EXCEPTION 'BP11 event must use the current world tick while the player is present';
  END IF;

  IF v_read_audit THEN
    IF v_state NOT IN (2,3) THEN
      RAISE EXCEPTION 'BP11 read audit is unavailable while runtime is stopped, ready, recovering or safe-halted';
    END IF;
  ELSIF v_state<>2 THEN
    RAISE EXCEPTION 'BP11 simulation writes are blocked unless runtime is running';
  END IF;
  RETURN NEW;
END
$tick_guard$;

CREATE TRIGGER contact_event_runtime_tick
BEFORE INSERT ON sw_comms.contact_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

CREATE TRIGGER contact_access_runtime_tick
BEFORE INSERT ON sw_comms.contact_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

CREATE TRIGGER message_event_runtime_tick
BEFORE INSERT ON sw_comms.message_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

CREATE TRIGGER interagency_event_runtime_tick
BEFORE INSERT ON sw_comms.interagency_request_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

CREATE TRIGGER outage_event_runtime_tick
BEFORE INSERT ON sw_comms.service_outage_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

CREATE TRIGGER text_record_version_runtime_tick
BEFORE INSERT ON sw_comms.text_record_version
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

CREATE TRIGGER text_record_access_runtime_tick
BEFORE INSERT ON sw_comms.text_record_access_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

CREATE TRIGGER text_record_export_runtime_tick
BEFORE INSERT ON sw_comms.text_record_export_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

CREATE TRIGGER operator_console_session_event_runtime_tick
BEFORE INSERT ON sw_comms.operator_console_session_event
FOR EACH ROW EXECUTE FUNCTION sw_comms.guard_bp11_runtime_tick();

REVOKE ALL ON FUNCTION sw_comms.guard_bp11_runtime_tick() FROM PUBLIC,sw_game_readonly,sw_game_command;
COMMENT ON FUNCTION sw_comms.guard_bp11_runtime_tick() IS
  'Enforces authoritative BP37 running tick and player-presence rules on BP11 writes; read-audit events are permitted at the frozen tick while paused.';

COMMIT;
