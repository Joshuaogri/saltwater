-- BP04 migration 0036: least-privilege game access and future-object defaults.
BEGIN;

REVOKE ALL ON SCHEMA sw_property FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_property
  TO sw_game_readonly,sw_game_command,sw_schema_verifier;

-- Game roles can inspect BP04-owned world data but cannot directly mutate it.
REVOKE ALL ON ALL TABLES IN SCHEMA sw_property FROM PUBLIC;
GRANT SELECT ON ALL TABLES IN SCHEMA sw_property
  TO sw_game_readonly,sw_game_command,sw_schema_verifier;
REVOKE ALL ON sw_property.bp04_schema_migration
  FROM PUBLIC,sw_game_readonly,sw_game_command,sw_schema_verifier;

-- Stored routines are private by default. The approved NPC Director writer is
-- the only BP04 mutation function currently exposed to the command role.
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_property
  FROM PUBLIC,sw_game_readonly,sw_game_command,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_property.record_business_operational_event(
  text,text,text,bigint,bigint,text,text,text,jsonb
) TO sw_game_command;

ALTER DEFAULT PRIVILEGES FOR ROLE sw_property_owner IN SCHEMA sw_property
  GRANT SELECT ON TABLES TO sw_game_readonly,sw_game_command,sw_schema_verifier;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_property_owner IN SCHEMA sw_property
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

COMMIT;
