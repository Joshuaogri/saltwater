-- BP13 ownership, default-deny DML and controlled command/read interfaces.
ALTER TABLE sw_crime.bp13_schema_migration OWNER TO sw_crime_owner;
ALTER TABLE sw_crime.classification_category OWNER TO sw_crime_owner;
ALTER TABLE sw_crime.crime_family OWNER TO sw_crime_owner;
ALTER TABLE sw_crime.classification_decision OWNER TO sw_crime_owner;
ALTER VIEW sw_crime.classification_history OWNER TO sw_crime_owner;
ALTER VIEW sw_crime.current_classification OWNER TO sw_crime_owner;
ALTER FUNCTION sw_crime.reject_classification_mutation() OWNER TO sw_crime_owner;
ALTER FUNCTION sw_crime.record_classification(text,text,text,integer,text,text,text,text,bigint,text) OWNER TO sw_crime_owner;
ALTER FUNCTION sw_crime.record_classification(text,text,text,integer,text,text,text,text,bigint,text)
 SECURITY DEFINER SET search_path=pg_catalog,sw_crime,sw_incident;
REVOKE ALL ON ALL TABLES IN SCHEMA sw_crime FROM PUBLIC,sw_game_command,sw_game_readonly,sw_incident_owner;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_crime FROM PUBLIC,sw_game_command,sw_game_readonly,sw_incident_owner;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA sw_crime FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_crime TO sw_game_command,sw_game_readonly,sw_incident_owner;
GRANT SELECT ON sw_crime.classification_category,sw_crime.crime_family,
 sw_crime.classification_history,sw_crime.current_classification TO sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_crime.record_classification(text,text,text,integer,text,text,text,text,bigint,text)
 TO sw_game_command;
GRANT SELECT ON sw_crime.classification_history,sw_crime.current_classification TO sw_incident_owner;
