-- BP35/core owner grants the BP07 career owner append-only event recording and seeds its event type.
BEGIN;
SET LOCAL ROLE sw_core_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_career_owner') IS NULL
     OR to_regclass('sw_core.event_type') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL THEN
    RAISE EXCEPTION 'BP07 career owner and BP35 event relations must exist first';
  END IF;
END
$preflight$;
INSERT INTO sw_core.event_type(event_code,description)
VALUES('CAREER_POST_APPOINTED','A non-player police personnel member was appointed to an authorised post')
ON CONFLICT(event_code) DO NOTHING;
DO $verify$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM sw_core.event_type
                WHERE event_code='CAREER_POST_APPOINTED'
                  AND description='A non-player police personnel member was appointed to an authorised post') THEN
    RAISE EXCEPTION 'BP35 CAREER_POST_APPOINTED event type conflicts with its canonical definition';
  END IF;
END
$verify$;
GRANT USAGE ON SCHEMA sw_core TO sw_police_career_owner;
GRANT SELECT,INSERT ON TABLE sw_core.event_type TO sw_police_career_owner;
GRANT SELECT,INSERT,REFERENCES ON TABLE sw_core.simulation_event TO sw_police_career_owner;
DO $sequence_grants$
DECLARE v_sequence text;
BEGIN
  v_sequence:=pg_get_serial_sequence('sw_core.event_type','event_type_id');
  IF v_sequence IS NULL THEN RAISE EXCEPTION 'BP35 event_type identity sequence is missing'; END IF;
  EXECUTE format('GRANT USAGE,SELECT ON SEQUENCE %s TO sw_police_career_owner',v_sequence);
  v_sequence:=pg_get_serial_sequence('sw_core.simulation_event','event_id');
  IF v_sequence IS NULL THEN RAISE EXCEPTION 'BP35 simulation_event identity sequence is missing'; END IF;
  EXECUTE format('GRANT USAGE,SELECT ON SEQUENCE %s TO sw_police_career_owner',v_sequence);
END
$sequence_grants$;
RESET ROLE;
COMMIT;
