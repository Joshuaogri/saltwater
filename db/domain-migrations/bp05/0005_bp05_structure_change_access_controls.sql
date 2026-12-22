-- BP05 structure-change writer access controls.
-- Only the trusted game-command role may execute the controlled structural
-- change entry point. The function runs with its migration-owner privileges
-- under a fixed search path; direct table writes remain revoked by proposal 0050.
BEGIN;

ALTER FUNCTION sw_police.apply_organisation_component_change(
  text,text,bigint,text,text,text,text,text,text,jsonb,text,text
) SECURITY DEFINER;
ALTER FUNCTION sw_police.apply_organisation_component_change(
  text,text,bigint,text,text,text,text,text,text,jsonb,text,text
) SET search_path=pg_catalog,sw_police,sw_core,sw_runtime;

REVOKE ALL ON FUNCTION sw_police.apply_organisation_component_change(
  text,text,bigint,text,text,text,text,text,text,jsonb,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.apply_organisation_component_change(
  text,text,bigint,text,text,text,text,text,text,jsonb,text,text
) TO sw_game_command;

-- Trigger-only integrity helpers are not application entry points.
REVOKE ALL ON FUNCTION sw_police.reject_structure_change_mutation()
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.reject_reporting_relationship_conflict()
  FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMIT;
