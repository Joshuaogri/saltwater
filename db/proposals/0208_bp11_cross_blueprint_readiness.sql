-- BP11 cross-blueprint readiness integration.
-- BP08 owns operator duty/qualification eligibility; BP09 owns console/channel
-- readiness; BP04 owns partner registration; BP10 owns accepted handovers and
-- BP12 projects those accepted events into incident history.
-- Proposal only: never applied to Neon by this change. No fictional assets or
-- agencies are pre-seeded; an absent registration always fails closed.
BEGIN;

-- BP04 and BP09 registries are created by their owning proposals 0219 and 0220.
-- BP11 reads these canonical owner records; it does not create shadow registries.

CREATE FUNCTION sw_police.bp11_operator_action_ready(
 p_person_id integer,p_tick bigint,p_action_code text
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
 SELECT coalesce((
   p_person_id IS NOT NULL AND p_person_id>0
   AND p_tick IS NOT NULL AND p_tick>=0
   AND p_action_code IS NOT NULL AND (
     p_action_code LIKE 'console.open:%' OR
     p_action_code LIKE 'console.resume:%' OR
     p_action_code='console.sign_off' OR
     p_action_code LIKE 'contact.%' OR
     p_action_code LIKE 'message.%' OR
     p_action_code LIKE 'interagency.%' OR
     p_action_code LIKE 'outage.%'
   )
   AND EXISTS (
 ELSE EXISTS (
   SELECT 1
   FROM sw_police.duty_roster_assignment a
   JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
   JOIN sw_police.personnel_service_current p USING(personnel_id)
   JOIN sw_police.roster_slot_eligibility_at_tick(p_tick) e
     ON e.shift_instance_id=a.shift_instance_id
    AND e.coverage_slot_id=a.coverage_slot_id
    AND e.personnel_id=a.personnel_id
   WHERE p.person_id=p_person_id
     AND a.assignment_state='assigned'
     AND s.start_tick<=p_tick AND s.end_tick>p_tick
     AND e.eligibility_state='eligible_for_controlled_assignment_only'
     AND e.qualification_state='verified'
     AND EXISTS (
       SELECT 1
       FROM sw_police.unit_membership operator_membership
       JOIN sw_police.unit_profile operator_unit
         ON operator_unit.unit_id=operator_membership.unit_id
       WHERE operator_membership.personnel_id=a.personnel_id
         AND operator_membership.effective_from_tick<=p_tick
         AND (operator_membership.actual_end_tick IS NULL
              OR operator_membership.actual_end_tick>=p_tick)
         AND CASE
           WHEN p_action_code IN ('console.open:call_taker','console.resume:call_taker')
             OR p_action_code LIKE 'contact.%'
             THEN operator_unit.capability_codes @> ARRAY['call_taking']
           WHEN p_action_code IN ('console.open:dispatcher','console.resume:dispatcher')
             OR p_action_code LIKE 'interagency.%'
             THEN operator_unit.capability_codes @> ARRAY['dispatch']
           WHEN p_action_code IN ('console.open:radio_operator','console.resume:radio_operator')
             OR p_action_code LIKE 'message.%' OR p_action_code LIKE 'outage.%'
             THEN operator_unit.capability_codes @> ARRAY['radio_control']
           WHEN p_action_code IN ('console.open:combined_operator','console.resume:combined_operator')
             THEN operator_unit.capability_codes @> ARRAY['call_taking','dispatch']
           WHEN p_action_code IN ('console.open:supervisor','console.resume:supervisor')
             THEN operator_unit.capability_codes @> ARRAY['dispatch']
           WHEN p_action_code='console.sign_off'
             THEN operator_unit.capability_codes && ARRAY['call_taking','dispatch','radio_control']
           ELSE false
         END
         AND (
         p_action_code NOT IN ('console.open:supervisor','console.resume:supervisor')
         OR EXISTS (
           SELECT 1
           FROM sw_police.career_episode ce
           JOIN sw_police.career_current_rank cr
             ON cr.career_id=ce.career_id AND cr.personnel_id=ce.personnel_id
           JOIN sw_police.rank_definition rd ON rd.rank_code=cr.rank_code
           WHERE ce.personnel_id=operator_membership.personnel_id
             AND ce.career_status='active'
             AND rd.rank_order>=2
             AND rd.rank_group IN ('supervisory','management','executive')
         )
       )
     )
     AND NOT EXISTS (
       SELECT 1
       FROM sw_police.unit_deployment_member dm
       JOIN sw_police.unit_deployment d USING(deployment_id)
       JOIN sw_police.unit_membership dm_membership USING(membership_id)
       JOIN sw_police.personnel_service_current active_person
         ON active_person.personnel_id=dm_membership.personnel_id
       JOIN sw_police.field_activity fa USING(deployment_id)
       WHERE active_person.person_id=p_person_id
         AND dm_membership.personnel_id=active_person.personnel_id
         AND dm.assigned_tick<=p_tick
         AND (dm.released_tick IS NULL OR dm.released_tick>=p_tick)
         AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
         AND fa.status IN ('en_route','on_scene')
     )
  )),false)
$bp08$;

CREATE FUNCTION sw_police.bp11_console_ready(p_console_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_console$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp09_communications_console c
   JOIN sw_police.resource_asset a ON a.asset_id::text=c.asset_id
   WHERE c.console_ref=p_console_ref
     AND c.operational_state='operational'
     AND c.updated_tick<=p_tick
     AND a.lifecycle_state='allocated'
     AND a.serviceability_state='serviceable'
 )
$bp09_console$;

CREATE FUNCTION sw_police.bp11_channel_ready(p_channel_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_channel$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp09_communications_channel c
   WHERE c.channel_ref=p_channel_ref
     AND c.operational_state='operational'
     AND c.updated_tick<=p_tick
     AND sw_police.digital_entitlement_allows(
       c.digital_resource_code,'device',c.entitlement_subject_ref,
       c.channel_ref,p_tick
     )
 )
$bp09_channel$;

CREATE FUNCTION sw_police.bp11_channel_recipient_configured(p_recipient_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_recipient$
 SELECT EXISTS (
   SELECT 1 FROM sw_police.bp09_communications_recipient r
   WHERE r.recipient_ref=p_recipient_ref
     AND r.operational_state='enabled'
     AND r.valid_from_tick<=p_tick
     AND (r.valid_until_tick IS NULL OR r.valid_until_tick>p_tick)
 )
$bp09_recipient$;

CREATE FUNCTION sw_comms.bp11_interagency_service_available(p_service_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_police
AS $bp04_service$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp04_interagency_service_registry s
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

CREATE FUNCTION sw_police.bp11_operator_can_sign_off(
 p_person_id integer,p_session_id uuid,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_comms
AS $bp10_bp12$
 SELECT CASE WHEN p_person_id IS NULL OR p_person_id<1 OR p_session_id IS NULL
   OR p_tick IS NULL OR p_tick<0 THEN false
 ELSE EXISTS (
   SELECT 1 FROM sw_comms.operator_console_session s
   WHERE s.session_id=p_session_id
     AND s.actor_ref='officer-person:'||p_person_id::text
     AND s.state='open'
 )
 AND NOT EXISTS (
   SELECT 1 FROM sw_comms.contact c
   WHERE c.actor_ref='officer-person:'||p_person_id::text
     AND c.current_state IN ('received','queued','answered','assessed','transfer_pending')
 )
 AND NOT EXISTS (
   SELECT 1
   FROM sw_comms.message m
   JOIN sw_comms.message_recipient r USING(message_id)
   WHERE m.actor_ref='officer-person:'||p_person_id::text
     AND (r.acknowledgement_state<>'acknowledged' OR r.delivery_state='failed')
 )
 AND NOT EXISTS (
   SELECT 1
   FROM sw_comms.interagency_request request
   WHERE request.actor_ref='officer-person:'||p_person_id::text
     AND (request.state<>'accepted' OR NOT request.responsibility_transferred)
 )
 AND NOT EXISTS (
   SELECT 1
   FROM sw_police.unit_deployment_member dm
   JOIN sw_police.unit_deployment d USING(deployment_id)
   JOIN sw_police.unit_membership dm_membership USING(membership_id)
   JOIN sw_police.personnel_service_current p
     ON p.personnel_id=dm_membership.personnel_id
   LEFT JOIN sw_police.field_activity fa USING(deployment_id)
   WHERE p.person_id=p_person_id
     AND dm_membership.personnel_id=p.personnel_id
     AND dm.assigned_tick<=p_tick
     AND (dm.released_tick IS NULL OR dm.released_tick>=p_tick)
     AND d.deployment_type='incident'
     AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
     AND (fa.field_activity_id IS NULL OR fa.status<>'handed_over')
 )
 END
$bp10_bp12$;

REVOKE ALL ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp04_interagency_service_registry FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text),
 sw_police.bp11_console_ready(text,bigint),
 sw_police.bp11_channel_ready(text,bigint),
 sw_police.bp11_channel_recipient_configured(text,bigint),
 sw_comms.bp11_interagency_service_available(text,bigint),
 sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)
 FROM PUBLIC;
GRANT SELECT ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp04_interagency_service_registry TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text),
 sw_police.bp11_console_ready(text,bigint),
 sw_police.bp11_channel_ready(text,bigint),
 sw_police.bp11_channel_recipient_configured(text,bigint),
 sw_comms.bp11_interagency_service_available(text,bigint),
 sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)
 TO sw_game_command;

COMMENT ON TABLE sw_police.bp04_interagency_service_registry IS
 'BP04-owned fictional interagency service register. Availability is tick-bound and overridden by an open BP11 outage.';
COMMENT ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text) IS
 'BP11 delegates duty, assigned shift, qualifications, membership, leave and work/rest eligibility to BP08; active on-scene workload blocks new operator actions.';
