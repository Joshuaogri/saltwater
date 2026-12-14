-- BP11 disposable upstream-interface fixture.
-- Minimal contracts compile BP11's proposal without a persistent database.
CREATE SCHEMA sw_police;
CREATE SCHEMA sw_comms;
CREATE SCHEMA sw_incident;
DO $roles$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN CREATE ROLE sw_game_readonly; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN CREATE ROLE sw_game_command; END IF;
END $roles$;
CREATE TABLE sw_police.resource_asset(asset_id text PRIMARY KEY,lifecycle_state text NOT NULL,serviceability_state text NOT NULL);
CREATE TABLE sw_police.digital_resource_catalog(resource_code text PRIMARY KEY);
CREATE TABLE sw_police.duty_roster_assignment(shift_instance_id bigint NOT NULL,coverage_slot_id bigint NOT NULL,personnel_id uuid NOT NULL,assignment_state text NOT NULL,assigned_tick bigint,released_tick bigint);
CREATE TABLE sw_police.duty_shift_instance(shift_instance_id bigint PRIMARY KEY,start_tick bigint NOT NULL,end_tick bigint NOT NULL);
CREATE TABLE sw_police.personnel_service_current(personnel_id uuid PRIMARY KEY,person_id integer NOT NULL,service_state text NOT NULL DEFAULT 'active');
CREATE TABLE sw_police.unit_profile(unit_id text PRIMARY KEY,capability_codes text[] NOT NULL,lifecycle_state text NOT NULL DEFAULT 'active');
CREATE TABLE sw_police.unit_membership(membership_id uuid PRIMARY KEY,personnel_id uuid NOT NULL,unit_id text NOT NULL,effective_from_tick bigint NOT NULL DEFAULT 0,actual_end_tick bigint);
CREATE TABLE sw_police.career_episode(career_id uuid PRIMARY KEY,personnel_id uuid NOT NULL,career_status text NOT NULL);
CREATE TABLE sw_police.career_current_rank(career_id uuid NOT NULL,personnel_id uuid NOT NULL,rank_code text NOT NULL);
CREATE TABLE sw_police.rank_definition(rank_code text PRIMARY KEY,rank_order integer NOT NULL,rank_group text NOT NULL);
CREATE TABLE sw_police.unit_deployment_member(deployment_id uuid NOT NULL,membership_id uuid NOT NULL,assigned_tick bigint NOT NULL,released_tick bigint);
CREATE TABLE sw_police.unit_deployment(deployment_id uuid PRIMARY KEY,deployment_type text NOT NULL,status text NOT NULL,start_tick bigint NOT NULL DEFAULT 0,source_ref text NOT NULL DEFAULT 'fixture',task_ref text NOT NULL DEFAULT 'fixture');
CREATE TABLE sw_police.field_activity(field_activity_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),deployment_id uuid NOT NULL,status text NOT NULL);
CREATE TABLE sw_comms.operator_console_session(session_id uuid PRIMARY KEY,actor_ref text NOT NULL,state text NOT NULL,opened_tick bigint NOT NULL DEFAULT 0,open_idempotency_key text NOT NULL DEFAULT 'fixture');
CREATE TABLE sw_comms.contact(contact_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),actor_ref text NOT NULL,current_state text NOT NULL,received_tick bigint NOT NULL DEFAULT 0,source_ref text NOT NULL DEFAULT 'fixture');
CREATE TABLE sw_comms.contact_event(contact_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,contact_id uuid NOT NULL,event_type text NOT NULL,actor_ref text NOT NULL);
CREATE TABLE sw_comms.message(message_id uuid PRIMARY KEY,actor_ref text NOT NULL,effective_tick bigint NOT NULL DEFAULT 0,idempotency_key text NOT NULL DEFAULT 'fixture');
CREATE TABLE sw_comms.message_recipient(message_id uuid NOT NULL,recipient_ref text NOT NULL,delivery_state text NOT NULL,acknowledgement_state text NOT NULL);
CREATE TABLE sw_comms.interagency_request(request_id uuid PRIMARY KEY,actor_ref text NOT NULL,state text NOT NULL,responsibility_transferred boolean NOT NULL,effective_tick bigint NOT NULL DEFAULT 0,idempotency_key text NOT NULL DEFAULT 'fixture');
CREATE TABLE sw_comms.service_outage(outage_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),service_code text NOT NULL,state text NOT NULL,effective_tick bigint NOT NULL,actor_ref text NOT NULL DEFAULT 'officer-person:1',idempotency_key text NOT NULL DEFAULT 'fixture');
CREATE FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint)
RETURNS TABLE(shift_instance_id bigint,coverage_slot_id bigint,personnel_id uuid,eligibility_state text,qualification_state text)
LANGUAGE sql STABLE AS $fn$ SELECT NULL::bigint,NULL::bigint,NULL::uuid,NULL::text,NULL::text WHERE false $fn$;
CREATE FUNCTION sw_police.digital_entitlement_allows(text,text,text,text,bigint)
RETURNS boolean LANGUAGE sql STABLE AS $fn$ SELECT false $fn$;
CREATE FUNCTION sw_incident.operational_timeline(integer)
RETURNS jsonb LANGUAGE sql STABLE AS $fn$
 SELECT jsonb_build_object('field_activity_handover','FIELD_ACTIVITY_HANDED_OVER','receiving_deployment_id','fixture')
$fn$;
