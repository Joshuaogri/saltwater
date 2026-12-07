-- BP06 purpose-filtered, field-redacted personnel directory export with audit events.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PERSONNEL_DIRECTORY_EXPORTED','An authorised redacted personnel directory export was produced'),
 ('PERSONNEL_DIRECTORY_EXPORT_DENIED','A personnel directory export request was denied')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.export_personnel_directory_at_tick(
  p_session_id uuid,
  p_purpose text,
  p_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
)
RETURNS TABLE(
  export_event_id bigint,
  export_purpose text,
  effective_tick bigint,
  personnel_id uuid,
  service_number text,
  personnel_category text,
  service_standing text,
  service_state text,
  appointment_id uuid,
  appointment_type text
)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_runtime,sw_core,sw_player
AS $bp06_export$
DECLARE
  v_tick bigint;
  v_allow boolean;
  v_deny boolean;
  v_count bigint;
  v_event bigint;
  v_event_code text;
BEGIN
  IF p_purpose NOT IN ('operational_roster','personnel_management')
     OR p_tick IS NULL OR p_tick<0
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500 THEN
    RAISE EXCEPTION 'BP06 directory export requires a supported purpose and bounded provenance';
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_tick<>v_tick THEN RAISE EXCEPTION 'BP06 directory export must use the current simulation tick'; END IF;

  SELECT count(*) FILTER(WHERE g.effect='allow')>0,
         count(*) FILTER(WHERE g.effect='deny')>0
    INTO v_allow,v_deny
  FROM sw_auth.matching_permission_grants(
    p_session_id,'export_personnel_directory','personnel/directory',
    p_purpose,statement_timestamp()
  ) g;

  IF v_allow AND NOT v_deny THEN
    SELECT count(*) INTO v_count
    FROM sw_police.personnel p
    JOIN LATERAL (
      SELECT e.appointment_id,e.appointment_type,e.service_state,
             e.effective_from_tick,e.effective_to_tick
      FROM sw_police.personnel_service_engagement e
      WHERE e.personnel_id=p.personnel_id AND e.is_primary
        AND e.effective_from_tick<=p_tick
      ORDER BY e.effective_from_tick DESC,e.created_at DESC
      LIMIT 1
    ) e ON true
    WHERE NOT EXISTS(
      SELECT 1 FROM sw_player.identity_binding binding WHERE binding.person_id=p.person_id
    )
      AND (
        p_purpose='personnel_management'
        OR (p_purpose='operational_roster'
          AND e.service_state IN
            ('active','probationary','leave','suspended','secondment_out','secondment_in','notice')
          AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_tick))
      );
    v_event_code:='PERSONNEL_DIRECTORY_EXPORTED';
  ELSE
    v_count:=0;
    v_event_code:='PERSONNEL_DIRECTORY_EXPORT_DENIED';
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'personnel_directory',p_source_ref,
    jsonb_build_object(
      'purpose',p_purpose,
      'decision',CASE WHEN v_event_code='PERSONNEL_DIRECTORY_EXPORTED' THEN 'allow' ELSE 'deny' END,
      'record_count',v_count,
      'field_profile','minimal_service_directory_v1',
      'redacted_fields',jsonb_build_array(
        'canonical_name','date_of_birth','home_address','personal_contact',
        'complaint_details','conduct_details','medical_details'
      ),
      'actor_ref',p_actor_ref,'reason',p_reason
    ),
    'BP06:PERSONNEL_DIRECTORY_EXPORT:'||p_source_ref
  FROM sw_core.event_type WHERE event_code=v_event_code
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP06 directory export audit event type is missing'; END IF;

  IF v_event_code='PERSONNEL_DIRECTORY_EXPORT_DENIED' THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT v_event,p_purpose,p_tick,p.personnel_id,p.service_number,
         p.personnel_category,p.service_standing,e.service_state,
         e.appointment_id,e.appointment_type
  FROM sw_police.personnel p
  JOIN LATERAL (
    SELECT engagement.appointment_id,engagement.appointment_type,
           engagement.service_state,engagement.effective_from_tick,
           engagement.effective_to_tick
    FROM sw_police.personnel_service_engagement engagement
    WHERE engagement.personnel_id=p.personnel_id AND engagement.is_primary
      AND engagement.effective_from_tick<=p_tick
    ORDER BY engagement.effective_from_tick DESC,engagement.created_at DESC
    LIMIT 1
  ) e ON true
  WHERE NOT EXISTS(
    SELECT 1 FROM sw_player.identity_binding binding WHERE binding.person_id=p.person_id
  )
    AND (
      p_purpose='personnel_management'
      OR (p_purpose='operational_roster'
        AND e.service_state IN
          ('active','probationary','leave','suspended','secondment_out','secondment_in','notice')
        AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_tick))
    )
  ORDER BY p.service_number,p.personnel_id;
END
$bp06_export$;

REVOKE ALL ON FUNCTION sw_police.export_personnel_directory_at_tick(
  uuid,text,bigint,text,text,text
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.export_personnel_directory_at_tick(
  uuid,text,bigint,text,text,text
) TO sw_game_command;

COMMIT;
