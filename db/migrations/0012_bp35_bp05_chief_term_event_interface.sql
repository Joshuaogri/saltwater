-- BP35-owned canonical event type and narrowly scoped BP05 event writer access.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CHIEF_TERM_LIFECYCLE_RECORDED',
        'A Police Chief term offer, decision or terminal event was recorded')
ON CONFLICT(event_code) DO NOTHING;
GRANT USAGE ON SCHEMA sw_core TO sw_police_owner;
GRANT SELECT ON TABLE sw_core.event_type TO sw_police_owner;
GRANT INSERT ON TABLE sw_core.simulation_event TO sw_police_owner;
GRANT SELECT(event_id),REFERENCES(event_id) ON TABLE sw_core.simulation_event TO sw_police_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_schema_privilege('sw_police_owner','sw_core','USAGE')
     OR NOT has_table_privilege('sw_police_owner','sw_core.event_type','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_core.simulation_event','INSERT')
     OR NOT has_column_privilege('sw_police_owner','sw_core.simulation_event','event_id','SELECT')
     OR NOT has_column_privilege('sw_police_owner','sw_core.simulation_event','event_id','REFERENCES')
     OR NOT has_sequence_privilege('sw_police_owner','sw_core.simulation_event_event_id_seq','USAGE') THEN
    RAISE EXCEPTION 'BP05 canonical event writer interface grant is incomplete';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;