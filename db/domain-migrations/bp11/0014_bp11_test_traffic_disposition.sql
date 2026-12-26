-- BP11 correction for test traffic misclassified as a live public contact.
-- The original contact and events remain intact; confirmed test traffic cannot become a live BP12 incident.
BEGIN;

CREATE TABLE sw_comms.contact_test_disposition (
  disposition_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contact_id uuid NOT NULL UNIQUE REFERENCES sw_comms.contact(contact_id),
  disposition_code text NOT NULL CHECK(disposition_code='confirmed_test_traffic'),
  actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_comms.reject_contact_test_disposition_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 test-traffic disposition is append-only';
END
$guard$;
CREATE TRIGGER contact_test_disposition_append_only
BEFORE UPDATE OR DELETE ON sw_comms.contact_test_disposition
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_contact_test_disposition_mutation();

CREATE FUNCTION sw_comms.record_test_traffic_disposition(
  p_contact_id uuid,p_actor_ref text,p_effective_tick bigint,
  p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(contact_id uuid,disposition_code text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $test_traffic$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_existing sw_comms.contact_test_disposition%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_disposition_id bigint;
  v_has_origin_link boolean := false;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 test-traffic disposition requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_idempotency_key IS NULL
    OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 test-traffic disposition';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 test-traffic correction requires the current running player-present tick';
  END IF;
  SELECT c.* INTO v_contact FROM sw_comms.contact c
  WHERE c.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;
  IF v_contact.test_contact THEN
    RAISE EXCEPTION 'BP11 contact was already correctly classified as test traffic';
  END IF;
  IF to_regclass('sw_comms.contact_incident_link') IS NOT NULL THEN
    EXECUTE
      'SELECT EXISTS (SELECT 1 FROM sw_comms.contact_incident_link l '
      'WHERE l.contact_id=$1 AND l.link_type=''origin'')'
      INTO v_has_origin_link USING p_contact_id;
  END IF;
  IF v_has_origin_link THEN
    RAISE EXCEPTION 'BP11 contact already created a BP12 incident; BP12 correction authority is required';
  END IF;
  SELECT d.* INTO v_existing FROM sw_comms.contact_test_disposition d
  WHERE d.contact_id=p_contact_id;
  IF FOUND THEN
    IF v_existing.actor_ref<>p_actor_ref OR v_existing.effective_tick<>p_effective_tick
      OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref
      OR v_existing.idempotency_key<>p_idempotency_key THEN
      RAISE EXCEPTION 'BP11 contact already has a different test-traffic disposition';
    END IF;
    RETURN QUERY SELECT p_contact_id,v_existing.disposition_code,true;
    RETURN;
  END IF;
  INSERT INTO sw_comms.contact_test_disposition(
    contact_id,disposition_code,actor_ref,effective_tick,reason,source_ref,idempotency_key
  ) VALUES (
    p_contact_id,'confirmed_test_traffic',p_actor_ref,p_effective_tick,
    p_reason,p_source_ref,p_idempotency_key
  ) RETURNING disposition_id INTO v_disposition_id;
  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'TestTrafficDispositionRecorded',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object(
      'disposition_id',v_disposition_id,
      'disposition_code','confirmed_test_traffic',
      'source_ref',p_source_ref,
      'live_incident_creation_blocked',true
    )
  );
  RETURN QUERY SELECT p_contact_id,'confirmed_test_traffic'::text,false;
END
$test_traffic$;

REVOKE ALL ON sw_comms.contact_test_disposition FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_comms.record_test_traffic_disposition(uuid,text,bigint,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.record_test_traffic_disposition(uuid,text,bigint,text,text,text) TO sw_game_command;
COMMENT ON TABLE sw_comms.contact_test_disposition IS
 'Append-only BP11 correction record for live contacts later confirmed as test traffic; the original contact remains intact and conversion to a live BP12 incident is blocked.';

COMMIT;
