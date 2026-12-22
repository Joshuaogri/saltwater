-- BP06 controlled rehire: reuse the canonical person and personnel dossier,
-- while creating a new primary service appointment after a completed separation.
BEGIN;

CREATE FUNCTION sw_police.rehire_personnel_service(
  p_appointment_id uuid,
  p_personnel_id uuid,
  p_effective_from_tick bigint,
  p_authority_ref text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_runtime,sw_core
AS $bp06_rehire$
DECLARE
  v_tick bigint;
  v_person_id integer;
  v_personnel sw_police.personnel%ROWTYPE;
  v_person_state sw_people.population_state%ROWTYPE;
  v_prior sw_police.personnel_service_engagement%ROWTYPE;
  v_existing sw_police.personnel_service_engagement%ROWTYPE;
  v_event bigint;
BEGIN
  IF p_appointment_id IS NULL OR p_personnel_id IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 3 AND 120
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'invalid BP06 rehire request or missing authority/provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP06:REHIRE:'||p_personnel_id::text,0));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_from_tick<>v_tick THEN
    RAISE EXCEPTION 'BP06 rehire must begin at the current simulation tick';
  END IF;

  SELECT * INTO STRICT v_personnel FROM sw_police.personnel
    WHERE personnel_id=p_personnel_id FOR UPDATE;
  v_person_id:=v_personnel.person_id;
  SELECT * INTO STRICT v_person_state FROM sw_people.population_state
    WHERE person_id=v_person_id FOR UPDATE;
  IF v_person_state.life_status<>1 THEN
    RAISE EXCEPTION 'BP06 cannot rehire a deceased canonical person';
  END IF;

  SELECT * INTO v_existing FROM sw_police.personnel_service_engagement
    WHERE appointment_id=p_appointment_id;
  IF FOUND THEN
    IF ROW(v_existing.personnel_id,v_existing.appointment_type,v_existing.service_state,
           v_existing.effective_from_tick,v_existing.appointment_source,v_existing.source_ref)
       IS DISTINCT FROM
       ROW(p_personnel_id,'rehire','active',p_effective_from_tick,p_authority_ref,p_source_ref) THEN
      RAISE EXCEPTION 'BP06 rehire replay conflicts with the original appointment';
    END IF;
    RETURN p_appointment_id;
  END IF;

  SELECT * INTO v_prior FROM sw_police.personnel_service_engagement
    WHERE personnel_id=p_personnel_id AND is_primary
    ORDER BY effective_from_tick DESC,created_at DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR v_prior.service_state<>'separated'
     OR v_prior.effective_to_tick IS NULL
     OR v_prior.effective_to_tick>=p_effective_from_tick THEN
    RAISE EXCEPTION 'BP06 rehire requires a completed prior separation before the new appointment tick';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_police.personnel_service_engagement
    WHERE personnel_id=p_personnel_id AND is_primary
      AND service_state IN
        ('pending_start','probationary','active','leave','suspended',
         'secondment_out','secondment_in','notice')
  ) THEN
    RAISE EXCEPTION 'BP06 rehire cannot overlap another active primary service appointment';
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',v_person_id,p_source_ref,
    jsonb_build_object('operation','personnel_rehire','personnel_id',p_personnel_id,
      'prior_appointment_id',v_prior.appointment_id,'appointment_id',p_appointment_id,
      'authority_ref',p_authority_ref,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP06:REHIRE:'||p_appointment_id::text
    FROM sw_core.event_type WHERE event_code='PERSONNEL_SERVICE_CHANGED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP06 service-change event type is missing'; END IF;

  INSERT INTO sw_police.personnel_service_engagement(
    appointment_id,personnel_id,personnel_category,appointment_type,service_state,
    is_primary,effective_from_tick,effective_to_tick,appointment_event_id,
    appointment_source,source_ref
  ) VALUES(
    p_appointment_id,p_personnel_id,v_prior.personnel_category,'rehire','active',
    true,p_effective_from_tick,NULL,v_event,p_authority_ref,p_source_ref
  );

  INSERT INTO sw_police.personnel_service_event(
    event_id,personnel_id,appointment_id,event_kind,new_state,effective_tick,
    actor_ref,authority_ref,source_ref,reason
  ) VALUES(
    v_event,p_personnel_id,p_appointment_id,'appointed','active',v_tick,
    p_actor_ref,p_authority_ref,p_source_ref,p_reason
  );
  RETURN p_appointment_id;
END
$bp06_rehire$;

REVOKE ALL ON FUNCTION sw_police.rehire_personnel_service(
  uuid,uuid,bigint,text,text,text,text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.rehire_personnel_service(
  uuid,uuid,bigint,text,text,text,text
) TO sw_game_command;

COMMIT;
