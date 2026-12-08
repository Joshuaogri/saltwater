-- Opening roster publication consumes the three separately approved
-- tick-zero delegation scopes; no single authority is widened to all actions.
BEGIN;



REVOKE ALL ON FUNCTION sw_police.publish_duty_roster_plan_automatically(
  uuid,uuid,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.publish_duty_roster_plan_automatically(
  uuid,uuid,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.publish_duty_roster_plan_automatically(
  uuid,uuid,text,text,text,text,text,text
) IS 'NPC Director publication using distinct unit-scoped submit, authorise and publish delegations. The publish delegation also authorises controlled roster-slot assignments; no delegation scope is broadened.';

COMMIT;
