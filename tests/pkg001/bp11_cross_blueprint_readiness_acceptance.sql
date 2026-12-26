-- BP11 cross-blueprint readiness contract acceptance.
-- Run only in a disposable database after proposals 0143, 0162, 0166,
-- 0183, 0196, 0197, 0203 and 0208 are applied in dependency order.
DO $accept$
DECLARE
  v_definition text;
BEGIN
  IF to_regclass('sw_police.bp09_communications_console') IS NULL
     OR to_regclass('sw_police.bp09_communications_channel') IS NULL
     OR to_regclass('sw_police.bp09_communications_recipient') IS NULL
     OR to_regclass('sw_property.bp04_interagency_service_registry') IS NULL
     OR to_regclass('sw_police.bp09_communications_fallback') IS NULL THEN
    RAISE EXCEPTION 'BP11 readiness owner registries are missing';
  END IF;

  IF to_regprocedure('sw_police.bp11_operator_action_ready(integer,bigint,text)') IS NULL
     OR to_regprocedure('sw_police.bp11_console_ready(text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp11_fallback_console_ready(text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp11_fallback_console_mapping_ready(text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp11_channel_ready(text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp11_channel_recipient_configured(text,bigint)') IS NULL
     OR to_regprocedure('sw_comms.bp11_interagency_service_available(text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)') IS NULL THEN
    RAISE EXCEPTION 'One or more BP11 cross-blueprint readiness functions are missing';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.bp11_operator_action_ready(integer,bigint,text)'::regprocedure
  ) INTO v_definition;
  IF position('roster_slot_eligibility_at_tick' IN v_definition)=0
     OR position('en_route' IN v_definition)=0
     OR position('on_scene' IN v_definition)=0
     OR position('qualification_state' IN v_definition)=0
     OR position('p_action_code' IN v_definition)=0
     OR position('unit_profile' IN v_definition)=0
     OR position('capability_codes' IN v_definition)=0
     OR position('career_rank_assignment' IN v_definition)=0
     OR position('rank_definition' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP08 eligibility, qualification or action-specific gate is missing';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('authorised' IN v_definition)=0
     OR position('paused' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP10/BP12 sign-off does not block all outstanding active dispatch states';
  END IF;
  IF position('field_activity' IN v_definition)=0
     OR position('field_activity_id' IN v_definition)=0
     OR position('handed_over' IN v_definition)=0
     OR position('operator_console_session' IN v_definition)=0
     OR position('sw_comms.contact' IN v_definition)=0
     OR position('transfer_pending' IN v_definition)=0
     OR position('message_recipient' IN v_definition)=0
     OR position('acknowledgement_state' IN v_definition)=0
     OR position('interagency_request' IN v_definition)=0
     OR position('responsibility_transferred' IN v_definition)=0
     OR position('ContactTransferAcknowledged' IN v_definition)=0
     OR position('transferred' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP10 deployment handover, acknowledged recipient workload, active contact or BP11 session sign-off check is missing';
  END IF;

  SELECT pg_get_functiondef(
    'sw_comms.bp11_interagency_service_available(text,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('bp04_interagency_service_registry' IN v_definition)=0
     OR position('service_outage' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP04 registry or BP11 outage overlay is missing';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.bp11_console_ready(text,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('resource_asset' IN v_definition)=0
     OR position('serviceable' IN v_definition)=0
     OR position('digital_entitlement_allows' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP09 console asset serviceability gate is missing';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.bp11_fallback_console_ready(text,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('bp09_communications_fallback' IN v_definition)=0
     OR position('bp11_console_ready' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP09 logical fallback console does not require live primary/fallback readiness';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.bp11_fallback_console_mapping_ready(text,text,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('bp09_communications_fallback' IN v_definition)=0
     OR position('bp11_console_ready' IN v_definition)=0
     OR position('p_primary_console_ref' IN v_definition)=0
     OR position('p_fallback_console_ref' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 exact fallback-console mapping readiness is not owner-backed';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.bp11_channel_ready(text,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('digital_entitlement_allows' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP09 channel entitlement gate is missing';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.bp11_channel_recipient_configured(text,bigint)'::regprocedure
  ) INTO v_definition;
  IF position('bp04_interagency_service_registry' IN v_definition)=0
     OR position('unit_profile' IN v_definition)=0
     OR position('personnel_service_current' IN v_definition)=0
     OR position('service_outage' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP09 recipient routing is not validated against BP04/BP06/BP08 owner records';
  END IF;

  IF sw_police.bp11_operator_action_ready(NULL,0,'contact.receive') IS DISTINCT FROM false
     OR sw_police.bp11_operator_can_sign_off(NULL,NULL,0) IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'BP11 readiness gates must fail closed for missing identity/session inputs';
  END IF;

  IF to_regclass('sw_comms.bp11_recovery_work_item') IS NULL THEN
    RAISE EXCEPTION 'BP11 restart reconciliation projection is missing';
  END IF;
  SELECT pg_get_viewdef('sw_comms.bp11_recovery_work_item'::regclass,true)
    INTO v_definition;
  IF position('contact' IN v_definition)=0
     OR position('unit_deployment' IN v_definition)=0
     OR position('message_recipient' IN v_definition)=0
     OR position('interagency_request' IN v_definition)=0
     OR position('service_outage' IN v_definition)=0
     OR position('operator_console_session' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 restart projection does not cover all durable unfinished work';
  END IF;

  IF to_regprocedure('sw_incident.operational_timeline(integer)') IS NULL THEN
    -- BP12 is a separate owner and is not installed in this fresh-schema
    -- package. BP11 must fail closed rather than create a competing incident master.
    IF to_regclass('sw_incident.incident') IS NOT NULL THEN
      RAISE EXCEPTION 'BP12 incident schema is partial: master exists without its timeline projection';
    END IF;
    SELECT pg_get_functiondef(p.oid) INTO v_definition
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_comms' AND p.proname='transition_contact'
    ORDER BY p.oid LIMIT 1;
    IF position('BP12 incident owner is not installed' IN coalesce(v_definition,''))=0 THEN
      RAISE EXCEPTION 'BP11 does not fail closed while BP12 incident owner is unavailable';
    END IF;
  ELSE
    SELECT pg_get_functiondef(
      'sw_incident.operational_timeline(integer)'::regprocedure
    ) INTO v_definition;
    IF position('field_activity_handover' IN v_definition)=0
       OR position('FIELD_ACTIVITY_HANDED_OVER' IN v_definition)=0
       OR position('receiving_deployment_id' IN v_definition)=0 THEN
      RAISE EXCEPTION 'BP12 timeline does not project accepted BP10 handovers';
    END IF;
  END IF;
END
$accept$;
