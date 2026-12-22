-- BP35/core owner grants append-only event recording to BP08 and BP33 owners.
BEGIN;
SET LOCAL ROLE sw_core_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_hr_owner') IS NULL OR to_regrole('sw_police_owner') IS NULL
     OR to_regclass('sw_core.event_type') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL THEN
    RAISE EXCEPTION 'BP08/BP33 owner roles and BP35 event relations must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_core TO sw_hr_owner,sw_police_owner;
GRANT SELECT,INSERT ON TABLE sw_core.event_type TO sw_hr_owner,sw_police_owner;
GRANT SELECT,INSERT,REFERENCES ON TABLE sw_core.simulation_event TO sw_hr_owner,sw_police_owner;
DO $sequence_grants$
DECLARE
  v_sequence text;
BEGIN
  v_sequence:=pg_get_serial_sequence('sw_core.event_type','event_type_id');
  IF v_sequence IS NULL THEN RAISE EXCEPTION 'BP35 event_type identity sequence is missing'; END IF;
  EXECUTE format('GRANT USAGE,SELECT ON SEQUENCE %s TO sw_hr_owner,sw_police_owner',v_sequence);
  v_sequence:=pg_get_serial_sequence('sw_core.simulation_event','event_id');
  IF v_sequence IS NULL THEN RAISE EXCEPTION 'BP35 simulation_event identity sequence is missing'; END IF;
  EXECUTE format('GRANT USAGE,SELECT ON SEQUENCE %s TO sw_hr_owner,sw_police_owner',v_sequence);
END
$sequence_grants$;
RESET ROLE;
COMMIT;