COMMENT ON FUNCTION sw_police.bp11_operator_can_sign_off(integer,uuid,bigint) IS
 'BP11 sign-off gate requires the open operator session, no live contact still owned by the operator, and no active incident deployment lacking an accepted BP10 handover. Deployments without a field-activity row also block sign-off. BP12 projects accepted handovers into the incident timeline.';

COMMIT;

   THEN false
 ELSE EXISTS (
   SELECT 1
   FROM sw_police.duty_roster_assignment a
   JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
   JOIN sw_police.personnel_service_current p USING(personnel_id)
   JOIN sw_police.roster_slot_eligibility_at_tick(p_tick) e
     ON e.shift_instance_id=a.shift_instance_id
    AND e.coverage_slot_id=a.coverage_slot_id
    AND e.personnel_id=a.personnel_id
   WHERE p.person_id=p_person_id
     AND a.assignment_state='assigned'
     AND s.start_tick<=p_tick AND s.end_tick>p_tick
     AND e.eligibility_state='eligible_for_controlled_assignment_only'
     AND e.qualification_state='verified'
     AND NOT EXISTS (
       SELECT 1
       FROM sw_police.unit_deployment_member dm
       JOIN sw_police.unit_deployment d USING(deployment_id)
       JOIN sw_police.unit_membership dm_membership USING(membership_id)
       JOIN sw_police.personnel_service_current active_person
         ON active_person.personnel_id=dm_membership.personnel_id
       JOIN sw_police.field_activity fa USING(deployment_id)
       WHERE active_person.person_id=p_person_id
         AND dm_membership.personnel_id=active_person.personnel_id
         AND dm.assigned_tick<=p_tick
         AND (dm.released_tick IS NULL OR dm.released_tick>=p_tick)
         AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
         AND fa.status IN ('en_route','on_scene')
     )
 )
 END
