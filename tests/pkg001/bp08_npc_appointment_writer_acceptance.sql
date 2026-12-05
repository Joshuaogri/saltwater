-- BP08 controlled NPC appointment writer security and integration contract.
-- This is a source-level acceptance check; it does not invent or appoint personnel.
\set ON_ERROR_STOP on
DO $bp08_npc_appointment$
DECLARE
  v_proc oid;
  v_definition text;
  v_acl text;
  v_trigger_definition text;
BEGIN
  SELECT p.oid, pg_get_functiondef(p.oid),
         coalesce(p.proacl::text,'')
    INTO STRICT v_proc, v_definition, v_acl
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='sw_police'
    AND p.proname='appoint_npc_to_authorised_post'
    AND pg_get_function_identity_arguments(p.oid)=
      'p_personnel_id uuid, p_post_id text, p_appointment_type text, p_effective_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text';

  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid=v_proc) THEN
    RAISE EXCEPTION 'NPC appointment writer must execute as a controlled SECURITY DEFINER function';
  END IF;
  IF NOT has_function_privilege('sw_game_command',v_proc,'EXECUTE') THEN
    RAISE EXCEPTION 'NPC appointment writer must be executable by the game command role';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM aclexplode(coalesce(
      (SELECT proacl FROM pg_proc WHERE oid=v_proc),
      acldefault('f',(SELECT proowner FROM pg_proc WHERE oid=v_proc))
    )) acl
    WHERE acl.grantee=0 AND acl.privilege_type='EXECUTE'
  ) THEN
    RAISE EXCEPTION 'NPC appointment writer must not be executable by PUBLIC';
  END IF;

  IF position('service_status' IN v_definition)=0
     OR position('service_standing' IN v_definition)=0
     OR position('player-bound identities cannot' IN v_definition)=0
     OR position('career_status' IN v_definition)=0
     OR position('authorised_post_occupancy_at_tick' IN v_definition)=0
     OR position('player_controlled' IN v_definition)=0
     OR position('idempotency_key' IN v_definition)=0
     OR position('current simulation tick' IN v_definition)=0 THEN
    RAISE EXCEPTION 'NPC appointment writer is missing an authoritative personnel, career, player-exclusion, occupancy, time or provenance guard';
  END IF;

  SELECT pg_get_functiondef('sw_police.create_unit_membership_from_post()'::regprocedure)
    INTO STRICT v_trigger_definition;
  IF position('unit_membership' IN v_trigger_definition)=0
     OR position('authorised_post_component_owner_at' IN v_trigger_definition)=0 THEN
    RAISE EXCEPTION 'NPC post appointment must flow through the BP08 effective-dated membership integration';
  END IF;
END
$bp08_npc_appointment$;
SELECT 'BP08 NPC appointment writer security and membership integration acceptance passed' AS result;
