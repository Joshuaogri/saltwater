-- BP10 public-contact, traffic-event and patrol-checkpoint execution records.
-- BP12 owns collision/incident chronology; BP11 owns assistance dispatch/acknowledgement;
-- BP02 owns canonical geography; this proposal records only BP10 field actions.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_CONTACT_STARTED','BP10 public or traffic contact started'),
 ('FIELD_ACTIVITY_CONTACT_ENDED','BP10 public or traffic contact ended'),
 ('FIELD_ACTIVITY_TRAFFIC_STARTED','BP10 traffic activity started'),
 ('FIELD_ACTIVITY_TRAFFIC_ENDED','BP10 traffic activity ended'),
 ('PATROL_CHECKPOINT_REACHED','BP10 planned patrol checkpoint reached'),
 ('PATROL_CHECKPOINT_MISSED','BP10 planned patrol checkpoint missed'),
 ('FIELD_ACTIVITY_ASSISTANCE_REQUESTED','BP10 assistance or distress request emitted for BP11/BP30 handling')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp10_actor_is_assigned_to_activity(
 p_field_activity_id uuid,p_actor_ref text,p_effective_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT EXISTS(
  SELECT 1
  FROM sw_police.field_activity fa
  JOIN sw_police.unit_deployment_member dm ON dm.deployment_id=fa.deployment_id
  JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
  JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
  WHERE fa.field_activity_id=p_field_activity_id
    AND p_actor_ref ~ '^officer-person:[1-9][0-9]*$'
    AND p.person_id=substring(p_actor_ref from 16)::integer
    AND dm.assigned_tick<=p_effective_tick
    AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
    AND m.effective_from_tick<=p_effective_tick
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
    AND p.service_state IN ('active','probationary')
 );
$bp10$;
REVOKE ALL ON FUNCTION sw_police.bp10_actor_is_assigned_to_activity(uuid,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;

CREATE TABLE sw_police.field_activity_contact (
 contact_id uuid PRIMARY KEY,
 field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
 contact_kind text NOT NULL CHECK(contact_kind IN
  ('public_assistance','welfare_check','voluntary_enquiry','traffic_contact','other')),
 contact_state text NOT NULL CHECK(contact_state IN ('open','ended')),
 person_ref text,
 identity_status text NOT NULL CHECK(identity_status IN
  ('unknown','self_reported','document_supported','independently_confirmed')),
 contact_basis text NOT NULL CHECK(length(btrim(contact_basis)) BETWEEN 3 AND 1000),
 consent_state text NOT NULL CHECK(consent_state IN
  ('not_applicable','unknown','given','declined','withdrawn')),
 detention_state text NOT NULL CHECK(detention_state IN
  ('not_detained','detained_under_separate_authority')),
 detention_authority_ref text,
 start_location_ref text NOT NULL CHECK(length(btrim(start_location_ref)) BETWEEN 1 AND 200),
 started_tick bigint NOT NULL CHECK(started_tick>=0),
 started_by_actor_ref text NOT NULL,
 start_source_ref text NOT NULL,
 start_idempotency_key text NOT NULL UNIQUE,
 start_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 end_location_ref text,
 ended_tick bigint,
 end_outcome text,
 ended_by_actor_ref text,
 end_source_ref text,
 end_idempotency_key text UNIQUE,
 end_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK((person_ref IS NULL AND identity_status='unknown')
    OR (person_ref IS NOT NULL AND length(btrim(person_ref)) BETWEEN 1 AND 200)),
 CHECK((detention_state='not_detained' AND detention_authority_ref IS NULL)
    OR (detention_state='detained_under_separate_authority'
        AND detention_authority_ref IS NOT NULL AND length(btrim(detention_authority_ref)) BETWEEN 3 AND 240)),
 CHECK((contact_state='open' AND ended_tick IS NULL AND end_event_id IS NULL)
    OR (contact_state='ended' AND ended_tick IS NOT NULL AND end_event_id IS NOT NULL
        AND ended_tick>=started_tick AND end_outcome IS NOT NULL
        AND end_location_ref IS NOT NULL AND ended_by_actor_ref IS NOT NULL))
);
CREATE INDEX field_activity_contact_history_idx
 ON sw_police.field_activity_contact(field_activity_id,started_tick,contact_id);

CREATE TABLE sw_police.field_activity_contact_event (
 contact_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 contact_id uuid NOT NULL REFERENCES sw_police.field_activity_contact(contact_id),
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 event_kind text NOT NULL CHECK(event_kind IN ('started','ended')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL,
 UNIQUE(contact_id,event_kind)
);

CREATE FUNCTION sw_police.reject_bp10_contact_history_mutation()
RETURNS trigger LANGUAGE plpgsql
AS $bp10$
BEGIN RAISE EXCEPTION 'BP10 contact and checkpoint history is append-only'; END
$bp10$;
CREATE TRIGGER field_activity_contact_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_contact_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp10_contact_history_mutation();

CREATE FUNCTION sw_police.start_field_activity_contact(
 p_contact_id uuid,p_field_activity_id uuid,p_contact_kind text,p_person_ref text,
 p_identity_status text,p_contact_basis text,p_consent_state text,
 p_detention_state text,p_detention_authority_ref text,p_location_ref text,
 p_actor_ref text,p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(contact_id uuid,contact_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_activity sw_police.field_activity%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE;
 v_existing sw_police.field_activity_contact%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_contact_id IS NULL OR p_field_activity_id IS NULL
 OR p_contact_kind IS NULL OR p_contact_kind NOT IN ('public_assistance','welfare_check','voluntary_enquiry','traffic_contact','other')
 OR p_identity_status IS NULL OR p_identity_status NOT IN ('unknown','self_reported','document_supported','independently_confirmed')
 OR p_contact_basis IS NULL OR length(btrim(p_contact_basis)) NOT BETWEEN 3 AND 1000
 OR p_consent_state IS NULL OR p_consent_state NOT IN ('not_applicable','unknown','given','declined','withdrawn')
 OR p_detention_state IS NULL OR p_detention_state NOT IN ('not_detained','detained_under_separate_authority')
 OR (p_person_ref IS NULL AND p_identity_status<>'unknown')
 OR (p_person_ref IS NOT NULL AND p_identity_status='unknown')
 OR (p_detention_state='detained_under_separate_authority' AND p_detention_authority_ref IS NULL)
 OR (p_detention_state='not_detained' AND p_detention_authority_ref IS NOT NULL)
 OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid BP10 contact request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:CONTACT:START:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.field_activity_contact
 WHERE start_idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.contact_id<>p_contact_id OR v_existing.field_activity_id<>p_field_activity_id
  OR v_existing.contact_kind<>p_contact_kind OR v_existing.person_ref IS DISTINCT FROM p_person_ref
  OR v_existing.identity_status<>p_identity_status OR v_existing.contact_basis<>p_contact_basis
  OR v_existing.consent_state<>p_consent_state OR v_existing.detention_state<>p_detention_state
  OR v_existing.detention_authority_ref IS DISTINCT FROM p_detention_authority_ref
  OR v_existing.start_location_ref<>p_location_ref OR v_existing.started_tick<>p_effective_tick
  OR v_existing.started_by_actor_ref<>p_actor_ref OR v_existing.start_source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'contact idempotency key conflicts with prior request';
  END IF;
  RETURN QUERY SELECT v_existing.contact_id,v_existing.contact_state,v_existing.start_event_id;
  RETURN;
 END IF;
 SELECT * INTO v_activity FROM sw_police.field_activity
 WHERE field_activity_id=p_field_activity_id FOR UPDATE;
 IF NOT FOUND OR v_activity.status<>'on_scene' THEN
  RAISE EXCEPTION 'public contact requires an on-scene field activity';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_location_ref);
 IF p_contact_kind='traffic_contact' AND v_activity.activity_type NOT IN ('traffic_activity','mobile_patrol','general_patrol') THEN
  RAISE EXCEPTION 'traffic contact requires an authorised traffic or patrol activity';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.arrived_tick THEN
  RAISE EXCEPTION 'contact requires running simulation and valid activity chronology';
 END IF;
 IF NOT sw_police.bp10_actor_is_assigned_to_activity(p_field_activity_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'contact actor is not eligible in the linked deployment';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'FIELD_ACTIVITY_CONTACT_STARTED','police','bp10:contact:start',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_contact_id,'police_operational',5
 );
 INSERT INTO sw_police.field_activity_contact(
  contact_id,field_activity_id,contact_kind,contact_state,person_ref,identity_status,
  contact_basis,consent_state,detention_state,detention_authority_ref,start_location_ref,
  started_tick,started_by_actor_ref,start_source_ref,start_idempotency_key,start_event_id
 ) VALUES(
  p_contact_id,p_field_activity_id,p_contact_kind,'open',p_person_ref,p_identity_status,
  p_contact_basis,p_consent_state,p_detention_state,p_detention_authority_ref,p_location_ref,
  p_effective_tick,p_actor_ref,p_source_ref,p_idempotency_key,v_event_id
 );
 INSERT INTO sw_police.field_activity_contact_event(
  contact_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_contact_id,v_event_id,'started',p_effective_tick,p_actor_ref,p_contact_basis,p_source_ref);
 RETURN QUERY SELECT p_contact_id,'open'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.end_field_activity_contact(
 p_contact_id uuid,p_outcome text,p_location_ref text,p_actor_ref text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(contact_id uuid,contact_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_contact sw_police.field_activity_contact%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_contact_id IS NULL OR p_outcome IS NULL OR length(btrim(p_outcome)) NOT BETWEEN 3 AND 1000
 OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid BP10 contact closure request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:CONTACT:END:'||p_idempotency_key,0));
 SELECT * INTO v_contact FROM sw_police.field_activity_contact c WHERE c.contact_id=p_contact_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'contact not found'; END IF;
 IF v_contact.contact_state='ended' THEN
  IF v_contact.end_idempotency_key<>p_idempotency_key OR v_contact.end_outcome<>p_outcome
  OR v_contact.end_location_ref<>p_location_ref OR v_contact.ended_by_actor_ref<>p_actor_ref
  OR v_contact.end_source_ref<>p_source_ref OR v_contact.ended_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'contact already ended with a different closure';
  END IF;
  RETURN QUERY SELECT p_contact_id,'ended'::text,v_contact.end_event_id;
  RETURN;
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.field_activity_traffic_event te
           WHERE te.contact_id=p_contact_id AND te.traffic_state='active') THEN
  RAISE EXCEPTION 'traffic contact must be closed through its traffic-event writer';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_contact.started_tick THEN
  RAISE EXCEPTION 'contact closure requires running simulation and valid chronology';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_location_ref);
 IF NOT sw_police.bp10_actor_is_assigned_to_activity(v_contact.field_activity_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'contact closure actor is not eligible in the linked deployment';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'FIELD_ACTIVITY_CONTACT_ENDED','police','bp10:contact:end',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_contact_id,'police_operational',5
 );
 UPDATE sw_police.field_activity_contact AS c
 SET contact_state='ended',ended_tick=p_effective_tick,end_location_ref=p_location_ref,
     end_outcome=p_outcome,ended_by_actor_ref=p_actor_ref,end_source_ref=p_source_ref,
     end_idempotency_key=p_idempotency_key,end_event_id=v_event_id
 WHERE c.contact_id=p_contact_id;
 INSERT INTO sw_police.field_activity_contact_event(
  contact_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_contact_id,v_event_id,'ended',p_effective_tick,p_actor_ref,p_outcome,p_source_ref);
 RETURN QUERY SELECT p_contact_id,'ended'::text,v_event_id;
END
$bp10$;

CREATE TABLE sw_police.field_activity_traffic_event (
 traffic_event_id uuid PRIMARY KEY,
 contact_id uuid NOT NULL UNIQUE REFERENCES sw_police.field_activity_contact(contact_id),
 field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
 vehicle_ref text NOT NULL CHECK(length(btrim(vehicle_ref)) BETWEEN 1 AND 200),
 observed_registration text,
 registration_check_ref text,
 stop_reason text NOT NULL CHECK(length(btrim(stop_reason)) BETWEEN 3 AND 1000),
 safe_location_ref text NOT NULL CHECK(length(btrim(safe_location_ref)) BETWEEN 1 AND 200),
 traffic_state text NOT NULL CHECK(traffic_state IN ('active','ended','collision_referred','abandoned')),
 started_tick bigint NOT NULL CHECK(started_tick>=0),
 started_by_actor_ref text NOT NULL,
 authority_ref text NOT NULL,
 source_ref text NOT NULL,
 idempotency_key text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 ended_tick bigint,
 outcome text,
 incident_ref text,
 end_source_ref text,
 end_idempotency_key text UNIQUE,
 ended_by_actor_ref text,
 end_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK((traffic_state='active' AND ended_tick IS NULL AND end_event_id IS NULL)
    OR (traffic_state<>'active' AND ended_tick IS NOT NULL AND end_event_id IS NOT NULL
        AND outcome IS NOT NULL)),
 CHECK(traffic_state<>'collision_referred' OR incident_ref IS NOT NULL)
);
CREATE INDEX field_activity_traffic_history_idx
 ON sw_police.field_activity_traffic_event(field_activity_id,started_tick,traffic_event_id);

CREATE TABLE sw_police.field_activity_traffic_event_history (
 history_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 traffic_event_id uuid NOT NULL REFERENCES sw_police.field_activity_traffic_event(traffic_event_id),
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 event_kind text NOT NULL CHECK(event_kind IN ('started','ended','collision_referred','abandoned')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL
);
CREATE TRIGGER field_activity_traffic_history_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_traffic_event_history
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp10_contact_history_mutation();

CREATE FUNCTION sw_police.start_field_activity_traffic_event(
 p_traffic_event_id uuid,p_contact_id uuid,p_vehicle_ref text,
 p_observed_registration text,p_registration_check_ref text,p_stop_reason text,
 p_safe_location_ref text,p_authority_ref text,p_actor_ref text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(traffic_event_id uuid,traffic_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_contact sw_police.field_activity_contact%ROWTYPE; v_activity sw_police.field_activity%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE; v_existing sw_police.field_activity_traffic_event%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_traffic_event_id IS NULL OR p_contact_id IS NULL
 OR p_vehicle_ref IS NULL OR length(btrim(p_vehicle_ref)) NOT BETWEEN 1 AND 200
 OR (p_observed_registration IS NOT NULL AND length(btrim(p_observed_registration)) NOT BETWEEN 1 AND 40)
 OR (p_registration_check_ref IS NOT NULL AND length(btrim(p_registration_check_ref)) NOT BETWEEN 1 AND 240)
 OR p_stop_reason IS NULL OR length(btrim(p_stop_reason)) NOT BETWEEN 3 AND 1000
 OR p_safe_location_ref IS NULL OR length(btrim(p_safe_location_ref)) NOT BETWEEN 1 AND 200
 OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid BP10 traffic event request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:TRAFFIC:START:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.field_activity_traffic_event WHERE idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.traffic_event_id<>p_traffic_event_id OR v_existing.contact_id<>p_contact_id
  OR v_existing.vehicle_ref<>p_vehicle_ref OR v_existing.observed_registration IS DISTINCT FROM p_observed_registration
  OR v_existing.registration_check_ref IS DISTINCT FROM p_registration_check_ref
  OR v_existing.stop_reason<>p_stop_reason OR v_existing.safe_location_ref<>p_safe_location_ref
  OR v_existing.authority_ref<>p_authority_ref OR v_existing.started_by_actor_ref<>p_actor_ref
  OR v_existing.started_tick<>p_effective_tick OR v_existing.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'traffic event idempotency key conflicts with prior request';
  END IF;
  RETURN QUERY SELECT v_existing.traffic_event_id,v_existing.traffic_state,v_existing.source_event_id;
  RETURN;
 END IF;
 SELECT * INTO v_contact FROM sw_police.field_activity_contact WHERE contact_id=p_contact_id FOR UPDATE;
 IF NOT FOUND OR v_contact.contact_kind<>'traffic_contact' OR v_contact.contact_state<>'open' THEN
  RAISE EXCEPTION 'traffic event requires an open traffic contact';
 END IF;
 SELECT * INTO v_activity FROM sw_police.field_activity WHERE field_activity_id=v_contact.field_activity_id FOR UPDATE;
 IF NOT FOUND OR v_activity.status<>'on_scene' OR v_activity.activity_type NOT IN ('traffic_activity','mobile_patrol','general_patrol') THEN
  RAISE EXCEPTION 'traffic event requires an on-scene traffic-capable activity';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_safe_location_ref);
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.arrived_tick THEN
  RAISE EXCEPTION 'traffic event requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp10_actor_is_assigned_to_activity(v_activity.field_activity_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'traffic actor is not eligible in the linked deployment';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'FIELD_ACTIVITY_TRAFFIC_STARTED','police','bp10:traffic:start',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_traffic_event_id,'police_operational',5
 );
 INSERT INTO sw_police.field_activity_traffic_event(
  traffic_event_id,contact_id,field_activity_id,vehicle_ref,observed_registration,
  registration_check_ref,stop_reason,safe_location_ref,traffic_state,started_tick,
  started_by_actor_ref,authority_ref,source_ref,idempotency_key,source_event_id
 ) VALUES(
  p_traffic_event_id,p_contact_id,v_activity.field_activity_id,p_vehicle_ref,
  p_observed_registration,p_registration_check_ref,p_stop_reason,p_safe_location_ref,
  'active',p_effective_tick,p_actor_ref,p_authority_ref,p_source_ref,p_idempotency_key,v_event_id
 );
 INSERT INTO sw_police.field_activity_traffic_event_history(
  traffic_event_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_traffic_event_id,v_event_id,'started',p_effective_tick,p_actor_ref,p_stop_reason,p_source_ref);
 RETURN QUERY SELECT p_traffic_event_id,'active'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.end_field_activity_traffic_event(
 p_traffic_event_id uuid,p_outcome text,p_incident_ref text,p_actor_ref text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(traffic_event_id uuid,traffic_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_traffic sw_police.field_activity_traffic_event%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint; v_event_code text;
BEGIN
 IF p_traffic_event_id IS NULL OR p_outcome IS NULL OR p_outcome NOT IN ('ended','collision_referred','abandoned')
 OR (p_outcome='collision_referred' AND (p_incident_ref IS NULL OR length(btrim(p_incident_ref)) NOT BETWEEN 1 AND 200))
 OR (p_outcome<>'collision_referred' AND p_incident_ref IS NOT NULL)
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid BP10 traffic closure request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:TRAFFIC:END:'||p_idempotency_key,0));
 SELECT * INTO v_traffic FROM sw_police.field_activity_traffic_event te WHERE te.traffic_event_id=p_traffic_event_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'traffic event not found'; END IF;
 IF v_traffic.traffic_state<>'active' THEN
  IF v_traffic.end_idempotency_key=p_idempotency_key AND v_traffic.traffic_state=p_outcome
   AND v_traffic.incident_ref IS NOT DISTINCT FROM p_incident_ref
   AND v_traffic.ended_tick=p_effective_tick AND v_traffic.end_source_ref=p_source_ref
   AND v_traffic.ended_by_actor_ref=p_actor_ref THEN
   RETURN QUERY SELECT p_traffic_event_id,v_traffic.traffic_state,v_traffic.end_event_id; RETURN;
  END IF;
  RAISE EXCEPTION 'traffic event already has a different terminal outcome';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_traffic.started_tick THEN
  RAISE EXCEPTION 'traffic closure requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp10_actor_is_assigned_to_activity(v_traffic.field_activity_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'traffic closure actor is not eligible in the linked deployment';
 END IF;
 v_event_code:=CASE p_outcome WHEN 'collision_referred' THEN 'FIELD_ACTIVITY_TRAFFIC_ENDED' ELSE 'FIELD_ACTIVITY_TRAFFIC_ENDED' END;
 v_event_id:=sw_runtime.submit_event_work(
  v_event_code,'police','bp10:traffic:end',1,1,p_effective_tick,0,p_idempotency_key,
  p_actor_ref,'bp10',p_source_ref,NULL,p_traffic_event_id,'police_operational',5
 );
 UPDATE sw_police.field_activity_traffic_event AS te
 SET traffic_state=p_outcome,ended_tick=p_effective_tick,outcome=p_outcome,
     incident_ref=p_incident_ref,end_source_ref=p_source_ref,ended_by_actor_ref=p_actor_ref,
     end_idempotency_key=p_idempotency_key,end_event_id=v_event_id
 WHERE te.traffic_event_id=p_traffic_event_id;
 PERFORM sw_police.end_field_activity_contact(
  v_traffic.contact_id,p_outcome,v_traffic.safe_location_ref,p_actor_ref,p_source_ref,
  left(p_idempotency_key,108)||':contact-end',p_effective_tick
 );
 INSERT INTO sw_police.field_activity_traffic_event_history(
  traffic_event_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_traffic_event_id,v_event_id,p_outcome,p_effective_tick,p_actor_ref,p_outcome,p_source_ref);
 RETURN QUERY SELECT p_traffic_event_id,p_outcome,v_event_id;
END
$bp10$;


CREATE FUNCTION sw_police.guard_field_activity_open_contacts()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
BEGIN
 IF OLD.status IN ('en_route','on_scene')
    AND NEW.status IN ('completed','cancelled','unable','handed_over') THEN
  IF EXISTS(SELECT 1 FROM sw_police.field_activity_contact
            WHERE field_activity_id=OLD.field_activity_id AND contact_state='open') THEN
   RAISE EXCEPTION 'field activity cannot close while a public contact remains open';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.field_activity_traffic_event
            WHERE field_activity_id=OLD.field_activity_id AND traffic_state='active') THEN
   RAISE EXCEPTION 'field activity cannot close while a traffic event remains active';
  END IF;
 END IF;
 RETURN NEW;
END
$bp10$;
CREATE TRIGGER field_activity_open_contact_terminal_guard
BEFORE UPDATE OF status ON sw_police.field_activity
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_field_activity_open_contacts();
REVOKE ALL ON FUNCTION sw_police.guard_field_activity_open_contacts()
 FROM PUBLIC,sw_game_readonly,sw_game_command;


CREATE TABLE sw_police.field_activity_assistance_request (
 assistance_request_id uuid PRIMARY KEY,
 field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
 request_kind text NOT NULL CHECK(request_kind IN ('backup','medical','supervisor','specialist','distress','interagency')),
 urgency text NOT NULL CHECK(urgency IN ('routine','urgent','emergency')),
 request_reason text NOT NULL CHECK(length(btrim(request_reason)) BETWEEN 3 AND 1000),
 location_ref text NOT NULL CHECK(length(btrim(location_ref)) BETWEEN 1 AND 200),
 requested_tick bigint NOT NULL CHECK(requested_tick>=0),
 actor_ref text NOT NULL,
 source_ref text NOT NULL,
 idempotency_key text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK(request_kind<>'distress' OR urgency='emergency')
);
CREATE INDEX field_activity_assistance_history_idx
 ON sw_police.field_activity_assistance_request(field_activity_id,requested_tick,assistance_request_id);
CREATE TRIGGER field_activity_assistance_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_assistance_request
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp10_contact_history_mutation();

CREATE FUNCTION sw_police.request_field_activity_assistance(
 p_assistance_request_id uuid,p_field_activity_id uuid,p_request_kind text,p_urgency text,
 p_reason text,p_location_ref text,p_actor_ref text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(assistance_request_id uuid,request_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_activity sw_police.field_activity%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE;
 v_existing sw_police.field_activity_assistance_request%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_assistance_request_id IS NULL OR p_field_activity_id IS NULL
 OR p_request_kind IS NULL OR p_request_kind NOT IN ('backup','medical','supervisor','specialist','distress','interagency')
 OR p_urgency IS NULL OR p_urgency NOT IN ('routine','urgent','emergency')
 OR (p_request_kind='distress' AND p_urgency<>'emergency')
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid BP10 assistance request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:ASSISTANCE:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.field_activity_assistance_request
 WHERE idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.assistance_request_id<>p_assistance_request_id
  OR v_existing.field_activity_id<>p_field_activity_id OR v_existing.request_kind<>p_request_kind
  OR v_existing.urgency<>p_urgency OR v_existing.request_reason<>p_reason
  OR v_existing.location_ref<>p_location_ref OR v_existing.actor_ref<>p_actor_ref
  OR v_existing.source_ref<>p_source_ref OR v_existing.requested_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'assistance idempotency key conflicts with prior request';
  END IF;
  RETURN QUERY SELECT v_existing.assistance_request_id,'requested'::text,v_existing.source_event_id;
  RETURN;
 END IF;
 SELECT * INTO v_activity FROM sw_police.field_activity
 WHERE field_activity_id=p_field_activity_id FOR UPDATE;
 IF NOT FOUND OR v_activity.status NOT IN ('en_route','on_scene') THEN
  RAISE EXCEPTION 'assistance request requires an active field activity';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_location_ref);
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick THEN
  RAISE EXCEPTION 'assistance request requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp10_actor_is_assigned_to_activity(p_field_activity_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'assistance requester is not eligible in the linked deployment';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'FIELD_ACTIVITY_ASSISTANCE_REQUESTED','police','bp10:assistance:request',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_assistance_request_id,'police_operational',5
 );
 INSERT INTO sw_police.field_activity_assistance_request(
  assistance_request_id,field_activity_id,request_kind,urgency,request_reason,
  location_ref,requested_tick,actor_ref,source_ref,idempotency_key,source_event_id
 ) VALUES(
  p_assistance_request_id,p_field_activity_id,p_request_kind,p_urgency,p_reason,
  p_location_ref,p_effective_tick,p_actor_ref,p_source_ref,p_idempotency_key,v_event_id
 );
 RETURN QUERY SELECT p_assistance_request_id,'requested'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.field_activity_assistance_history(p_field_activity_id uuid,p_limit integer DEFAULT 50)
RETURNS TABLE(assistance_request_id uuid,request_kind text,urgency text,request_reason text,
 location_ref text,requested_tick bigint,actor_ref text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT assistance_request_id,request_kind,urgency,request_reason,location_ref,requested_tick,actor_ref
 FROM sw_police.field_activity_assistance_request
 WHERE field_activity_id=p_field_activity_id
 ORDER BY requested_tick,assistance_request_id
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 200 THEN p_limit ELSE 50 END;
$bp10$;

CREATE TABLE sw_police.patrol_checkpoint_event (
 checkpoint_event_id uuid PRIMARY KEY,
 plan_id uuid NOT NULL REFERENCES sw_police.patrol_coverage_plan(plan_id),
 beat_id uuid NOT NULL REFERENCES sw_police.patrol_beat(beat_id),
 field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
 checkpoint_ref text NOT NULL CHECK(length(btrim(checkpoint_ref)) BETWEEN 1 AND 200),
 checkpoint_result text NOT NULL CHECK(checkpoint_result IN ('reached','missed')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 1000),
 source_ref text NOT NULL,
 idempotency_key text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE INDEX patrol_checkpoint_plan_history_idx
 ON sw_police.patrol_checkpoint_event(plan_id,beat_id,effective_tick,checkpoint_event_id);
CREATE TRIGGER patrol_checkpoint_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.patrol_checkpoint_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp10_contact_history_mutation();

CREATE FUNCTION sw_police.record_patrol_checkpoint(
 p_checkpoint_event_id uuid,p_plan_id uuid,p_beat_id uuid,p_field_activity_id uuid,
 p_checkpoint_ref text,p_result text,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(checkpoint_event_id uuid,checkpoint_result text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_plan sw_police.patrol_coverage_plan%ROWTYPE; v_activity sw_police.field_activity%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE; v_existing sw_police.patrol_checkpoint_event%ROWTYPE;
 v_event_id bigint; v_event_code text;
BEGIN
 IF p_checkpoint_event_id IS NULL OR p_plan_id IS NULL OR p_beat_id IS NULL OR p_field_activity_id IS NULL
 OR p_checkpoint_ref IS NULL OR length(btrim(p_checkpoint_ref)) NOT BETWEEN 1 AND 200
 OR p_result IS NULL OR p_result IS NULL OR p_result NOT IN ('reached','missed')
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol checkpoint record';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:CHECKPOINT:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.patrol_checkpoint_event
 WHERE idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.checkpoint_event_id<>p_checkpoint_event_id OR v_existing.plan_id<>p_plan_id
  OR v_existing.beat_id<>p_beat_id OR v_existing.field_activity_id<>p_field_activity_id
  OR v_existing.checkpoint_ref<>p_checkpoint_ref OR v_existing.checkpoint_result<>p_result
  OR v_existing.actor_ref<>p_actor_ref OR v_existing.reason<>p_reason
  OR v_existing.source_ref<>p_source_ref OR v_existing.effective_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'checkpoint idempotency key conflicts with prior request';
  END IF;
  RETURN QUERY SELECT v_existing.checkpoint_event_id,v_existing.checkpoint_result,v_existing.source_event_id;
  RETURN;
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND OR v_plan.plan_state<>'active' THEN RAISE EXCEPTION 'checkpoint requires an active coverage plan'; END IF;
 IF p_effective_tick<v_plan.effective_from_tick OR (v_plan.effective_to_tick IS NOT NULL AND p_effective_tick>v_plan.effective_to_tick) THEN
  RAISE EXCEPTION 'checkpoint is outside the active coverage-plan period';
 END IF;
 SELECT * INTO v_activity FROM sw_police.field_activity WHERE field_activity_id=p_field_activity_id FOR UPDATE;
 IF NOT FOUND OR v_activity.deployment_id<>v_plan.deployment_id OR v_activity.status NOT IN ('en_route','on_scene') THEN
  RAISE EXCEPTION 'checkpoint activity is not active in the coverage-plan deployment';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_checkpoint_ref);
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  WHERE pb.plan_id=p_plan_id AND pb.beat_id=p_beat_id
    AND p_checkpoint_ref=ANY(pb.checkpoint_refs)
 ) THEN RAISE EXCEPTION 'checkpoint is not included in the selected beat plan'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick
 OR (v_activity.arrived_tick IS NOT NULL AND p_effective_tick<v_activity.arrived_tick) THEN
  RAISE EXCEPTION 'checkpoint requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp10_actor_is_assigned_to_activity(p_field_activity_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'checkpoint actor is not eligible in the linked deployment';
 END IF;
 IF p_result='reached' AND NOT EXISTS(
  SELECT 1 FROM sw_police.field_activity_movement_event me
  WHERE me.field_activity_id=p_field_activity_id
    AND me.to_location_ref=p_checkpoint_ref AND me.effective_tick>=v_plan.effective_from_tick
    AND me.effective_tick<=p_effective_tick
 ) THEN RAISE EXCEPTION 'checkpoint reached requires a matching recorded movement checkpoint'; END IF;
 v_event_code:=CASE p_result WHEN 'reached' THEN 'PATROL_CHECKPOINT_REACHED' ELSE 'PATROL_CHECKPOINT_MISSED' END;
 v_event_id:=sw_runtime.submit_event_work(
  v_event_code,'police','bp10:patrol-checkpoint',1,1,p_effective_tick,0,
  p_idempotency_key,p_actor_ref,'bp10',p_source_ref,NULL,p_checkpoint_event_id,
  'police_operational',5
 );
 INSERT INTO sw_police.patrol_checkpoint_event(
  checkpoint_event_id,plan_id,beat_id,field_activity_id,checkpoint_ref,
  checkpoint_result,effective_tick,actor_ref,reason,source_ref,idempotency_key,source_event_id
 ) VALUES(
  p_checkpoint_event_id,p_plan_id,p_beat_id,p_field_activity_id,p_checkpoint_ref,
  p_result,p_effective_tick,p_actor_ref,p_reason,p_source_ref,p_idempotency_key,v_event_id
 );
 RETURN QUERY SELECT p_checkpoint_event_id,p_result,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.patrol_checkpoint_history(p_plan_id uuid,p_limit integer DEFAULT 100)
RETURNS TABLE(checkpoint_event_id uuid,beat_id uuid,field_activity_id uuid,
 checkpoint_ref text,checkpoint_result text,effective_tick bigint,reason text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT checkpoint_event_id,beat_id,field_activity_id,checkpoint_ref,
        checkpoint_result,effective_tick,reason
 FROM sw_police.patrol_checkpoint_event
 WHERE plan_id=p_plan_id
 ORDER BY effective_tick,checkpoint_event_id
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 500 THEN p_limit ELSE 100 END;
$bp10$;

CREATE FUNCTION sw_police.field_activity_traffic_history(p_field_activity_id uuid,p_limit integer DEFAULT 100)
RETURNS TABLE(traffic_event_id uuid,contact_id uuid,vehicle_ref text,observed_registration text,
 registration_check_ref text,stop_reason text,safe_location_ref text,traffic_state text,
 started_tick bigint,ended_tick bigint,outcome text,incident_ref text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT traffic_event_id,contact_id,vehicle_ref,observed_registration,registration_check_ref,
        stop_reason,safe_location_ref,traffic_state,started_tick,ended_tick,outcome,incident_ref
 FROM sw_police.field_activity_traffic_event
 WHERE field_activity_id=p_field_activity_id
 ORDER BY started_tick,traffic_event_id
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 500 THEN p_limit ELSE 100 END;
$bp10$;

CREATE FUNCTION sw_police.field_activity_contact_history(p_field_activity_id uuid,p_limit integer DEFAULT 100)
RETURNS TABLE(contact_id uuid,contact_kind text,contact_state text,person_ref text,
 identity_status text,contact_basis text,consent_state text,detention_state text,
 start_location_ref text,started_tick bigint,ended_tick bigint,end_location_ref text,end_outcome text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT contact_id,contact_kind,contact_state,person_ref,identity_status,contact_basis,
        consent_state,detention_state,start_location_ref,started_tick,ended_tick,end_location_ref,end_outcome
 FROM sw_police.field_activity_contact
 WHERE field_activity_id=p_field_activity_id
 ORDER BY started_tick,contact_id
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 500 THEN p_limit ELSE 100 END;
$bp10$;

REVOKE ALL ON TABLE sw_police.field_activity_contact,sw_police.field_activity_contact_event,
 sw_police.field_activity_traffic_event,sw_police.field_activity_traffic_event_history,
 sw_police.field_activity_assistance_request,sw_police.patrol_checkpoint_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;


REVOKE ALL ON FUNCTION sw_police.start_field_activity_contact(uuid,uuid,text,text,text,text,text,text,text,text,text,text,text,bigint),
 sw_police.end_field_activity_contact(uuid,text,text,text,text,text,bigint),
 sw_police.start_field_activity_traffic_event(uuid,uuid,text,text,text,text,text,text,text,text,text,bigint),
 sw_police.end_field_activity_traffic_event(uuid,text,text,text,text,text,bigint),
 sw_police.record_patrol_checkpoint(uuid,uuid,uuid,uuid,text,text,text,text,text,text,bigint),
 sw_police.request_field_activity_assistance(uuid,uuid,text,text,text,text,text,text,text,bigint),
 sw_police.patrol_checkpoint_history(uuid,integer),
 sw_police.field_activity_assistance_history(uuid,integer),
 sw_police.field_activity_contact_history(uuid,integer),
 sw_police.field_activity_traffic_history(uuid,integer)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.start_field_activity_contact(uuid,uuid,text,text,text,text,text,text,text,text,text,text,text,bigint),
 sw_police.end_field_activity_contact(uuid,text,text,text,text,text,bigint),
 sw_police.start_field_activity_traffic_event(uuid,uuid,text,text,text,text,text,text,text,text,text,bigint),
 sw_police.end_field_activity_traffic_event(uuid,text,text,text,text,text,bigint),
 sw_police.record_patrol_checkpoint(uuid,uuid,uuid,uuid,text,text,text,text,text,text,bigint),
 sw_police.request_field_activity_assistance(uuid,uuid,text,text,text,text,text,text,text,bigint)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.patrol_checkpoint_history(uuid,integer),
 sw_police.field_activity_contact_history(uuid,integer),
 sw_police.field_activity_traffic_history(uuid,integer),
 sw_police.field_activity_assistance_history(uuid,integer)
 TO sw_game_readonly,sw_game_command;

COMMIT;