$bp08$;

CREATE FUNCTION sw_police.bp11_console_ready(p_console_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_console$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp09_communications_console c
   JOIN sw_police.resource_asset a ON a.asset_id::text=c.asset_id
   WHERE c.console_ref=p_console_ref
     AND c.operational_state='operational'
     AND c.updated_tick<=p_tick
     AND a.lifecycle_state='allocated'
     AND a.serviceability_state='serviceable'
 )
$bp09_console$;

CREATE FUNCTION sw_police.bp11_channel_ready(p_channel_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_channel$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp09_communications_channel c
   WHERE c.channel_ref=p_channel_ref
     AND c.operational_state='operational'
     AND c.updated_tick<=p_tick
     AND sw_police.digital_entitlement_allows(
       c.digital_resource_code,'device',c.entitlement_subject_ref,
       c.channel_ref,p_tick
     )
 )
$bp09_channel$;

CREATE FUNCTION sw_police.bp11_channel_recipient_configured(p_recipient_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_recipient$
 SELECT EXISTS (
   SELECT 1 FROM sw_police.bp09_communications_recipient r
   WHERE r.recipient_ref=p_recipient_ref
     AND r.operational_state='enabled'
     AND r.valid_from_tick<=p_tick
     AND (r.valid_until_tick IS NULL OR r.valid_until_tick>p_tick)
 )
$bp09_recipient$;

CREATE FUNCTION sw_comms.bp11_interagency_service_available(p_service_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_police
AS $bp04_service$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp04_interagency_service_registry s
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

CREATE FUNCTION sw_police.bp11_operator_can_sign_off(
 p_person_id integer,p_session_id uuid,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_comms
AS $bp10_bp12$
 SELECT CASE WHEN p_person_id IS NULL OR p_person_id<1 OR p_session_id IS NULL
   OR p_tick IS NULL OR p_tick<0 THEN false
 ELSE EXISTS (
   SELECT 1 FROM sw_comms.operator_console_session s
   WHERE s.session_id=p_session_id
     AND s.actor_ref='officer-person:'||p_person_id::text
     AND s.state='open'
 )
 AND NOT EXISTS (
   SELECT 1 FROM sw_comms.contact c
   WHERE c.actor_ref='officer-person:'||p_person_id::text
     AND c.current_state IN ('received','queued','answered','assessed','transfer_pending')
 )
 AND NOT EXISTS (
   SELECT 1
   FROM sw_police.unit_deployment_member dm
   JOIN sw_police.unit_deployment d USING(deployment_id)
   JOIN sw_police.unit_membership dm_membership USING(membership_id)
   JOIN sw_police.personnel_service_current p
     ON p.personnel_id=dm_membership.personnel_id
   LEFT JOIN sw_police.field_activity fa USING(deployment_id)
   WHERE p.person_id=p_person_id
     AND dm_membership.personnel_id=p.personnel_id
     AND dm.assigned_tick<=p_tick
     AND (dm.released_tick IS NULL OR dm.released_tick>=p_tick)
     AND d.deployment_type='incident'
     AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
     AND (fa.field_activity_id IS NULL OR fa.status<>'handed_over')
 )
 END
$bp10_bp12$;

REVOKE ALL ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp04_interagency_service_registry FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text),
 sw_police.bp11_console_ready(text,bigint),
 sw_police.bp11_channel_ready(text,bigint),
 sw_police.bp11_channel_recipient_configured(text,bigint),
 sw_comms.bp11_interagency_service_available(text,bigint),
 sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)
 FROM PUBLIC;
GRANT SELECT ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp04_interagency_service_registry TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text),
 sw_police.bp11_console_ready(text,bigint),
 sw_police.bp11_channel_ready(text,bigint),
 sw_police.bp11_channel_recipient_configured(text,bigint),
 sw_comms.bp11_interagency_service_available(text,bigint),
 sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)
 TO sw_game_command;

