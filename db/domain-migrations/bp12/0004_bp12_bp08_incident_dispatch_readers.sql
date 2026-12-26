BEGIN;
SET LOCAL ROLE sw_incident_owner;
GRANT SELECT (incident_id,incident_ref,status,category_code,priority) ON sw_incident.incident TO sw_police_owner,sw_game_command;
GRANT SELECT (incident_location_id,incident_id,location_role,location_type,location_ref,confidence,effective_tick,source_ref)
 ON sw_incident.incident_location TO sw_police_owner,sw_game_command;
COMMIT;
