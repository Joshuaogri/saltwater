-- BP30-owned minimal civil-registration authority record.
-- Stores a person link and registrar decision reference only; no duplicate civil dossier.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('CIVIL_REGISTRATION_RECORDED','A BP30-authorised civil registration reference was recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_governance.civil_registration_record (
 registration_ref text PRIMARY KEY CHECK(length(btrim(registration_ref)) BETWEEN 3 AND 180),
 person_id integer NOT NULL REFERENCES sw_people.person(person_id),
 registration_kind text NOT NULL CHECK(registration_kind IN
  ('birth','death','marriage','name_change','other')),
 registrar_authority_ref text NOT NULL REFERENCES sw_governance.authority_grant(authority_grant_id),
 authority_decision_ref text NOT NULL REFERENCES sw_governance.governance_decision(decision_id),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 recorded_tick bigint NOT NULL CHECK(recorded_tick>=effective_tick),
 source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
 idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 180),
 event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 recorded_at timestamptz NOT NULL DEFAULT now()
);

CREATE TRIGGER civil_registration_record_immutable
BEFORE UPDATE OR DELETE ON sw_governance.civil_registration_record
FOR EACH ROW EXECUTE FUNCTION sw_governance.reject_authority_record_mutation();
CREATE TRIGGER civil_registration_record_no_truncate
BEFORE TRUNCATE ON sw_governance.civil_registration_record
FOR EACH STATEMENT EXECUTE FUNCTION sw_governance.reject_authority_record_mutation();

CREATE FUNCTION sw_governance.record_civil_registration(
 p_registration_ref text,
 p_person_id integer,
 p_registration_kind text,
 p_authority_decision_ref text,
 p_actor_ref text,
 p_effective_tick bigint,
 p_source_ref text,
 p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_governance,sw_people,sw_runtime,sw_core
AS $bp30_civil$
DECLARE
 v_tick bigint;
 v_authority_ref text;
 v_authority_code text;
 v_existing sw_governance.civil_registration_record%ROWTYPE;
 v_event bigint;
BEGIN
 IF p_registration_ref IS NULL OR length(btrim(p_registration_ref)) NOT BETWEEN 3 AND 180
  OR p_person_id IS NULL
  OR p_registration_kind IS NULL OR p_registration_kind NOT IN ('birth','death','marriage','name_change','other')
  OR p_authority_decision_ref IS NULL
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_effective_tick IS NULL OR p_effective_tick<0
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 3 AND 200
  OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'civil registration reference, person, kind, authority and provenance are required';
 END IF;

 SELECT d.authority_grant_id,g.authority_code
 INTO v_authority_ref,v_authority_code
 FROM sw_governance.governance_decision d
 JOIN sw_governance.authority_grant g USING(authority_grant_id)
 WHERE d.decision_id=p_authority_decision_ref;

 IF NOT FOUND OR v_authority_code<>'CIVIL_REGISTRAR'
  OR NOT sw_governance.decision_authorises(
   p_authority_decision_ref,p_actor_ref,'civil_registration','person',p_person_id::text,p_effective_tick
  ) THEN
  RAISE EXCEPTION 'civil registration requires an effective BP30 civil registrar authority decision for this person';
 END IF;

 PERFORM 1 FROM sw_people.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'civil registration person does not exist'; END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 IF p_effective_tick>v_tick THEN RAISE EXCEPTION 'civil registration cannot be effective in the future'; END IF;

 SELECT * INTO v_existing FROM sw_governance.civil_registration_record
 WHERE source_ref=p_source_ref OR idempotency_key=p_idempotency_key OR registration_ref=p_registration_ref;
 IF FOUND THEN
  IF ROW(v_existing.registration_ref,v_existing.person_id,v_existing.registration_kind,
    v_existing.registrar_authority_ref,v_existing.authority_decision_ref,v_existing.effective_tick,
    v_existing.source_ref,v_existing.idempotency_key)
   IS DISTINCT FROM ROW(p_registration_ref,p_person_id,p_registration_kind,
    v_authority_ref,p_authority_decision_ref,p_effective_tick,p_source_ref,p_idempotency_key) THEN
   RAISE EXCEPTION 'civil registration replay conflicts with the authoritative record';
  END IF;
  RETURN v_existing.event_id;
 END IF;

 INSERT INTO sw_core.simulation_event(
  event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
 )
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id::text,p_source_ref,
  jsonb_build_object('registration_ref',p_registration_ref,'registration_kind',p_registration_kind,
   'registrar_authority_ref',v_authority_ref,'authority_decision_ref',p_authority_decision_ref,
   'effective_tick',p_effective_tick,'recorded_tick',v_tick,'registry_owner_ref','BP30'),
  'SW-BP30:CIVIL-REG:'||p_registration_ref
 FROM sw_core.event_type WHERE event_code='CIVIL_REGISTRATION_RECORDED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'CIVIL_REGISTRATION_RECORDED event type is missing'; END IF;

 INSERT INTO sw_governance.civil_registration_record(
  registration_ref,person_id,registration_kind,registrar_authority_ref,
  authority_decision_ref,effective_tick,recorded_tick,source_ref,idempotency_key,event_id
 ) VALUES(
  p_registration_ref,p_person_id,p_registration_kind,v_authority_ref,
  p_authority_decision_ref,p_effective_tick,v_tick,p_source_ref,p_idempotency_key,v_event
 );
 RETURN v_event;
END
$bp30_civil$;

REVOKE ALL ON sw_governance.civil_registration_record
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_governance.record_civil_registration(
 text,integer,text,text,text,bigint,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.record_civil_registration(
 text,integer,text,text,text,bigint,text,text
) TO sw_game_command;

COMMIT;