COMMENT ON TABLE sw_police.bp04_interagency_service_registry IS
 'BP04-owned fictional interagency service register. Availability is tick-bound and overridden by an open BP11 outage.';
COMMENT ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text) IS
 'BP11 delegates duty, assigned shift, qualifications, membership, leave and work/rest eligibility to BP08; active on-scene workload blocks new operator actions.';
COMMENT ON FUNCTION sw_police.bp11_operator_can_sign_off(integer,uuid,bigint) IS
 'BP11 sign-off gate requires the open operator session, no live contact still owned by the operator, and no active incident deployment lacking an accepted BP10 handover. Deployments without a field-activity row also block sign-off. BP12 projects accepted handovers into the incident timeline.';

COMMIT;
) THEN false
 ELSE EXISTS (
   SELECT 1
   FROM sw_police.duty_roster_assignment a
   JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
   JOIN sw_police.personnel_service_current p USING(personnel_id)
   JOIN sw_police.roster_slot_eligibility_at_tick(p_tick) e
     ON e.shift_instance_id=a.shift_instance_id
    AND e.coverage_slot_id=a.coverage_slot_id
    AND e.personnel_id=a.personnel_id
   WHERE p.person_id=p_person_id
     AND a.assignment_state='assigned'
     AND s.start_tick<=p_tick AND s.end_tick>p_tick
     AND e.eligibility_state='eligible_for_controlled_assignment_only'
     AND e.qualification_state='verified'
     AND EXISTS (
       SELECT 1
       FROM sw_police.unit_membership operator_membership
       JOIN sw_police.unit_profile operator_unit
         ON operator_unit.unit_id=operator_membership.unit_id
       WHERE operator_membership.personnel_id=a.personnel_id
         AND operator_membership.effective_from_tick<=p_tick
         AND (operator_membership.actual_end_tick IS NULL
              OR operator_membership.actual_end_tick>=p_tick)
         AND CASE
           WHEN p_action_code IN ('console.open:call_taker','console.resume:call_taker')
             OR p_action_code LIKE 'contact.%'
             THEN operator_unit.capability_codes @> ARRAY['call_taking']
           WHEN p_action_code IN ('console.open:dispatcher','console.resume:dispatcher')
             OR p_action_code LIKE 'interagency.%'
             THEN operator_unit.capability_codes @> ARRAY['dispatch']
           WHEN p_action_code IN ('console.open:radio_operator','console.resume:radio_operator')
             OR p_action_code LIKE 'message.%' OR p_action_code LIKE 'outage.%'
             THEN operator_unit.capability_codes @> ARRAY['radio_control']
           WHEN p_action_code IN ('console.open:combined_operator','console.resume:combined_operator')
             THEN operator_unit.capability_codes @> ARRAY['call_taking','dispatch']
           WHEN p_action_code IN ('console.open:supervisor','console.resume:supervisor')
             THEN operator_unit.capability_codes @> ARRAY['dispatch']
           WHEN p_action_code='console.sign_off'
             THEN operator_unit.capability_codes && ARRAY['call_taking','dispatch','radio_control']
           ELSE false
         END
     )
     AND NOT EXISTS (
       SELECT 1
       FROM sw_police.unit_deployment_member dm
       JOIN sw_police.unit_deployment d USING(deployment_id)
       JOIN sw_police.unit_membership dm_membership USING(membership_id)
       JOIN sw_police.personnel_service_current active_person
         ON active_person.personnel_id=dm_membership.personnel_id
       JOIN sw_police.field_activity fa USING(deployment_id)
       WHERE active_person.person_id=p_person_id
         AND dm_membership.personnel_id=active_person.personnel_id
         AND dm.assigned_tick<=p_tick
         AND (dm.released_tick IS NULL OR dm.released_tick>=p_tick)
         AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
         AND fa.status IN ('en_route','on_scene')
     )
 )
 END
