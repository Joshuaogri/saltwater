-- BP11 interagency availability reader and narrowly scoped police-owner read grants.
-- BP04 remains the service registry owner; BP11 outage state is the availability overlay.
BEGIN;

CREATE FUNCTION sw_comms.bp11_interagency_service_available(
 p_service_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_property
AS $bp04_service$
 SELECT p_service_ref IS NOT NULL AND p_tick IS NOT NULL AND p_tick>=0
   AND EXISTS (
     SELECT 1
     FROM sw_property.bp04_interagency_service_registry s
     WHERE s.service_ref=p_service_ref
       AND s.operational_state='available'
       AND s.valid_from_tick<=p_tick
       AND (s.valid_until_tick IS NULL OR s.valid_until_tick>p_tick)
       AND NOT EXISTS (
         SELECT 1 FROM sw_comms.service_outage o
         WHERE o.service_code=s.service_code
           AND o.state='open'
           AND o.effective_tick<=p_tick
       )
   )
$bp04_service$;

REVOKE ALL ON FUNCTION sw_comms.bp11_interagency_service_available(text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.bp11_interagency_service_available(text,bigint) TO sw_game_command;

-- The BP10-owned sign-off/readiness functions are SECURITY DEFINER under
-- sw_police_owner. Grant only the exact communications rows those functions read.
GRANT USAGE ON SCHEMA sw_comms TO sw_police_owner;
GRANT SELECT ON sw_comms.contact,sw_comms.contact_event,
 sw_comms.message,sw_comms.message_recipient,
 sw_comms.interagency_request,sw_comms.operator_console_session,
 sw_comms.service_outage TO sw_police_owner;

COMMENT ON FUNCTION sw_comms.bp11_interagency_service_available(text,bigint) IS
 'Returns true only for an existing BP04-registered service that is tick-valid and available, with no open BP11 outage. Does not create agencies or infer service capacity.';

COMMIT;
