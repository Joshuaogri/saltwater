-- Saltwater migration 0110: require the final Academy Commandant decision at appointment.
-- Resolve the latest append-only Personnel File version from the BP06 intake link.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.accept_recruit_intake(
  p_intake_id uuid,
  p_supervisor_person_id integer,
  p_appointment_source text,
  p_idempotency_key text,
  p_authorised_by_principal_id uuid,
  p_given_name text DEFAULT NULL,
  p_middle_name text DEFAULT NULL,
  p_family_name text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql AS $$
DECLARE
  v_intake sw_police.recruit_intake%ROWTYPE;
  v_file sw_core.canonical_record%ROWTYPE;
  v_tick bigint;
  v_person_id integer;
  v_application_id text;
  v_personnel_id uuid := gen_random_uuid();
  v_career_id uuid := gen_random_uuid();
  v_appointment_event bigint;
  v_intake_event bigint;
  v_career_event bigint;
  v_personnel_number text;
  v_event_type smallint;
  v_episode smallint;
  v_actor_ok boolean;
BEGIN
  IF p_intake_id IS NULL OR p_supervisor_person_id IS NULL OR p_authorised_by_principal_id IS NULL
     OR p_appointment_source IS NULL OR length(btrim(p_appointment_source)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) < 8 THEN
    RAISE EXCEPTION 'intake, authorised supervisor, appointment source and idempotency key are required';
  END IF;

  SELECT * INTO v_intake FROM sw_police.recruit_intake
    WHERE intake_id=p_intake_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'recruit intake does not exist'; END IF;

  SELECT EXISTS (
    SELECT 1
    FROM sw_auth.principal p
    WHERE p.principal_id=p_authorised_by_principal_id
      AND p.status='active'
      AND (
        (
          p.principal_kind IN ('administrator','officer')
          AND EXISTS (
            SELECT 1 FROM sw_auth.principal_role r
            WHERE r.principal_id=p.principal_id
              AND r.role_code='recruitment_approver'
              AND r.revoked_at IS NULL
          )
        )
        OR (
          p.principal_id='2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731'::uuid
          AND p.principal_kind='service'
        )
      )
  ) INTO v_actor_ok;
  IF NOT v_actor_ok THEN
    RAISE EXCEPTION 'appointment requires an active recruitment approver or the audited BP42 NPC Director';
  END IF;

  IF v_intake.status='accepted' THEN
    SELECT career_id INTO STRICT v_career_id
      FROM sw_police.career_episode
      WHERE player_id=v_intake.player_id AND career_status IN ('active','suspended');
    RETURN v_career_id;
  END IF;
  IF v_intake.status <> 'pending' THEN RAISE EXCEPTION 'only pending intake can be accepted'; END IF;

  SELECT world_tick INTO v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present=true FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'appointment requires active play and a present player'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.personnel p
    JOIN sw_police.recruit_supervisor_authorisation a ON a.person_id=p.person_id
    WHERE p.person_id=p_supervisor_person_id AND p.service_status='active'
      AND p.service_standing='established'
  ) THEN
    RAISE EXCEPTION 'supervisor must be active established personnel with explicit recruit-supervision authorisation';
  END IF;

  -- The applicant already has a canonical person identity. Reuse it; do not
  -- create a second person or increment the population counter on appointment.
  IF v_intake.personnel_file_record_id IS NULL THEN
    RAISE EXCEPTION 'recruit intake is not linked to a Personnel File application';
  END IF;

  WITH RECURSIVE personnel_file_history AS (
    SELECT * FROM sw_core.canonical_record
    WHERE record_id=v_intake.personnel_file_record_id
    UNION ALL
    SELECT child.*
    FROM sw_core.canonical_record child
    JOIN personnel_file_history parent
      ON child.supersedes_record_id=parent.record_id
  )
  SELECT * INTO STRICT v_file
  FROM personnel_file_history
  WHERE owner_domain='police_personnel'
    AND record_type='personnel.file'
    AND payload_json->>'file_type'='police_personnel'
    AND payload_json->>'status'='applicant'
  ORDER BY version DESC
  LIMIT 1;

  SELECT application->>'academy_application_id'
  INTO v_application_id
  FROM jsonb_array_elements(v_file.payload_json->'applications') application
  WHERE application->>'decision_status'='pending'
    AND application->>'academy_workflow_status'='accepted'
    AND application->'academy_head_decision'->>'outcome'='accept'
    AND application->>'academy_head_npc_ref'='npc:academy:academy-commandant'
    AND application->>'academy_head_recorded_at' IS NOT NULL
    AND (application->>'age_at_application')::integer BETWEEN 0 AND 35
    AND (application->>'recruitment_year')::integer
        = (v_file.payload_json->>'latest_application_year')::integer
  LIMIT 1;
  IF v_application_id IS NULL THEN
    RAISE EXCEPTION 'Personnel File has no pending application with final Academy Commandant approval for its latest recruitment year';
  END IF;

  IF p_authorised_by_principal_id='2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731'::uuid
     AND NOT EXISTS (
       SELECT 1 FROM sw_auth.audit a
       WHERE a.principal_id=p_authorised_by_principal_id
         AND a.action='academy.recruit.appoint'
         AND a.resource='academy-application:'||v_application_id||'/appointment:'||p_idempotency_key
         AND a.purpose='academy_appointment'
         AND a.allowed=true
     ) THEN
    RAISE EXCEPTION 'BP42 Director appointment audit is missing or does not match this application and idempotency key';
  END IF;

  v_person_id := (v_file.payload_json->>'person_id')::integer;
  IF v_person_id IS NULL
     OR NOT (v_file.references_json @> jsonb_build_array('person:'||v_person_id::text)) THEN
    RAISE EXCEPTION 'Personnel File does not identify its canonical person';
  END IF;

  PERFORM 1 FROM sw_people.person WHERE person_id=v_person_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'applicant canonical person does not exist';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_people.population_state
    WHERE person_id=v_person_id AND life_status=1 AND scope_status=1
  ) THEN
    RAISE EXCEPTION 'applicant must already be an included living Saltwater person';
  END IF;

  IF EXISTS (SELECT 1 FROM sw_police.personnel WHERE person_id=v_person_id) THEN
    RAISE EXCEPTION 'applicant already has a police personnel appointment';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_player.identity_binding
    WHERE person_id=v_person_id AND player_id<>v_intake.player_id
  ) THEN
    RAISE EXCEPTION 'applicant person is already bound to another player';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED';
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES (v_event_type,clock_timestamp(),v_tick,'person',v_person_id,p_appointment_source,
          jsonb_build_object('standing','recruit','supervisor_person_id',p_supervisor_person_id,
            'authorised_by_principal_id',p_authorised_by_principal_id),p_idempotency_key||':appointment')
  RETURNING event_id INTO v_appointment_event;

  v_personnel_number := 'SWP-'||lpad(nextval('sw_police.service_number_seq')::text,8,'0');
  INSERT INTO sw_police.personnel(personnel_id,person_id,service_number,service_standing,service_status,
    supervisor_person_id,appointment_tick,appointment_source,appointment_event_id)
  VALUES (v_personnel_id,v_person_id,v_personnel_number,'recruit','active',
    p_supervisor_person_id,v_tick,p_appointment_source,v_appointment_event);

  SELECT COALESCE(max(episode_no),0)+1 INTO v_episode
    FROM sw_police.career_episode WHERE player_id=v_intake.player_id;
  IF v_episode > 32767 THEN RAISE EXCEPTION 'career episode limit reached'; END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
  VALUES (v_event_type,clock_timestamp(),v_tick,'player',v_intake.player_id::text,
          jsonb_build_object('person_id',v_person_id,'personnel_id',v_personnel_id,'career_id',v_career_id,'stage','recruit'),
          p_idempotency_key||':career')
  RETURNING event_id INTO v_career_event;

  INSERT INTO sw_police.career_episode(career_id,player_id,personnel_id,episode_no,career_stage,career_status,started_tick,start_event_id)
  VALUES (v_career_id,v_intake.player_id,v_personnel_id,v_episode,'recruit','active',v_tick,v_career_event);

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type WHERE event_code='RECRUIT_INTAKE_ACCEPTED';
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
  VALUES (v_event_type,clock_timestamp(),v_tick,'player',v_intake.player_id::text,
          jsonb_build_object('intake_id',p_intake_id,'career_id',v_career_id),p_idempotency_key||':intake')
  RETURNING event_id INTO v_intake_event;

  UPDATE sw_police.recruit_intake SET status='accepted',outcome_event_id=v_intake_event,
    outcome_source=p_appointment_source,outcome_actor_principal_id=p_authorised_by_principal_id,
    outcome_tick=v_tick WHERE intake_id=p_intake_id;
  INSERT INTO sw_police.lifecycle_event(event_id,player_id,intake_id,personnel_id,career_id,event_kind,effective_tick,source_ref)
  VALUES (v_intake_event,v_intake.player_id,p_intake_id,v_personnel_id,v_career_id,'intake_accepted',v_tick,p_appointment_source),
         (v_appointment_event,v_intake.player_id,p_intake_id,v_personnel_id,v_career_id,'personnel_appointed',v_tick,p_appointment_source);
  INSERT INTO sw_police.lifecycle_event(event_id,player_id,intake_id,personnel_id,career_id,event_kind,effective_tick,source_ref)
  VALUES (v_career_event,v_intake.player_id,p_intake_id,v_personnel_id,v_career_id,'career_opened',v_tick,p_appointment_source);

  RETURN v_career_id;
END
$$;

COMMENT ON FUNCTION sw_police.accept_recruit_intake(
  uuid,integer,text,text,uuid,text,text,text
) IS
  'Authorised recruit appointment. Requires a linked BP06 Personnel File, final Academy Commandant approval, age eligibility and a matching BP42 Director audit when the credential-free Director principal acts; resolves the latest append-only file version and reuses its existing canonical person.';

COMMIT;