$bp08$;

CREATE FUNCTION sw_police.bp11_console_ready(p_console_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_console$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp09_communications_console c
   JOIN sw_police.resource_asset a ON a.asset_id::text=c.asset_id
   WHERE c.console_ref=p_console_ref
     AND c.operational_state='operational'
     AND c.updated_tick<=p_tick
     AND a.lifecycle_state='allocated'
     AND a.serviceability_state='serviceable'
 )
$bp09_console$;

CREATE FUNCTION sw_police.bp11_channel_ready(p_channel_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_channel$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp09_communications_channel c
   WHERE c.channel_ref=p_channel_ref
     AND c.operational_state='operational'
     AND c.updated_tick<=p_tick
     AND sw_police.digital_entitlement_allows(
       c.digital_resource_code,'device',c.entitlement_subject_ref,
       c.channel_ref,p_tick
     )
 )
$bp09_channel$;

CREATE FUNCTION sw_police.bp11_channel_recipient_configured(p_recipient_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_recipient$
 SELECT EXISTS (
   SELECT 1 FROM sw_police.bp09_communications_recipient r
   WHERE r.recipient_ref=p_recipient_ref
     AND r.operational_state='enabled'
     AND r.valid_from_tick<=p_tick
     AND (r.valid_until_tick IS NULL OR r.valid_until_tick>p_tick)
 )
$bp09_recipient$;

CREATE FUNCTION sw_comms.bp11_interagency_service_available(p_service_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_police
AS $bp04_service$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp04_interagency_service_registry s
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

CREATE FUNCTION sw_police.bp11_operator_can_sign_off(
 p_person_id integer,p_session_id uuid,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_comms
AS $bp10_bp12$
 SELECT CASE WHEN p_person_id IS NULL OR p_person_id<1 OR p_session_id IS NULL
   OR p_tick IS NULL OR p_tick<0 THEN false
 ELSE EXISTS (
   SELECT 1 FROM sw_comms.operator_console_session s
   WHERE s.session_id=p_session_id
     AND s.actor_ref='officer-person:'||p_person_id::text
     AND s.state='open'
 )
 AND NOT EXISTS (
   SELECT 1 FROM sw_comms.contact c
   WHERE c.actor_ref='officer-person:'||p_person_id::text
     AND c.current_state IN ('received','queued','answered','assessed','transfer_pending')
 )
 AND NOT EXISTS (
   SELECT 1
   FROM sw_comms.message m
   JOIN sw_comms.message_recipient r USING(message_id)
   WHERE m.actor_ref='officer-person:'||p_person_id::text
     AND (r.acknowledgement_state<>'acknowledged' OR r.delivery_state='failed')
 )
 AND NOT EXISTS (
   SELECT 1
   FROM sw_comms.interagency_request request
   WHERE request.actor_ref='officer-person:'||p_person_id::text
     AND (request.state<>'accepted' OR NOT request.responsibility_transferred)
 )
 AND NOT EXISTS (
   SELECT 1
   FROM sw_police.unit_deployment_member dm
   JOIN sw_police.unit_deployment d USING(deployment_id)
   JOIN sw_police.unit_membership dm_membership USING(membership_id)
   JOIN sw_police.personnel_service_current p
     ON p.personnel_id=dm_membership.personnel_id
   LEFT JOIN sw_police.field_activity fa USING(deployment_id)
   WHERE p.person_id=p_person_id
     AND dm_membership.personnel_id=p.personnel_id
     AND dm.assigned_tick<=p_tick
     AND (dm.released_tick IS NULL OR dm.released_tick>=p_tick)
     AND d.deployment_type='incident'
     AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
     AND (fa.field_activity_id IS NULL OR fa.status<>'handed_over')
 )
 END
$bp10_bp12$;

REVOKE ALL ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp04_interagency_service_registry FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text),
 sw_police.bp11_console_ready(text,bigint),
 sw_police.bp11_channel_ready(text,bigint),
 sw_police.bp11_channel_recipient_configured(text,bigint),
 sw_comms.bp11_interagency_service_available(text,bigint),
 sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)
 FROM PUBLIC;
GRANT SELECT ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp04_interagency_service_registry TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text),
 sw_police.bp11_console_ready(text,bigint),
 sw_police.bp11_channel_ready(text,bigint),
 sw_police.bp11_channel_recipient_configured(text,bigint),
 sw_comms.bp11_interagency_service_available(text,bigint),
 sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)
 TO sw_game_command;

