DO $bp11$
DECLARE
  v_definition text;
BEGIN
  IF to_regclass('sw_police.dispatch_route_assessment') IS NULL
     OR to_regclass('sw_police.dispatch_route_assessment_history_idx') IS NULL THEN
    RAISE EXCEPTION 'BP11 append-only route history table/index missing';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM pg_constraint c
    JOIN pg_class t ON t.oid=c.conrelid
    JOIN pg_namespace n ON n.oid=t.relnamespace
    WHERE n.nspname='sw_police'
      AND t.relname='dispatch_route_assessment'
      AND c.contype='u'
      AND pg_get_constraintdef(c.oid)='UNIQUE (deployment_id)'
  ) THEN
    RAISE EXCEPTION 'BP11 route history must allow multiple assessments per deployment';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint c
    JOIN pg_class t ON t.oid=c.conrelid
    JOIN pg_namespace n ON n.oid=t.relnamespace
    WHERE n.nspname='sw_police'
      AND t.relname='dispatch_route_assessment'
      AND c.contype='u'
      AND pg_get_constraintdef(c.oid)='UNIQUE (idempotency_key)'
  ) THEN
    RAISE EXCEPTION 'BP11 route history must retain idempotency-key uniqueness';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)'::regprocedure
  ) INTO v_definition;
  IF position('WHERE a.idempotency_key=p_idempotency_key' IN v_definition)=0
     OR position('a.deployment_id=p_deployment_id OR a.idempotency_key' IN v_definition)>0 THEN
    RAISE EXCEPTION 'BP11 route reassessment must replay by idempotency key without blocking a later destination correction';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid='sw_police.dispatch_route_assessment'::regclass
      AND pg_get_constraintdef(c.oid) LIKE '%npc-director:%'
  ) OR position('npc-director:' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 route evidence must attribute the trusted NPC Director without impersonating an officer';
  END IF;

  IF position('start_tick>p_effective_tick' IN v_definition)=0
     OR position('start_tick<>p_effective_tick' IN v_definition)>0 THEN
    RAISE EXCEPTION 'BP11 must allow a new current-tick route assessment after deployment start';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.dispatch_route_assessment'::regclass
      AND tgname='dispatch_route_assessment_append_only'
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'BP11 route assessments must remain append-only';
  END IF;

  -- Corrected destination delivery is a separate acknowledged task update.
  IF to_regclass('sw_police.dispatch_route_update_acknowledgement') IS NULL
     OR to_regclass('sw_police.dispatch_route_update_queue') IS NULL
     OR to_regprocedure('sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.record_dispatch_route_correction(uuid,integer,text,text,bigint,jsonb,text,text,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP11 corrected-destination bridge, pending-update queue or crew acknowledgement writer missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.dispatch_route_update_acknowledgement'::regclass
      AND tgname='dispatch_route_update_ack_append_only'
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'BP11 corrected-route acknowledgements must be append-only';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,text,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('v_runtime.world_tick<>p_effective_tick' IN v_definition)=0
     OR position('WHERE a.assessment_id=p_assessment_id' IN v_definition)=0
     OR position('current_route.assessment_id' IN v_definition)=0
     OR position('v_person_id' IN v_definition)=0
     OR position('unit_deployment_member' IN v_definition)=0
     OR position('pg_advisory_xact_lock' IN v_definition)=0
     OR position('DISPATCH_ROUTE_UPDATE_ACKNOWLEDGED' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 route update acknowledgement must be current-tick, latest-route, assigned-crew-only, idempotent and event-backed';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.record_dispatch_route_correction(uuid,integer,text,text,bigint,jsonb,text,text,text,text,text,text)'::regprocedure
  ) INTO v_definition;
  IF position('sw_incident.add_incident_location' IN v_definition)=0
     OR position('record_dispatch_route_assessment' IN v_definition)=0
     OR position('FOR UPDATE' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 corrected destination must append BP12 location and fresh route atomically under deployment lock';
  END IF;

END
$bp11$;
SELECT 'BP11 append-only route history acceptance passed' AS result;
