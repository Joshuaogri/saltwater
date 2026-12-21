-- BP07 controlled voluntary retirement, bound to BP42 session permission and BP30 decision.
-- No mandatory age/date policy is introduced; BP37 calendar remains a separate prerequisite.
BEGIN;
CREATE FUNCTION sw_police.retire_personnel_authorized(
  p_session_id uuid,p_personnel_id uuid,p_governance_decision_id text,p_source_ref text,p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_governance
AS $retirement$
DECLARE
  v_career sw_police.career_episode%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_existing sw_police.career_event%ROWTYPE;
  v_principal_id uuid;
  v_principal_kind text;
  v_allow_count integer;
  v_deny_count integer;
  v_actor_ref text;
  v_service_event_id bigint;
  v_career_event_id bigint;
  v_tick bigint;
  v_tick_after bigint;
BEGIN
  IF p_session_id IS NULL OR p_personnel_id IS NULL
     OR p_governance_decision_id IS NULL OR length(btrim(p_governance_decision_id)) NOT BETWEEN 1 AND 200
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 150
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'verified session, personnel, governance decision and bounded provenance are required';
  END IF;
  IF NOT has_schema_privilege('sw_police_career_owner','sw_auth','USAGE')
     OR NOT has_function_privilege('sw_police_career_owner','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE') THEN
    RAISE EXCEPTION 'BP42 owner must grant career_owner schema USAGE and EXECUTE on the decision-scoped permission reader';
  END IF;
  IF NOT has_schema_privilege('sw_police_career_owner','sw_governance','USAGE')
     OR NOT has_function_privilege('sw_police_career_owner','sw_governance.decision_authorises(text,text,text,text,text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP30 owner must grant career_owner schema USAGE and EXECUTE on the authority decision reader';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:retirement:'||p_source_ref,0));
  SELECT * INTO v_existing FROM sw_police.career_event WHERE source_ref=p_source_ref||':career';
  IF FOUND THEN
    IF v_existing.event_kind<>'retirement_recorded'
       OR v_existing.personnel_id<>p_personnel_id
       OR v_existing.authority_ref<>p_governance_decision_id
       OR v_existing.reason<>p_reason
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.career_episode c
         WHERE c.career_episode_id=v_existing.career_episode_id
           AND c.personnel_id=p_personnel_id
           AND c.career_state='retired' AND c.career_status='ended'
           AND c.effective_to_tick=v_existing.effective_tick
       )
       OR NOT EXISTS (
         SELECT 1 FROM sw_police.personnel_service_engagement e
         WHERE e.personnel_id=p_personnel_id AND e.is_primary
           AND e.service_state='retired'
           AND e.effective_to_tick=v_existing.effective_tick
       ) THEN
      RAISE EXCEPTION 'retirement source reference is already bound to different or incomplete facts';
    END IF;
    RETURN v_existing.career_event_id;
  END IF;

  SELECT * INTO STRICT v_career FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id FOR UPDATE;
  IF v_career.career_status<>'active'
     OR v_career.career_state NOT IN ('active','on_leave','suspended')
     OR v_career.effective_to_tick IS NOT NULL THEN
    RAISE EXCEPTION 'retirement requires an open active career episode';
  END IF;

  SELECT * INTO v_engagement
  FROM sw_police.personnel_service_engagement
  WHERE personnel_id=p_personnel_id AND is_primary
    AND service_state IN ('probationary','active','leave','suspended','secondment_out','secondment_in','notice')
    AND effective_to_tick IS NULL
  ORDER BY effective_from_tick DESC,appointment_id
  LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'retirement requires a current primary service engagement';
  END IF;

  SELECT max(current_tick) INTO v_tick FROM sw_police.personnel_service_current;
  IF v_tick IS NULL OR v_career.effective_from_tick>v_tick
     OR v_engagement.effective_from_tick>v_tick THEN
    RAISE EXCEPTION 'retirement requires a current service tick on or after career and engagement start';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.career_rank_assignment
    WHERE career_episode_id=v_career.career_episode_id AND effective_to_tick IS NULL
      AND effective_from_tick>v_tick
  ) OR EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE career_episode_id=v_career.career_episode_id AND effective_to_tick IS NULL
      AND effective_from_tick>v_tick
  ) THEN
    RAISE EXCEPTION 'future-dated rank or post assignment prevents immediate retirement';
  END IF;

  SELECT count(*) FILTER (WHERE effect='allow' AND role_code='career_retirement_authorizer'),
         count(*) FILTER (WHERE effect='deny')
    INTO v_allow_count,v_deny_count
  FROM sw_auth.matching_permission_grants(
    p_session_id,'career.retire','personnel:'||p_personnel_id::text,
    'career_retirement',clock_timestamp()
  );
  IF v_allow_count<>1 OR v_deny_count<>0 THEN
    RAISE EXCEPTION 'BP42 permission denied: exactly one career_retirement_authorizer allow and no deny are required';
  END IF;
  SELECT principal_id,principal_kind INTO v_principal_id,v_principal_kind
  FROM sw_auth.matching_permission_grants(
    p_session_id,'career.retire','personnel:'||p_personnel_id::text,
    'career_retirement',clock_timestamp()
  )
  WHERE effect='allow' AND role_code='career_retirement_authorizer'
  ORDER BY grant_id LIMIT 1;
  IF v_principal_id IS NULL OR v_principal_kind<>'player' THEN
    RAISE EXCEPTION 'BP42 retirement permission must be bound to an active player principal';
  END IF;
  v_actor_ref:=v_principal_id::text;

  -- BP06 enforces running/player-present/post-bootstrap state and serializes the tick.
  -- Any later BP30 failure rolls this service transition back in the same transaction.
  SELECT sw_police.transition_personnel_service_engagement(
    v_engagement.appointment_id,'retired',p_source_ref||':service',
    v_actor_ref,p_governance_decision_id,p_reason
  ) INTO v_service_event_id;

  SELECT max(current_tick) INTO v_tick_after FROM sw_police.personnel_service_current;
  IF v_tick_after IS NULL THEN
    RAISE EXCEPTION 'retirement cannot remove the final current-service record';
  END IF;
  IF v_tick_after<>v_tick THEN
    RAISE EXCEPTION 'world tick changed during retirement; retry at the new current tick';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_governance_decision_id,v_actor_ref,'career.retire','personnel',p_personnel_id::text,v_tick
  ) THEN
    RAISE EXCEPTION 'BP30 governance decision does not authorize this actor, retirement action, personnel scope or tick';
  END IF;

  UPDATE sw_police.career_rank_assignment SET effective_to_tick=v_tick
  WHERE career_episode_id=v_career.career_episode_id AND effective_to_tick IS NULL;
  UPDATE sw_police.career_post_appointment SET effective_to_tick=v_tick
  WHERE career_episode_id=v_career.career_episode_id AND effective_to_tick IS NULL;
  UPDATE sw_police.career_episode
  SET career_state='retired',career_status='ended',effective_to_tick=v_tick
  WHERE career_episode_id=v_career.career_episode_id
    AND career_status='active' AND effective_to_tick IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'career episode changed during retirement; transaction rolled back';
  END IF;

  INSERT INTO sw_police.career_event(
    career_episode_id,career_id,personnel_id,event_kind,effective_tick,event_id,
    resulting_stage,resulting_status,source_ref,actor_ref,authority_ref,reason
  ) VALUES (
    v_career.career_episode_id,v_career.career_id,p_personnel_id,'retirement_recorded',
    v_tick,NULL,v_career.career_stage,'ended',p_source_ref||':career',
    v_actor_ref,p_governance_decision_id,p_reason
  ) RETURNING career_event_id INTO v_career_event_id;
  RETURN v_career_event_id;
END
$retirement$;
REVOKE ALL ON FUNCTION sw_police.retire_personnel_authorized(uuid,uuid,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.retire_personnel_authorized(uuid,uuid,text,text,text) TO sw_game_command;
COMMIT;