COMMENT ON TABLE sw_police.bp04_interagency_service_registry IS
 'BP04-owned fictional interagency service register. Availability is tick-bound and overridden by an open BP11 outage.';
COMMENT ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text) IS
 'BP11 delegates duty, assigned shift, qualifications, membership, leave and work/rest eligibility to BP08; active on-scene workload blocks new operator actions.';
COMMENT ON FUNCTION sw_police.bp11_operator_can_sign_off(integer,uuid,bigint) IS
 'BP11 sign-off gate requires the open operator session, no live contact still owned by the operator, and no active incident deployment lacking an accepted BP10 handover. Deployments without a field-activity row also block sign-off. BP12 projects accepted handovers into the incident timeline.';

COMMIT;

   THEN false
 ELSE EXISTS (
   SELECT 1
   FROM sw_police.duty_roster_assignment a
   JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
   JOIN sw_police.personnel_service_current p USING(personnel_id)
   JOIN sw_police.roster_slot_eligibility_at_tick(p_tick) e
     ON e.shift_instance_id=a.shift_instance_id
    AND e.coverage_slot_id=a.coverage_slot_id
    AND e.personnel_id=a.personnel_id
   WHERE p.person_id=p_person_id
     AND a.assignment_state='assigned'
     AND s.start_tick<=p_tick AND s.end_tick>p_tick
     AND e.eligibility_state='eligible_for_controlled_assignment_only'
     AND e.qualification_state='verified'
     AND NOT EXISTS (
       SELECT 1
       FROM sw_police.unit_deployment_member dm
       JOIN sw_police.unit_deployment d USING(deployment_id)
       JOIN sw_police.unit_membership dm_membership USING(membership_id)
       JOIN sw_police.personnel_service_current active_person
         ON active_person.personnel_id=dm_membership.personnel_id
       JOIN sw_police.field_activity fa USING(deployment_id)
       WHERE active_person.person_id=p_person_id
         AND dm_membership.personnel_id=active_person.personnel_id
         AND dm.assigned_tick<=p_tick
         AND (dm.released_tick IS NULL OR dm.released_tick>=p_tick)
         AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
         AND fa.status IN ('en_route','on_scene')
     )
 )
 END
