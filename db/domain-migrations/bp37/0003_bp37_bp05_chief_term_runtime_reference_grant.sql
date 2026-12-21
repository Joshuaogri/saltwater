-- BP37-owned, least-privilege calendar FK and runtime-event pointer grant for BP05.
BEGIN;
GRANT USAGE ON SCHEMA sw_runtime TO sw_police_owner;
GRANT REFERENCES ON TABLE sw_runtime.temporal_configuration TO sw_police_owner;
GRANT SELECT ON TABLE sw_runtime.state TO sw_police_owner;
GRANT UPDATE(last_event_id) ON TABLE sw_runtime.state TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_runtime.temporal_configuration','REFERENCES')
     OR NOT has_table_privilege('sw_police_owner','sw_runtime.state','SELECT')
     OR NOT has_column_privilege('sw_police_owner','sw_runtime.state','last_event_id','UPDATE')
     OR has_table_privilege('sw_police_owner','sw_runtime.state','UPDATE') THEN
    RAISE EXCEPTION 'BP05 runtime access must be restricted to SELECT and last_event_id update';
  END IF;
END
$verify$;
COMMIT;