-- BP08 one-call roster publication for the autonomous simulation Director.
-- Existing lifecycle checks remain authoritative; NPC unit command is no longer asked to
-- perform three separate game-command interactions.
BEGIN;

CREATE FUNCTION sw_police.publish_duty_roster_plan_automatically(
 p_roster_plan_id uuid,
 p_actor_personnel_id uuid,
 p_authority_ref text,
 p_source_ref text,
 p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08_director_roster$
DECLARE v_result uuid;
BEGIN
 IF p_roster_plan_id IS NULL OR p_actor_personnel_id IS NULL
 OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'BP08 Director roster publication requires plan, active NPC command authority and stable source/idempotency references';
 END IF;

 PERFORM sw_police.transition_duty_roster_plan(
   p_roster_plan_id,'submit',p_actor_personnel_id,p_authority_ref,NULL,
   'Director-managed NPC roster publication',p_source_ref||':submit',p_idempotency_key||':submit'
 );
 PERFORM sw_police.transition_duty_roster_plan(
   p_roster_plan_id,'authorise',p_actor_personnel_id,p_authority_ref,'BP08:DIRECTOR_AUTO',
   'Director automatic authorisation under approved BP33 work/rest policy',
   p_source_ref||':authorise',p_idempotency_key||':authorise'
 );
 SELECT sw_police.transition_duty_roster_plan(
   p_roster_plan_id,'publish',p_actor_personnel_id,p_authority_ref,NULL,
   'Director-managed NPC roster publication after eligibility and coverage checks',
   p_source_ref||':publish',p_idempotency_key||':publish'
 ) INTO v_result;
 RETURN v_result;
END
$bp08_director_roster$;

REVOKE ALL ON FUNCTION sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text)
 TO sw_game_command;

COMMENT ON FUNCTION sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text) IS
 'Single-call Director workflow for NPC roster publication. Reuses the existing controlled submit/authorise/publish transitions and therefore preserves unit command authority, approved BP33 work/rest policy, full staffing, and consolidated NPC eligibility checks. BP08:DIRECTOR_AUTO denotes automated in-simulation authorisation, not a player approval.';

COMMIT;