$bp08$;

CREATE FUNCTION sw_police.bp11_console_ready(p_console_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_console$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp09_communications_console c
   JOIN sw_police.resource_asset a ON a.asset_id::text=c.asset_id
   WHERE c.console_ref=p_console_ref
     AND c.operational_state='operational'
     AND c.updated_tick<=p_tick
     AND a.lifecycle_state='allocated'
     AND a.serviceability_state='serviceable'
 )
$bp09_console$;

CREATE FUNCTION sw_police.bp11_channel_ready(p_channel_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_channel$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp09_communications_channel c
   WHERE c.channel_ref=p_channel_ref
     AND c.operational_state='operational'
     AND c.updated_tick<=p_tick
     AND sw_police.digital_entitlement_allows(
       c.digital_resource_code,'device',c.entitlement_subject_ref,
       c.channel_ref,p_tick
     )
 )
$bp09_channel$;

CREATE FUNCTION sw_police.bp11_channel_recipient_configured(p_recipient_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09_recipient$
 SELECT EXISTS (
   SELECT 1 FROM sw_police.bp09_communications_recipient r
   WHERE r.recipient_ref=p_recipient_ref
     AND r.operational_state='enabled'
     AND r.valid_from_tick<=p_tick
     AND (r.valid_until_tick IS NULL OR r.valid_until_tick>p_tick)
 )
$bp09_recipient$;

CREATE FUNCTION sw_comms.bp11_interagency_service_available(p_service_ref text,p_tick bigint)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_police
AS $bp04_service$
 SELECT EXISTS (
   SELECT 1
   FROM sw_police.bp04_interagency_service_registry s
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

CREATE FUNCTION sw_police.bp11_operator_can_sign_off(
 p_person_id integer,p_session_id uuid,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_comms
AS $bp10_bp12$
 SELECT CASE WHEN p_person_id IS NULL OR p_person_id<1 OR p_session_id IS NULL
   OR p_tick IS NULL OR p_tick<0 THEN false
 ELSE EXISTS (
   SELECT 1 FROM sw_comms.operator_console_session s
   WHERE s.session_id=p_session_id
     AND s.actor_ref='officer-person:'||p_person_id::text
     AND s.state='open'
 )
 AND NOT EXISTS (
   SELECT 1 FROM sw_comms.contact c
   WHERE c.actor_ref='officer-person:'||p_person_id::text
     AND c.current_state IN ('received','queued','answered','assessed','transfer_pending')
 )
 AND NOT EXISTS (
   SELECT 1
   FROM sw_police.unit_deployment_member dm
   JOIN sw_police.unit_deployment d USING(deployment_id)
   JOIN sw_police.unit_membership dm_membership USING(membership_id)
   JOIN sw_police.personnel_service_current p
     ON p.personnel_id=dm_membership.personnel_id
   LEFT JOIN sw_police.field_activity fa USING(deployment_id)
   WHERE p.person_id=p_person_id
     AND dm_membership.personnel_id=p.personnel_id
     AND dm.assigned_tick<=p_tick
     AND (dm.released_tick IS NULL OR dm.released_tick>=p_tick)
     AND d.deployment_type='incident'
     AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
     AND (fa.field_activity_id IS NULL OR fa.status<>'handed_over')
 )
 END
$bp10_bp12$;

REVOKE ALL ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp04_interagency_service_registry FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text),
 sw_police.bp11_console_ready(text,bigint),
 sw_police.bp11_channel_ready(text,bigint),
 sw_police.bp11_channel_recipient_configured(text,bigint),
 sw_comms.bp11_interagency_service_available(text,bigint),
 sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)
 FROM PUBLIC;
GRANT SELECT ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp04_interagency_service_registry TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text),
 sw_police.bp11_console_ready(text,bigint),
 sw_police.bp11_channel_ready(text,bigint),
 sw_police.bp11_channel_recipient_configured(text,bigint),
 sw_comms.bp11_interagency_service_available(text,bigint),
 sw_police.bp11_operator_can_sign_off(integer,uuid,bigint)
 TO sw_game_command;

COMMENT ON TABLE sw_police.bp04_interagency_service_registry IS
 'BP04-owned fictional interagency service register. Availability is tick-bound and overridden by an open BP11 outage.';
COMMENT ON FUNCTION sw_police.bp11_operator_action_ready(integer,bigint,text) IS
 'BP11 delegates duty, assigned shift, qualifications, membership, leave and work/rest eligibility to BP08; active on-scene workload blocks new operator actions.';
COMMENT ON FUNCTION sw_police.bp11_operator_can_sign_off(integer,uuid,bigint) IS
 'BP11 sign-off gate requires the open operator session, no live contact still owned by the operator, and no active incident deployment lacking an accepted BP10 handover. Deployments without a field-activity row also block sign-off. BP12 projects accepted handovers into the incident timeline.';

COMMIT;
