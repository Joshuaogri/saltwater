-- BP15 durable case-chronology projection for BP16 investigative events.
-- Applied only in disposable PostgreSQL acceptance until separately authorised.
BEGIN;

ALTER TABLE sw_police.case_event
  ADD COLUMN investigation_id text,
  ADD COLUMN investigation_event_id text,
  ADD COLUMN investigation_source_refs text[] NOT NULL DEFAULT '{}'::text[];

ALTER TABLE sw_police.case_event
  DROP CONSTRAINT case_event_event_kind_check;
ALTER TABLE sw_police.case_event
  ADD CONSTRAINT case_event_event_kind_check CHECK(event_kind IN (
    'CASE_REGISTERED','CASE_OWNER_ASSIGNED','CASE_STATE_CHANGED',
    'CASE_ADMINISTRATION_UPDATED','INVESTIGATION_ACTIVITY_RECORDED'
  ));

ALTER TABLE sw_police.case_event
  ADD CONSTRAINT case_event_investigation_link_pair_check CHECK (
    (investigation_id IS NULL AND investigation_event_id IS NULL)
    OR (investigation_id IS NOT NULL AND investigation_event_id IS NOT NULL)
  );

CREATE UNIQUE INDEX case_event_investigation_event_unique
  ON sw_police.case_event(investigation_id,investigation_event_id)
  WHERE investigation_id IS NOT NULL;

CREATE FUNCTION sw_police.record_investigation_activity(
  p_case_id text,
  p_investigation_id text,
  p_investigation_event_id text,
  p_event_kind text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_reason text,
  p_source_refs text[],
  p_idempotency_key text
) RETURNS TABLE(case_id text,case_event_id bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp15_bp16_activity$
DECLARE
  v_case sw_police.case_record%ROWTYPE;
  v_prior sw_police.case_event%ROWTYPE;
  v_event_id bigint;
BEGIN
  IF p_case_id IS NULL OR length(btrim(p_case_id)) NOT BETWEEN 1 AND 64
     OR p_investigation_id IS NULL OR length(btrim(p_investigation_id)) NOT BETWEEN 1 AND 128
     OR p_investigation_event_id IS NULL OR length(btrim(p_investigation_event_id)) NOT BETWEEN 1 AND 160
     OR p_event_kind IS NULL OR length(btrim(p_event_kind)) NOT BETWEEN 1 AND 100
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
     OR p_source_refs IS NULL OR array_position(p_source_refs,NULL) IS NOT NULL
     OR length('BP16:'||p_investigation_id||':'||p_investigation_event_id)>200
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 8 AND 160
  THEN
    RAISE EXCEPTION 'invalid BP15/BP16 investigation chronology projection';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(
    'BP15:BP16:'||p_case_id||':'||p_investigation_id||':'||p_investigation_event_id,0));

  SELECT * INTO v_case FROM sw_police.case_record
  WHERE case_record.case_id=p_case_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP15 parent case not found for BP16 chronology projection';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.investigation_record i
    WHERE i.investigation_id=p_investigation_id AND i.case_id=p_case_id
  ) THEN
    RAISE EXCEPTION 'BP16 investigation does not belong to the supplied BP15 case';
  END IF;

  SELECT * INTO v_prior FROM sw_police.case_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.case_id<>p_case_id
       OR v_prior.event_kind<>'INVESTIGATION_ACTIVITY_RECORDED'
       OR v_prior.investigation_id<>p_investigation_id
       OR v_prior.investigation_event_id<>p_investigation_event_id
       OR v_prior.actor_ref<>p_actor_ref
       OR v_prior.effective_tick<>p_effective_tick
       OR v_prior.reason<>p_reason
       OR v_prior.investigation_source_refs<>p_source_refs
       OR v_prior.source_ref<>'BP16:'||p_investigation_id||':'||p_investigation_event_id
    THEN
      RAISE EXCEPTION 'BP15/BP16 chronology projection idempotency conflict';
    END IF;
    RETURN QUERY SELECT p_case_id,v_prior.case_event_id,true;
    RETURN;
  END IF;

  SELECT existing_event.case_event_id INTO v_event_id
  FROM sw_police.case_event AS existing_event
  WHERE existing_event.investigation_id=p_investigation_id
    AND existing_event.investigation_event_id=p_investigation_event_id;
  IF FOUND THEN
    RAISE EXCEPTION 'BP16 event is already projected under another idempotency key';
  END IF;

  INSERT INTO sw_police.case_event(
    case_id,event_kind,actor_ref,effective_tick,reason,source_ref,idempotency_key,
    investigation_id,investigation_event_id,investigation_source_refs
  ) VALUES (
    p_case_id,'INVESTIGATION_ACTIVITY_RECORDED',p_actor_ref,p_effective_tick,p_reason,
    'BP16:'||p_investigation_id||':'||p_investigation_event_id,p_idempotency_key,
    p_investigation_id,p_investigation_event_id,p_source_refs
  ) RETURNING sw_police.case_event.case_event_id INTO v_event_id;

  UPDATE sw_police.case_record
  SET last_event_tick=GREATEST(last_event_tick,p_effective_tick)
  WHERE case_record.case_id=p_case_id;

  RETURN QUERY SELECT p_case_id,v_event_id,false;
END
$bp15_bp16_activity$;

REVOKE ALL ON FUNCTION sw_police.record_investigation_activity(
  text,text,text,text,text,bigint,text,text[],text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_investigation_activity(
  text,text,text,text,text,bigint,text,text[],text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.record_investigation_activity(
  text,text,text,text,text,bigint,text,text[],text
) IS 'Append-only, idempotent projection of BP16 domain events into the owning BP15 case chronology. It preserves the BP15 case state and stores the originating BP16 event identity and source references.';

COMMIT;
