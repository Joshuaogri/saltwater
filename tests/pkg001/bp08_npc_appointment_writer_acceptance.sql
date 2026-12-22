-- BP08 controlled NPC appointment writer security and integration contract.
-- This is a source-level acceptance check; it does not invent or appoint personnel.
\set ON_ERROR_STOP on
DO $bp08_npc_appointment$
DECLARE
  v_proc oid;
  v_definition text;
  v_acl text;
  v_trigger_definition text;
  v_qualification_definition text;
  v_missing_personnel_id uuid;
  v_post_id text;
  v_rejected boolean:=false;
BEGIN
  -- Resolve the exact declared signature directly. Text formatting from
  -- pg_get_function_identity_arguments is not a stable lookup contract.
  SELECT 'sw_police.appoint_npc_to_authorised_post(uuid,text,text,bigint,text,text,text,text,text)'::regprocedure::oid
    INTO STRICT v_proc;
  SELECT pg_get_functiondef(p.oid),coalesce(p.proacl::text,'')
    INTO STRICT v_definition,v_acl
  FROM pg_proc p
  WHERE p.oid=v_proc;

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

  IF to_regclass('sw_police.position_qualification_policy') IS NULL THEN
    RAISE EXCEPTION 'position qualification policy gate is missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.enforce_personnel_qualification_for_post()'::regprocedure)
    INTO STRICT v_qualification_definition;
  IF position('qualification policy is not configured for position' IN v_qualification_definition)=0
     OR position('required qualification policy has no effective requirements' IN v_qualification_definition)=0 THEN
    RAISE EXCEPTION 'NPC post appointment must fail closed when position qualification policy is absent or empty';
  END IF;

  SELECT pg_get_functiondef('sw_police.create_unit_membership_from_post()'::regprocedure)
    INTO STRICT v_trigger_definition;
  IF position('unit_membership' IN v_trigger_definition)=0
     OR position('authorised_post_component_owner_at' IN v_trigger_definition)=0 THEN
    RAISE EXCEPTION 'NPC post appointment must flow through the BP08 effective-dated membership integration';
  END IF;
  -- Runtime negative path: a random UUID with no BP06 personnel dossier
  -- must be rejected before creating an event, appointment or membership.
  v_missing_personnel_id:=gen_random_uuid();
  SELECT post_id INTO STRICT v_post_id
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-PATROL' AND post_status='vacant'
  ORDER BY post_id LIMIT 1;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_missing_personnel_id,v_post_id,'substantive',0,
      'test:bp08-invalid-bp06-identity','BP08:TEST:INVALID-BP06-IDENTITY',
      'Reject appointment without an authoritative BP06 personnel dossier',
      'BP08:TEST:INVALID-BP06-IDENTITY','BP08:TEST:INVALID-BP06-IDENTITY'
    );
    RAISE EXCEPTION 'BP08 accepted a post appointment without a BP06 personnel identity';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'NPC post appointment requires active established BP06 personnel' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected
     OR EXISTS(SELECT 1 FROM sw_police.career_post_appointment WHERE personnel_id=v_missing_personnel_id)
     OR EXISTS(SELECT 1 FROM sw_police.unit_membership WHERE personnel_id=v_missing_personnel_id)
     OR EXISTS(SELECT 1 FROM sw_core.simulation_event
               WHERE idempotency_key='BP08:TEST:INVALID-BP06-IDENTITY') THEN
    RAISE EXCEPTION 'invalid BP06 identity rejection left a partial event, appointment or membership';
  END IF;
END
$bp08_npc_appointment$;
SELECT 'BP08 NPC appointment writer security and membership integration acceptance passed' AS result;
