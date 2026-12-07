-- BP11 business callers use BP04's canonical business identity.
-- This records a reference only; it never creates or promotes a person.
BEGIN;

ALTER TABLE sw_comms.contact
  ADD COLUMN caller_business_ref text
  REFERENCES sw_property.business(business_id);

CREATE FUNCTION sw_comms.link_contact_business_caller(
  p_contact_id uuid,
  p_business_id text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_idempotency_key text
) RETURNS TABLE(contact_id uuid,business_id text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $business_caller$
DECLARE
  v_contact sw_comms.contact%ROWTYPE;
  v_event sw_comms.contact_event%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 business caller linkage requires an authorised game role';
  END IF;
  IF p_contact_id IS NULL
    OR p_business_id IS NULL OR length(btrim(p_business_id)) NOT BETWEEN 1 AND 200
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL
    OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid BP11 business caller reference';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 business caller linkage requires the current running player-present tick';
  END IF;

  SELECT * INTO v_contact FROM sw_comms.contact
  WHERE contact.contact_id=p_contact_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP11 contact not found'; END IF;

  SELECT * INTO v_event FROM sw_comms.contact_event
  WHERE contact_event.contact_id=p_contact_id
    AND contact_event.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.event_type<>'BusinessCallerLinked'
      OR v_event.actor_ref<>p_actor_ref
      OR v_event.effective_tick<>p_effective_tick
      OR v_event.reason<>p_reason
      OR v_event.payload->>'business_id'<>p_business_id THEN
      RAISE EXCEPTION 'BP11 business caller idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_contact_id,p_business_id,true;
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_property.business b WHERE b.business_id=p_business_id
  ) THEN
    RAISE EXCEPTION 'BP11 caller business must be an existing BP04 business';
  END IF;
  IF v_contact.anonymous OR v_contact.caller_person_ref IS NOT NULL THEN
    RAISE EXCEPTION 'BP11 business caller cannot overwrite anonymous or person caller identity';
  END IF;
  IF v_contact.caller_business_ref IS NOT NULL
     AND v_contact.caller_business_ref<>p_business_id THEN
    RAISE EXCEPTION 'BP11 contact already has a different business caller reference';
  END IF;

  PERFORM set_config('sw_comms.writer','on',true);
  UPDATE sw_comms.contact
  SET caller_business_ref=p_business_id
  WHERE contact.contact_id=p_contact_id;
  PERFORM set_config('sw_comms.writer','off',true);

  INSERT INTO sw_comms.contact_event(
    contact_id,event_type,prior_state,resulting_state,actor_ref,
    effective_tick,reason,idempotency_key,payload
  ) VALUES (
    p_contact_id,'BusinessCallerLinked',v_contact.current_state,
    v_contact.current_state,p_actor_ref,p_effective_tick,p_reason,
    p_idempotency_key,jsonb_build_object('business_id',p_business_id,'owner_blueprint','BP04')
  );

  RETURN QUERY SELECT p_contact_id,p_business_id,false;
END
$business_caller$;

REVOKE ALL ON FUNCTION sw_comms.link_contact_business_caller(uuid,text,text,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.link_contact_business_caller(uuid,text,text,bigint,text,text) TO sw_game_command;
COMMENT ON FUNCTION sw_comms.link_contact_business_caller(uuid,text,text,bigint,text,text) IS
 'Links a contact to an existing BP04 business ID. It does not create a person, infer an individual caller, or overwrite an anonymous/person identity.';

COMMIT;
