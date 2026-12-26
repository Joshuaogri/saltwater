-- BP13 minimal BP12 incident source projection for runtime classification.
CREATE VIEW sw_crime.bp13_incident_classification_source AS
 SELECT incident_id,incident_ref,created_event_id,category_code,created_tick
 FROM sw_incident.incident;
ALTER VIEW sw_crime.bp13_incident_classification_source OWNER TO sw_crime_owner;
REVOKE ALL ON sw_crime.bp13_incident_classification_source FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_crime.bp13_incident_classification_source TO sw_game_command,sw_game_readonly;
