-- BP05 command-authority access controls.
-- Game roles receive read-only table access; the narrow handover writer is
-- SECURITY DEFINER and executable only by the command role.
BEGIN;

REVOKE ALL ON SCHEMA sw_police FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_police TO sw_game_readonly,sw_game_command;

REVOKE ALL ON ALL TABLES IN SCHEMA sw_police FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON ALL TABLES IN SCHEMA sw_police TO sw_game_readonly,sw_game_command;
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

GRANT EXECUTE ON FUNCTION sw_police.organisation_command_handover_history(text)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.organisation_command_handover_at_tick(text,bigint)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.personnel_service_at_tick(uuid,bigint)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.command_succession_candidates_at_tick(text,bigint)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.command_succession_candidates(text,bigint)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.acting_command_authority_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)
  TO sw_game_readonly,sw_game_command;

COMMIT;
