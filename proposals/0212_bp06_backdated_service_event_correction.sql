-- BP06 append-only, authorised backdated correction for a completed service event.
-- The original event remains unchanged; the correction projection carries both effective and recorded time.
BEGIN;

CREATE TABLE sw_police.personnel_service_event_correction (
  correction_id uuid PRIMARY KEY,
  target_service_event_id bigint NOT NULL UNIQUE
    REFERENCES sw_police.personnel_service_event(service_event_id),
  prior_effective_tick bigint NOT NULL CHECK(prior_effective_tick>=0),
  corrected_effective_tick bigint NOT NULL CHECK(corrected_effective_tick>=0),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 20 AND 500),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(corrected_effective_tick<prior_effective_tick),
  CHECK(recorded_tick>=prior_effective_tick)
);

CREATE TRIGGER personnel_service_event_correction_immutable
BEFORE UPDATE OR DELETE ON sw_police.personnel_service_event_correction
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE TRIGGER personnel_service_event_correction_no_truncate
BEFORE TRUNCATE ON sw_police.personnel_service_event_correction
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.correct_personnel_service_event_effective_tick(
  p_target_service_event_id bigint,
  p_corrected_effective_tick bigint,
  p_authority_ref text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime,sw_core
AS $bp06_correction$
DECLARE
  v_target sw_police.personnel_service_event%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_old sw_police.personnel_service_event_correction%ROWTYPE;
  v_person_id integer;
  v_tick bigint;
  v_event bigint;
  v_correction_id uuid:=gen_random_uuid();
  v_prior_tick bigint;
BEGIN
  IF p_target_service_event_id IS NULL OR p_corrected_effective_tick IS NULL
     OR p_corrected_effective_tick<0
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 20 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'invalid BP06 backdated correction request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP06:CORRECT:'||p_target_service_event_id::text,0));
  SELECT * INTO STRICT v_target FROM sw_police.personnel_service_event
    WHERE service_event_id=p_target_service_event_id FOR UPDATE;

  SELECT * INTO v_old FROM sw_police.personnel_service_event_correction
    WHERE target_service_event_id=p_target_service_event_id;
  IF FOUND THEN
    IF ROW(v_old.corrected_effective_tick,v_old.authority_ref,v_old.actor_ref,
           v_old.reason,v_old.source_ref)
       IS DISTINCT FROM
       ROW(p_corrected_effective_tick,p_authority_ref,p_actor_ref,p_reason,p_source_ref) THEN
      RAISE EXCEPTION 'BP06 correction replay conflicts with original correction';
    END IF;
    RETURN v_old.correction_id;
  END IF;

  IF v_target.event_kind<>'service_state_changed'
     OR v_target.new_state NOT IN ('separated','retired')
     OR p_corrected_effective_tick>=v_target.effective_tick THEN
    RAISE EXCEPTION 'BP06 backdated correction requires a completed separation/retirement event and an earlier effective tick';
  END IF;

  SELECT * INTO STRICT v_engagement FROM sw_police.personnel_service_engagement
    WHERE appointment_id=v_target.appointment_id FOR UPDATE;
  IF v_engagement.service_state<>v_target.new_state
     OR v_engagement.effective_to_tick IS DISTINCT FROM v_target.effective_tick
     OR p_corrected_effective_tick<v_engagement.effective_from_tick THEN
    RAISE EXCEPTION 'BP06 correction would not reconcile with the authoritative service engagement interval';
  END IF;

  SELECT max(effective_tick) INTO v_prior_tick
  FROM sw_police.personnel_service_event
  WHERE appointment_id=v_target.appointment_id
    AND service_event_id<>v_target.service_event_id
    AND effective_tick<=v_target.effective_tick;
  IF v_prior_tick IS NOT NULL AND p_corrected_effective_tick<=v_prior_tick THEN
    RAISE EXCEPTION 'BP06 corrected effective tick would reorder prior service history';
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.personnel_service_event
    WHERE appointment_id=v_target.appointment_id
      AND effective_tick>v_target.effective_tick
  ) THEN
    RAISE EXCEPTION 'BP06 correction cannot move a service event ahead of later recorded service history';
  END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF v_tick<v_target.effective_tick THEN
    RAISE EXCEPTION 'BP06 correction must be recorded after the original effective event';
  END IF;
  SELECT p.person_id INTO STRICT v_person_id FROM sw_police.personnel p
    WHERE p.personnel_id=v_target.personnel_id;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_person_id,p_source_ref,
    jsonb_build_object('operation','personnel_service_event_corrected',
      'target_service_event_id',p_target_service_event_id,
      'original_effective_tick',v_target.effective_tick,
      'corrected_effective_tick',p_corrected_effective_tick,
      'recorded_tick',v_tick,'authority_ref',p_authority_ref,
      'actor_ref',p_actor_ref,'reason',p_reason),
    'BP06:CORRECTION:'||p_target_service_event_id::text
    FROM sw_core.event_type WHERE event_code='PERSONNEL_SERVICE_CHANGED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP06 service-change event type is missing'; END IF;

  INSERT INTO sw_police.personnel_service_event_correction(
    correction_id,target_service_event_id,prior_effective_tick,
    corrected_effective_tick,recorded_tick,authority_ref,actor_ref,
    reason,source_ref,event_id
  ) VALUES(
    v_correction_id,p_target_service_event_id,v_target.effective_tick,
    p_corrected_effective_tick,v_tick,p_authority_ref,p_actor_ref,
    p_reason,p_source_ref,v_event
  );

  INSERT INTO sw_police.personnel_service_event(
    event_id,personnel_id,appointment_id,event_kind,prior_state,new_state,
    effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES(
    v_event,v_target.personnel_id,v_target.appointment_id,'record_corrected',
    v_target.new_state,v_target.new_state,v_tick,p_actor_ref,p_authority_ref,
    p_source_ref||':RECORDED','Backdated effective-time correction: '||p_reason
  );

  UPDATE sw_police.personnel_service_engagement
     SET effective_to_tick=p_corrected_effective_tick
   WHERE appointment_id=v_target.appointment_id
     AND effective_to_tick=v_target.effective_tick;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP06 correction could not reconcile the service engagement interval'; END IF;

  RETURN v_correction_id;
END
$bp06_correction$;

CREATE VIEW sw_police.personnel_service_event_current
WITH (security_barrier=true)
AS
SELECT e.service_event_id,e.event_id,e.personnel_id,e.appointment_id,e.event_kind,
  e.prior_state,e.new_state,
  COALESCE(c.corrected_effective_tick,e.effective_tick) AS effective_tick,
  e.created_at AS original_recorded_at,
  c.recorded_tick AS correction_recorded_tick,
  c.recorded_at AS correction_recorded_at,
  c.authority_ref AS correction_authority_ref,
  c.source_ref AS correction_source_ref
FROM sw_police.personnel_service_event e
LEFT JOIN sw_police.personnel_service_event_correction c
  ON c.target_service_event_id=e.service_event_id;

REVOKE ALL ON TABLE sw_police.personnel_service_event_correction FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.personnel_service_event_current TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.correct_personnel_service_event_effective_tick(
  bigint,bigint,text,text,text,text
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.correct_personnel_service_event_effective_tick(
  bigint,bigint,text,text,text,text
) TO sw_game_command;

COMMIT;
