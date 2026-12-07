-- BP11 controlled conversion/linkage from a triaged communications contact
-- into the canonical BP12 incident master. No duplicate incident store is made.
BEGIN;

CREATE TABLE sw_comms.contact_incident_link (
  contact_incident_link_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contact_id uuid NOT NULL REFERENCES sw_comms.contact(contact_id),
  incident_id integer NOT NULL REFERENCES sw_incident.incident(incident_id),
  link_type text NOT NULL CHECK (link_type IN ('origin','supporting','related','duplicate')),
  actor_ref text NOT NULL CHECK (actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  reason text NOT NULL,
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE CHECK (
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(contact_id,incident_id,link_type)
);

CREATE UNIQUE INDEX contact_incident_single_origin
ON sw_comms.contact_incident_link(contact_id) WHERE link_type='origin';

CREATE FUNCTION sw_comms.reject_contact_incident_link_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP11 contact-to-incident links are append-only'; END
$guard$;

CREATE TRIGGER contact_incident_link_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_incident_link
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_incident_link_mutation();

CREATE FUNCTION sw_comms.create_incident_from_contact(
  p_contact_id uuid,p_actor_ref text,p_category_code text,p_priority smallint,
  p_severity_code text,p_operator_summary text,p_reason text,
  p_effective_tick bigint,p_idempotency_key text
) RETURNS TABLE(contact_id uuid,incident_id integer,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_incident,sw_core
AS $create$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_contact sw_comms.contact%ROWTYPE;
  v_prior sw_comms.contact_incident_link%ROWTYPE;
  v_incident_id integer;
  v_incident_event_id bigint;
  v_report_text text;
  v_identity_state text;
  v_location_confidence text;
  v_location_raw text;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact-to-incident conversion role denied';
  END IF;
  IF p_contact_id IS NULL OR p_actor_ref IS NULL
    OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_category_code IS NULL OR length(trim(p_category_code))=0
    OR p_priority NOT BETWEEN 1 AND 5
    OR p_severity_code NOT IN ('critical','high','moderate','low','unassessed')
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact-to-incident command';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('contact-incident:'||p_contact_id::text,0));
  SELECT * INTO v_contact FROM sw_comms.contact c
  WHERE c.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 source contact not found'; END IF;
  IF v_contact.test_contact OR EXISTS (
    SELECT 1 FROM sw_comms.contact_test_disposition disposition
    WHERE disposition.contact_id=v_contact.contact_id
      AND disposition.disposition_code='confirmed_test_traffic'
  ) THEN
    RAISE EXCEPTION 'BP11 test or confirmed misclassified test contacts cannot be converted into live BP12 incidents';
  END IF;
  IF v_contact.current_state<>'assessed' THEN
    RAISE EXCEPTION 'BP11 contact must be assessed before incident creation';
  END IF;
  IF v_contact.category_code IS DISTINCT FROM p_category_code
    OR v_contact.priority IS DISTINCT FROM p_priority THEN
    RAISE EXCEPTION 'BP11 incident category and priority must match the assessed contact';
  END IF;
  SELECT * INTO v_prior FROM sw_comms.contact_incident_link l
  WHERE l.contact_id=p_contact_id AND l.link_type='origin';
  IF FOUND THEN
    IF v_prior.reason<>p_reason OR v_prior.actor_ref<>p_actor_ref THEN
      RAISE EXCEPTION 'BP11 contact already has a different origin incident link';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_prior.incident_id,true; RETURN;
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'BP11 incident creation requires running player-present simulation';
  END IF;
  IF p_effective_tick>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 contact-to-incident tick cannot be in the future';
  END IF;
  IF v_contact.body_text IS NULL AND (p_operator_summary IS NULL OR length(trim(p_operator_summary))=0) THEN
    RAISE EXCEPTION 'BP11 operator summary is required when no caller-supplied text exists';
  END IF;
  v_report_text:=coalesce(v_contact.body_text,trim(p_operator_summary));
  v_identity_state:=CASE
    WHEN v_contact.anonymous THEN 'anonymous'
    WHEN v_contact.caller_person_ref IS NOT NULL OR v_contact.caller_claim IS NOT NULL THEN 'claimed'
    ELSE 'unknown'
  END;
  v_location_confidence:=CASE v_contact.location_confidence
    WHEN 'canonical_exact' THEN 'high'
    WHEN 'supported_candidate' THEN 'medium'
    WHEN 'approximate' THEN 'low'
    ELSE 'unverified'
  END;
  v_location_raw:=coalesce(v_contact.raw_location,v_contact.canonical_location_ref);

  v_incident_id:=sw_incident.create_incident(
    p_source_type=>'communications_contact',
    p_source_record_id=>p_contact_id::text,
    p_original_report_text=>v_report_text,
    p_actor_ref=>p_actor_ref,
    p_idempotency_key=>'bp11-contact-incident:'||p_contact_id::text,
    p_reporter_person_id=>NULL,
    p_caller_identity_state=>v_identity_state,
    p_category_code=>p_category_code,
    p_priority=>p_priority,
    p_severity_code=>p_severity_code,
    p_location_raw=>v_location_raw,
    p_location_ref=>v_contact.canonical_location_ref,
    p_location_type=>'raw',
    p_location_confidence=>v_location_confidence,
    p_received_tick=>NULL
  );
  SELECT i.created_event_id INTO v_incident_event_id
  FROM sw_incident.incident i WHERE i.incident_id=v_incident_id;

  INSERT INTO sw_comms.contact_incident_link(
    contact_id,incident_id,link_type,actor_ref,effective_tick,reason,
    source_event_id,idempotency_key
  ) VALUES (
    p_contact_id,v_incident_id,'origin',p_actor_ref,p_effective_tick,p_reason,
    v_incident_event_id,p_idempotency_key
  );
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'IncidentCreatedFromContact',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'incident_id',v_incident_id,'incident_ref','SWI-'||lpad(v_incident_id::text,7,'0'),
      'source_type','communications_contact','source_record_id',p_contact_id::text
    )
  );
  RETURN QUERY SELECT p_contact_id,v_incident_id,false;
END
$create$;

CREATE FUNCTION sw_comms.link_contact_to_incident(
  p_contact_id uuid,p_incident_id integer,p_link_type text,
  p_actor_ref text,p_reason text,p_effective_tick bigint,p_idempotency_key text
) RETURNS TABLE(contact_id uuid,incident_id integer,link_type text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms,sw_incident,sw_core
AS $link$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_contact sw_comms.contact%ROWTYPE;
  v_incident sw_incident.incident%ROWTYPE;
  v_prior sw_comms.contact_incident_link%ROWTYPE;
  v_event_type_id smallint;
  v_event_id bigint;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 contact/incident link role denied';
  END IF;
  IF p_contact_id IS NULL OR p_incident_id IS NULL OR p_incident_id<1
    OR p_link_type NOT IN ('supporting','related','duplicate')
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 contact/incident link';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('contact-incident-link:'||p_contact_id::text||':'||p_incident_id::text,0));
  SELECT * INTO v_contact FROM sw_comms.contact c WHERE c.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 source contact not found'; END IF;
  SELECT * INTO v_incident FROM sw_incident.incident i WHERE i.incident_id=p_incident_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP12 target incident not found'; END IF;
  SELECT * INTO v_prior FROM sw_comms.contact_incident_link l
  WHERE l.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.contact_id<>p_contact_id OR v_prior.incident_id<>p_incident_id
      OR v_prior.link_type<>p_link_type OR v_prior.actor_ref<>p_actor_ref
      OR v_prior.reason<>p_reason THEN
      RAISE EXCEPTION 'BP11 contact/incident link idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,p_incident_id,p_link_type,true; RETURN;
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_comms.contact_incident_link l
    WHERE l.contact_id=p_contact_id AND l.incident_id=p_incident_id AND l.link_type=p_link_type
  ) THEN
    RETURN QUERY SELECT p_contact_id,p_incident_id,p_link_type,true; RETURN;
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'BP11 contact/incident linking requires running player-present simulation';
  END IF;
  IF p_effective_tick>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 contact/incident link tick cannot be in the future';
  END IF;
  SELECT event_type_id INTO v_event_type_id FROM sw_core.event_type
  WHERE event_code='INCIDENT_SOURCE_LINKED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type_id,clock_timestamp(),v_runtime.world_tick,'incident',p_incident_id,
    'communications_contact:'||p_contact_id::text,
    jsonb_build_object('contact_id',p_contact_id,'link_type',p_link_type,
      'effective_tick',p_effective_tick,'reason',p_reason,'actor_ref',p_actor_ref),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_incident.incident_source_link(
    incident_id,source_type,source_record_id,link_type,linked_tick,source_event_id,source_ref
  ) VALUES (
    p_incident_id,'communications_contact',p_contact_id::text,p_link_type,
    p_effective_tick,v_event_id,'communications_contact:'||p_contact_id::text
  );
  INSERT INTO sw_incident.incident_event(
    incident_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,source_ref,reason
  ) VALUES (
    p_incident_id,v_event_id,'source_linked',v_incident.status,v_incident.status,
    p_effective_tick,p_actor_ref,'communications_contact:'||p_contact_id::text,p_reason
  );
  UPDATE sw_runtime.state SET last_event_id=v_event_id,updated_at=clock_timestamp()
  WHERE singleton=1;
  INSERT INTO sw_comms.contact_incident_link(
    contact_id,incident_id,link_type,actor_ref,effective_tick,reason,
    source_event_id,idempotency_key
  ) VALUES (
    p_contact_id,p_incident_id,p_link_type,p_actor_ref,p_effective_tick,p_reason,
    v_event_id,p_idempotency_key
  );
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'IncidentLinked',v_contact.current_state,v_contact.current_state,
    p_actor_ref,p_effective_tick,p_reason,p_idempotency_key,
    jsonb_build_object('incident_id',p_incident_id,'link_type',p_link_type)
  );
  RETURN QUERY SELECT p_contact_id,p_incident_id,p_link_type,false;
END
$link$;

REVOKE ALL ON TABLE sw_comms.contact_incident_link FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_comms FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.create_incident_from_contact(uuid,text,text,smallint,text,text,text,bigint,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_comms.link_contact_to_incident(uuid,integer,text,text,text,bigint,text) TO sw_game_command;
COMMENT ON TABLE sw_comms.contact_incident_link IS 'Append-only bridge from BP11 communications contacts to the canonical BP12 incident master; duplicate links do not merge or close incidents.';

COMMIT;
