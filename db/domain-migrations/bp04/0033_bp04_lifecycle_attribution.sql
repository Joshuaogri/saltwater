BEGIN;
ALTER TABLE sw_property.business_operational_event
  ADD COLUMN reason text NOT NULL DEFAULT 'Operational state change'
    CHECK (length(trim(reason)) BETWEEN 1 AND 500),
  ADD COLUMN evidence_class text NOT NULL DEFAULT 'generated_fictional_canon'
    CHECK (evidence_class IN ('source_documented','generated_fictional_canon','gameplay_action'));

CREATE FUNCTION sw_property.append_property_lifecycle_event(
 p_property_id text,p_event_type text,p_effective_tick bigint,p_recorded_tick bigint,
 p_actor_ref text,p_reason text,p_source_ref text,p_idempotency_key text,
 p_evidence_class text,p_event_payload jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(lifecycle_event_id text,property_id text)
LANGUAGE plpgsql AS $bp04$
DECLARE v_prior sw_property.property_lifecycle_event%ROWTYPE; v_id text;
BEGIN
 IF p_property_id IS NULL OR p_event_type IS NULL OR length(trim(p_event_type)) NOT BETWEEN 1 AND 100
 OR p_effective_tick IS NULL OR p_effective_tick<0 OR p_recorded_tick IS NULL OR p_recorded_tick<0
 OR p_actor_ref IS NULL OR length(trim(p_actor_ref)) NOT BETWEEN 1 AND 200
 OR p_reason IS NULL OR length(trim(p_reason)) NOT BETWEEN 1 AND 500
 OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_evidence_class NOT IN ('source_documented','generated_fictional_canon','gameplay_action')
 OR p_event_payload IS NULL OR jsonb_typeof(p_event_payload)<>'object' THEN
  RAISE EXCEPTION 'invalid property lifecycle event request';
 END IF;
 PERFORM 1 FROM sw_property.property_site WHERE property_site.property_id=p_property_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'property lifecycle target not found'; END IF;
 SELECT * INTO v_prior FROM sw_property.property_lifecycle_event
 WHERE property_lifecycle_event.property_id=p_property_id
 AND property_lifecycle_event.idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.event_type<>p_event_type OR v_prior.effective_tick<>p_effective_tick
   OR v_prior.recorded_tick<>p_recorded_tick OR v_prior.actor_ref<>p_actor_ref
   OR v_prior.narrative<>p_reason OR v_prior.source_ref<>p_source_ref
   OR v_prior.evidence_class<>p_evidence_class OR v_prior.event_payload<>p_event_payload THEN
   RAISE EXCEPTION 'property lifecycle idempotency key conflicts with prior event';
  END IF;
  RETURN QUERY SELECT v_prior.lifecycle_event_id,p_property_id; RETURN;
 END IF;
 IF EXISTS (SELECT 1 FROM sw_property.property_lifecycle_event e
  WHERE e.property_id=p_property_id AND
   (p_effective_tick<(SELECT max(x.effective_tick) FROM sw_property.property_lifecycle_event x WHERE x.property_id=p_property_id)
    OR p_recorded_tick<(SELECT max(x.recorded_tick) FROM sw_property.property_lifecycle_event x WHERE x.property_id=p_property_id))) THEN
  RAISE EXCEPTION 'property lifecycle ticks cannot move backwards';
 END IF;
 v_id:='SWPLE-GAME-'||replace(gen_random_uuid()::text,'-','');
 INSERT INTO sw_property.property_lifecycle_event(
  lifecycle_event_id,property_id,event_type,effective_tick,event_status,
  historical_date_known,financial_transaction_created,narrative,source_dataset,
  recorded_tick,actor_ref,source_ref,idempotency_key,evidence_class,event_payload
 ) VALUES (
  v_id,p_property_id,p_event_type,p_effective_tick,'recorded',false,false,
  p_reason,'BP04-GAMEPLAY-PROPERTY-LIFECYCLE',p_recorded_tick,p_actor_ref,
  p_source_ref,p_idempotency_key,p_evidence_class,p_event_payload
 );
 RETURN QUERY SELECT v_id,p_property_id;
END
$bp04$;
REVOKE ALL ON FUNCTION sw_property.append_property_lifecycle_event(text,text,bigint,bigint,text,text,text,text,text,jsonb) FROM PUBLIC;
COMMIT;
