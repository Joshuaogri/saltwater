-- BP12 ownership, safe definer boundaries and narrow cross-blueprint grants.
ALTER TABLE sw_incident.incident OWNER TO sw_incident_owner;
ALTER TABLE sw_incident.incident_event OWNER TO sw_incident_owner;
ALTER TABLE sw_incident.incident_assessment OWNER TO sw_incident_owner;
ALTER TABLE sw_incident.incident_source_link OWNER TO sw_incident_owner;
ALTER TABLE sw_incident.incident_location OWNER TO sw_incident_owner;
ALTER TABLE sw_incident.incident_party OWNER TO sw_incident_owner;
ALTER TABLE sw_incident.incident_decision OWNER TO sw_incident_owner;
ALTER TABLE sw_incident.command_handover OWNER TO sw_incident_owner;
ALTER VIEW sw_incident.incident_current OWNER TO sw_incident_owner;
ALTER SEQUENCE sw_incident.incident_id_seq OWNER TO sw_incident_owner;

ALTER FUNCTION sw_incident.reject_incident_history_mutation() OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.guard_incident_update() OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.create_incident(text,text,text,text,text,integer,text,text,smallint,text,text,text,text,text,bigint) OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.record_incident_assessment(integer,text,smallint,text,text,text,text,text,text,uuid) OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.transition_incident(integer,text,text,text,text,text,integer,text) OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.add_incident_location(integer,text,text,text,integer,text,text,text,text,text,text,text) OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.incident_location_history(integer) OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.record_operational_timeline_event(integer,text,text,text,text,text,text,text,text,text,text) OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.operational_timeline(integer) OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.record_command_handover(integer,text,text,text,text,text,text,bigint,jsonb,text) OWNER TO sw_incident_owner;
ALTER FUNCTION sw_incident.command_handover_history(integer) OWNER TO sw_incident_owner;

ALTER FUNCTION sw_incident.create_incident(text,text,text,text,text,integer,text,text,smallint,text,text,text,text,text,bigint)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;
ALTER FUNCTION sw_incident.record_incident_assessment(integer,text,smallint,text,text,text,text,text,text,uuid)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;
ALTER FUNCTION sw_incident.transition_incident(integer,text,text,text,text,text,integer,text)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;
ALTER FUNCTION sw_incident.add_incident_location(integer,text,text,text,integer,text,text,text,text,text,text,text)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;
ALTER FUNCTION sw_incident.incident_location_history(integer)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;
ALTER FUNCTION sw_incident.record_operational_timeline_event(integer,text,text,text,text,text,text,text,text,text,text)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;
ALTER FUNCTION sw_incident.operational_timeline(integer)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;
ALTER FUNCTION sw_incident.record_command_handover(integer,text,text,text,text,text,text,bigint,jsonb,text)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;
ALTER FUNCTION sw_incident.command_handover_history(integer)
  SECURITY DEFINER SET search_path = pg_catalog, sw_incident, sw_core, sw_runtime, sw_geo, sw_people, sw_police;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_incident FROM PUBLIC, sw_game_command, sw_game_readonly, sw_comms_owner, sw_police_owner;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_incident FROM PUBLIC, sw_game_command, sw_game_readonly, sw_comms_owner, sw_police_owner;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA sw_incident FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_incident TO sw_game_command, sw_game_readonly, sw_comms_owner, sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_incident.create_incident(text,text,text,text,text,integer,text,text,smallint,text,text,text,text,text,bigint)
  TO sw_game_command, sw_comms_owner;
GRANT EXECUTE ON FUNCTION sw_incident.transition_incident(integer,text,text,text,text,text,integer,text)
  TO sw_game_command, sw_comms_owner;
GRANT EXECUTE ON FUNCTION sw_incident.record_incident_assessment(integer,text,smallint,text,text,text,text,text,text,uuid)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_incident.add_incident_location(integer,text,text,text,integer,text,text,text,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_incident.record_operational_timeline_event(integer,text,text,text,text,text,text,text,text,text,text)
  TO sw_game_command, sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_incident.record_command_handover(integer,text,text,text,text,text,text,bigint,jsonb,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_incident.incident_location_history(integer),
  sw_incident.operational_timeline(integer),
  sw_incident.command_handover_history(integer)
  TO sw_game_readonly;
GRANT SELECT ON sw_incident.incident_current TO sw_game_readonly;

RESET ROLE;
REVOKE sw_incident_owner FROM CURRENT_USER;
