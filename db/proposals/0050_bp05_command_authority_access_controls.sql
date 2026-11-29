-- BP05 command-authority access controls.
-- Game roles receive read-only table access; the narrow handover writer is
-- SECURITY DEFINER and executable only by the command role.
BEGIN;

REVOKE ALL ON SCHEMA sw_police FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_police TO sw_game_readonly,sw_game_command;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_police FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_police FROM PUBLIC,sw_game_readonly,sw_game_command;

ALTER FUNCTION sw_police.record_organisation_command_handover(
  text,text,uuid,uuid,text,text,uuid,uuid,text,text,uuid,text,text,text,text,bigint,jsonb,text
) SECURITY DEFINER;
ALTER FUNCTION sw_police.record_organisation_command_handover(
  text,text,uuid,uuid,text,text,uuid,uuid,text,text,uuid,text,text,text,text,bigint,jsonb,text
) SET search_path=pg_catalog,sw_police,sw_core,sw_runtime;

ALTER FUNCTION sw_police.enqueue_organisation_command_handover_event() SECURITY DEFINER;
ALTER FUNCTION sw_police.enqueue_organisation_command_handover_event()
  SET search_path=pg_catalog,sw_police,sw_core,sw_runtime;

REVOKE ALL ON FUNCTION sw_police.record_organisation_command_handover(
  text,text,uuid,uuid,text,text,uuid,uuid,text,text,uuid,text,text,text,text,bigint,jsonb,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_organisation_command_handover(
  text,text,uuid,uuid,text,text,uuid,uuid,text,text,uuid,text,text,text,text,bigint,jsonb,text
) TO sw_game_command;

REVOKE ALL ON FUNCTION sw_police.enqueue_organisation_command_handover_event()
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.organisation_command_outgoing_authority_valid(
  text,uuid,text,uuid,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.organisation_command_incoming_authority_valid(
  text,uuid,text,uuid,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.organisation_command_handover_authoriser_valid(
  text,uuid,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;

-- Read APIs remain closed until BP42 provides purpose- and scope-filtered access.
-- No broad personnel or command-history read grant is issued here.

COMMIT;
