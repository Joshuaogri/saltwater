-- BP11 materially connected callers use BP03's existing person identity.
-- This records a reference only; it never creates/promotes a person or changes population.
BEGIN;

ALTER TABLE sw_comms.contact
  ADD COLUMN caller_person_id integer
  REFERENCES sw_people.person(person_id);

CREATE FUNCTION sw_comms.link_contact_person_caller(
  p_contact_id uuid,
  p_person_id integer,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,person_id integer,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $person_caller$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_person_ref text;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 person caller linkage requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL
    OR p_person_id IS NULL OR p_person_id<1
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL
    OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 materially connected person reference';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 person caller linkage requires the current running player-present tick';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'PersonCallerLinked'
      OR v_event.actor_ref<>p_actor_ref
      OR v_event.effective_tick<>p_effective_tick
      OR v_event.reason<>p_reason
      OR v_event.payload->>'person_id'<>p_person_id::text THEN
      RAISE EXCEPTION 'BP11 person caller idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,p_person_id,true;
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_people.person p WHERE p.person_id=p_person_id
  ) THEN
    RAISE EXCEPTION 'BP11 materially connected caller must be an existing BP03 person';
  END IF;
  IF v_contact.anonymous OR v_contact.caller_business_ref IS NOT NULL THEN
    RAISE EXCEPTION 'BP11 person caller cannot overwrite anonymous or business caller identity';
  END IF;
  v_person_ref:='person:'||p_person_id::text;
  IF v_contact.caller_person_ref IS NOT NULL
     AND v_contact.caller_person_ref<>v_person_ref THEN
    RAISE EXCEPTION 'BP11 contact already has a different caller identity claim';
  END IF;
  IF v_contact.caller_person_id IS NOT NULL
     AND v_contact.caller_person_id<>p_person_id THEN
    RAISE EXCEPTION 'BP11 contact already has a different canonical person identity';
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact
  SET caller_person_ref=v_person_ref,caller_person_id=p_person_id
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'PersonCallerLinked',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object('person_id',p_person_id,'person_ref',v_person_ref,'owner_blueprint','BP03')
  );

  RETURN QUERY SELECT p_contact_id,p_person_id,false;
END
$person_caller$;

REVOKE ALL ON FUNCTION sw_comms.link_contact_person_caller(uuid,integer,text,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.link_contact_person_caller(uuid,integer,text,bigint,text,text) TO sw_game_command;
COMMENT ON FUNCTION sw_comms.link_contact_person_caller(uuid,integer,text,bigint,text,text) IS
 'Links a materially connected caller to an existing BP03 person ID. It never creates a person or changes the population counter; anonymous, business and conflicting caller identities are protected.';

COMMIT;
