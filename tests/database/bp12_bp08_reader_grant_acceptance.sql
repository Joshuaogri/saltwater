\set ON_ERROR_STOP on
DO $accept$
BEGIN
 IF NOT has_column_privilege('sw_police_owner','sw_incident.incident','incident_id','SELECT')
    OR NOT has_column_privilege('sw_police_owner','sw_incident.incident_location','incident_id','SELECT')
    OR NOT has_column_privilege('sw_game_command','sw_incident.incident','category_code','SELECT')
    OR NOT has_column_privilege('sw_game_command','sw_incident.incident_location','source_ref','SELECT')
    OR NOT has_function_privilege('sw_police_owner','sw_incident.add_incident_location(integer,text,text,text,integer,text,text,text,text,text,text,text)','EXECUTE') THEN
  RAISE EXCEPTION 'BP12 BP08/dispatch read grants are missing';
 END IF;
 IF has_table_privilege('sw_game_command','sw_incident.incident','INSERT')
    OR has_table_privilege('sw_game_command','sw_incident.incident','UPDATE')
    OR has_table_privilege('sw_game_command','sw_incident.incident','DELETE')
    OR has_table_privilege('sw_game_command','sw_incident.incident_location','INSERT')
    OR has_table_privilege('sw_game_command','sw_incident.incident_location','UPDATE')
    OR has_table_privilege('sw_game_command','sw_incident.incident_location','DELETE') THEN
  RAISE EXCEPTION 'BP12 direct incident DML was exposed to game command';
 END IF;
END
$accept$;
