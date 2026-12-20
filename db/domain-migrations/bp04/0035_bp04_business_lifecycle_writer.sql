-- BP04 migration 0035: controlled append-only business lifecycle event writer.
-- Extracted from historical proposal 0289; function owner is sw_property_owner.
BEGIN;

CREATE OR REPLACE FUNCTION sw_property.record_business_operational_event(
  p_business_id text,
  p_establishment_id text,
  p_event_type text,
  p_effective_tick bigint,
  p_recorded_tick bigint,
  p_actor_ref text,
  p_source_ref text,
  p_idempotency_key text,
  p_event_payload jsonb
) RETURNS TABLE(event_id uuid, replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_property
AS $bp04_event$
DECLARE
  v_prior sw_property.business_operational_event%ROWTYPE;
  v_event_id uuid;
BEGIN
  IF p_business_id IS NULL OR length(btrim(p_business_id)) NOT BETWEEN 1 AND 160
     OR p_establishment_id IS NULL OR length(btrim(p_establishment_id)) NOT BETWEEN 1 AND 160
     OR p_event_type IS NULL OR p_event_type NOT IN
       ('business_temporarily_closed','business_reopened','capacity_changed')
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_recorded_tick IS NULL OR p_recorded_tick<0
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^npc-director:[A-Za-z0-9._/-]{1,120}$'
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_event_payload IS NULL OR jsonb_typeof(p_event_payload)<>'object'
  THEN RAISE EXCEPTION 'invalid BP04 business lifecycle event request'; END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP04:BUSINESS:OPERATIONAL:EVENT',0));
  SELECT e.* INTO v_prior FROM sw_property.business_operational_event e
  WHERE e.idempotency_key=p_idempotency_key FOR UPDATE;
  IF FOUND THEN
    IF ROW(v_prior.business_id,v_prior.establishment_id,v_prior.event_type,
       v_prior.effective_tick,v_prior.recorded_tick,v_prior.actor_ref,
       v_prior.source_ref,v_prior.event_payload)
       IS DISTINCT FROM
       ROW(p_business_id,p_establishment_id,p_event_type,p_effective_tick,
       p_recorded_tick,p_actor_ref,btrim(p_source_ref),p_event_payload)
    THEN RAISE EXCEPTION 'BP04 lifecycle event idempotency conflict'; END IF;
    RETURN QUERY SELECT v_prior.event_id,true;
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_property.establishment e
    WHERE e.establishment_id=p_establishment_id AND e.business_id=p_business_id
  ) THEN RAISE EXCEPTION 'BP04 business and establishment do not match'; END IF;

  INSERT INTO sw_property.business_operational_event(
    business_id,establishment_id,event_type,effective_tick,recorded_tick,
    actor_ref,source_ref,idempotency_key,event_payload
  ) VALUES (
    p_business_id,p_establishment_id,p_event_type,p_effective_tick,p_recorded_tick,
    p_actor_ref,btrim(p_source_ref),p_idempotency_key,p_event_payload
  ) RETURNING sw_property.business_operational_event.event_id INTO v_event_id;

  RETURN QUERY SELECT v_event_id,false;
END
$bp04_event$;

REVOKE ALL ON FUNCTION sw_property.record_business_operational_event(
  text,text,text,bigint,bigint,text,text,text,jsonb
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_property.record_business_operational_event(
  text,text,text,bigint,bigint,text,text,text,jsonb
) TO sw_game_command;

COMMENT ON FUNCTION sw_property.record_business_operational_event(
  text,text,text,bigint,bigint,text,text,text,jsonb
) IS 'Controlled, idempotent BP04 NPC Director business lifecycle writer. Writes only allowed lifecycle events to the immutable event ledger.';

COMMIT;
