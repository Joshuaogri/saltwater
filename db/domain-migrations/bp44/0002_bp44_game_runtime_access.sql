-- BP44-02: least-privilege access for the trusted game-command runtime.
BEGIN;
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
-- The lifecycle trigger takes a row lock on the request before appending an event.
-- The append-only trigger rejects every UPDATE, including this lock-only privilege.
GRANT UPDATE (change_id) ON sw_change_control.change_request TO sw_change_control_runtime;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA sw_change_control TO sw_change_control_runtime;
COMMIT;
