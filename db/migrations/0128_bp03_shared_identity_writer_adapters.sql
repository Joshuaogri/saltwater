-- Saltwater migration 0128: move shared identity writers/readers to canonical BP03.
-- Retain the Personnel File and Academy approval gates; keep legacy compatibility until retirement.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_bp03.person') IS NULL
     OR to_regclass('sw_bp03.person_lifecycle') IS NULL
     OR to_regclass('sw_bp03.person_qualification') IS NULL
     OR to_regprocedure('sw_bp03.set_population_qualifications(integer,boolean,boolean,boolean,text,text,text)') IS NULL
     OR to_regclass('sw_names.name_reservation') IS NULL
     OR to_regprocedure('sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)') IS NULL
     OR to_regprocedure('sw_player.bind_accepted_identity(uuid,uuid)') IS NULL
     OR to_regprocedure('sw_police.link_recruit_application_to_intake(uuid,integer,text,uuid,text)') IS NULL
     OR to_regprocedure('sw_police.accept_recruit_intake(uuid,integer,text,text,uuid,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP03 shared identity adapters require canonical BP03, name registry, player identity and BP06 recruit contracts';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_names.reserve_name(p_entity_type text, p_entity_id bigint, p_name_form text, p_display_name text, p_source_ref text, p_actor_ref text, p_reason text, p_effective_tick bigint, p_generation_batch_id bigint DEFAULT NULL::bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_names', 'sw_geo', 'sw_people', 'sw_bp03', 'sw_core'
AS $function$
DECLARE
  v_key text;
  v_slot text := 'GLOBAL';
  v_id bigint;
  v_existing sw_names.name_reservation%ROWTYPE;
  v_entity_code text;
  v_person_exists boolean;
BEGIN
  IF p_entity_id IS NULL OR p_entity_id <= 0 OR p_effective_tick IS NULL OR p_effective_tick < 0
     OR p_source_ref IS NULL OR btrim(p_source_ref)=''
     OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_reason IS NULL OR btrim(p_reason)='' THEN
    RAISE EXCEPTION 'entity, provenance, actor, reason and effective tick are required';
  END IF;
  IF p_generation_batch_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM sw_names.generation_batch WHERE batch_id=p_generation_batch_id
  ) THEN
    RAISE EXCEPTION 'generation manifest reference does not exist';
  END IF;
  v_key := sw_names.normalize_name(p_display_name);
  p_entity_type := upper(p_entity_type);
  p_name_form := lower(p_name_form);

  -- Serialize canonical-name changes for one identity. Different names racing
  -- for the same person/place must not leave two active canonical assignments.
  IF p_entity_type='GEOGRAPHY' THEN
    PERFORM 1 FROM sw_geo.entity WHERE spatial_id=p_entity_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'geography identity does not exist'; END IF;
  ELSIF p_entity_type='PERSON' THEN
    v_person_exists := false;
    IF to_regclass('sw_bp03.person') IS NOT NULL THEN
      PERFORM 1 FROM sw_bp03.person WHERE person_id=p_entity_id FOR UPDATE;
      v_person_exists := FOUND;
    END IF;
    IF NOT v_person_exists AND to_regclass('sw_people.person') IS NOT NULL THEN
      PERFORM 1 FROM sw_people.person WHERE person_id=p_entity_id FOR UPDATE;
      v_person_exists := FOUND;
    END IF;
    IF NOT v_person_exists THEN RAISE EXCEPTION 'person identity does not exist'; END IF;
  END IF;

  IF v_key='saltwater' THEN
    IF p_entity_type <> 'GEOGRAPHY' OR p_name_form <> 'canonical' OR p_display_name <> 'Saltwater' THEN
      RAISE EXCEPTION 'Saltwater exception is limited to the exact canonical geographic roots';
    END IF;
    SELECT entity_code INTO v_entity_code FROM sw_geo.entity WHERE spatial_id=p_entity_id;
    IF v_entity_code='saltwater-state' THEN v_slot := 'SOVEREIGN_ROOT';
    ELSIF v_entity_code='saltwater-city' THEN v_slot := 'PLAYABLE_CITY';
    ELSE RAISE EXCEPTION 'Saltwater exception is limited to the approved root pair'; END IF;
  END IF;

  SELECT * INTO v_existing FROM sw_names.name_reservation
    WHERE normalized_key=v_key AND namespace_slot=v_slot;
  IF FOUND THEN
    IF v_existing.entity_type=p_entity_type AND v_existing.entity_id=p_entity_id
       AND v_existing.name_form=p_name_form THEN
      IF sw_names.latest_status(v_existing.reservation_id) <> 'active' THEN
        IF p_name_form='canonical' THEN
          INSERT INTO sw_names.name_event
            (reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
          SELECT r.reservation_id,'superseded',p_effective_tick,p_source_ref,p_actor_ref,
                 'another canonical name for this entity was restored'
          FROM sw_names.name_reservation r
          WHERE r.entity_type=p_entity_type AND r.entity_id=p_entity_id
            AND r.name_form='canonical' AND r.reservation_id<>v_existing.reservation_id
            AND sw_names.latest_status(r.reservation_id)='active';
        END IF;
        INSERT INTO sw_names.name_event
          (reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
        VALUES (v_existing.reservation_id,'reactivated',p_effective_tick,
          p_source_ref,p_actor_ref,'same entity restored its previously reserved name');
      END IF;
      RETURN v_existing.reservation_id;
    END IF;
    RAISE EXCEPTION 'name is already permanently reserved: %',p_display_name;
  END IF;

  IF p_name_form='canonical' THEN
    INSERT INTO sw_names.name_event
      (reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
    SELECT r.reservation_id,'superseded',p_effective_tick,p_source_ref,p_actor_ref,
           'entity received a new canonical name'
    FROM sw_names.name_reservation r
    WHERE r.entity_type=p_entity_type AND r.entity_id=p_entity_id
      AND r.name_form='canonical'
      AND sw_names.latest_status(r.reservation_id)='active';
  END IF;

  INSERT INTO sw_names.name_reservation
    (entity_type,entity_id,name_form,display_name,normalized_key,namespace_slot,
     source_ref,actor_ref,reason,generation_batch_id)
  VALUES
    (p_entity_type,p_entity_id,p_name_form,p_display_name,v_key,v_slot,
     p_source_ref,p_actor_ref,p_reason,p_generation_batch_id)
  RETURNING reservation_id INTO v_id;

  INSERT INTO sw_names.name_event
    (reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
  VALUES
    (v_id,'reserved',p_effective_tick,p_source_ref,p_actor_ref,p_reason),
    (v_id,'activated',p_effective_tick,p_source_ref,p_actor_ref,p_reason);
  RETURN v_id;
END
$function$
;

CREATE OR REPLACE FUNCTION sw_player.bind_accepted_identity(p_principal_id uuid, p_player_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  v_principal sw_auth.principal%ROWTYPE;
  v_person_id integer;
  v_existing sw_player.identity_binding%ROWTYPE;
  v_binding_count integer;
BEGIN
  IF p_principal_id IS NULL OR p_player_id IS NULL THEN
    RAISE EXCEPTION 'principal and player identifiers are required';
  END IF;

  SELECT * INTO v_principal
  FROM sw_auth.principal
  WHERE principal_id=p_principal_id
  FOR UPDATE;
  IF NOT FOUND OR v_principal.status <> 'active' OR v_principal.principal_kind <> 'player' THEN
    RAISE EXCEPTION 'principal must exist, be active and have player kind';
  END IF;

  PERFORM 1 FROM sw_player.profile WHERE player_id=p_player_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'player profile does not exist'; END IF;

  PERFORM 1
  FROM sw_police.career_episode c
  JOIN sw_police.recruit_intake i ON i.player_id=c.player_id AND i.status='accepted'
  JOIN sw_police.personnel p ON p.personnel_id=c.personnel_id
  JOIN sw_bp03.person person ON person.person_id=p.person_id
  JOIN sw_bp03.person_lifecycle life ON life.person_id=person.person_id
  JOIN sw_bp03.person_qualification qual ON qual.person_id=person.person_id
  WHERE c.player_id=p_player_id
    AND c.career_stage='recruit'
    AND c.career_status='active'
    AND p.service_standing='recruit'
    AND p.service_status='active'
    AND life.life_status=1
    AND (qual.usual_resident OR qual.physically_present OR qual.active_police_service)
  FOR SHARE OF c,i,p,person,life,qual;
  GET DIAGNOSTICS v_binding_count = ROW_COUNT;

  SELECT person.person_id INTO v_person_id
  FROM sw_police.career_episode c
  JOIN sw_police.recruit_intake i ON i.player_id=c.player_id AND i.status='accepted'
  JOIN sw_police.personnel p ON p.personnel_id=c.personnel_id
  JOIN sw_bp03.person person ON person.person_id=p.person_id
  JOIN sw_bp03.person_lifecycle life ON life.person_id=person.person_id
  JOIN sw_bp03.person_qualification qual ON qual.person_id=person.person_id
  WHERE c.player_id=p_player_id
    AND c.career_stage='recruit'
    AND c.career_status='active'
    AND p.service_standing='recruit'
    AND p.service_status='active'
    AND life.life_status=1
    AND (qual.usual_resident OR qual.physically_present OR qual.active_police_service)
  LIMIT 1;

  IF v_binding_count <> 1 OR v_person_id IS NULL THEN
    RAISE EXCEPTION 'exactly one accepted active recruit career with active personnel and living canonical person is required';
  END IF;

  IF v_principal.person_id IS NOT NULL AND v_principal.person_id <> v_person_id THEN
    RAISE EXCEPTION 'principal is already linked to a different canonical person';
  END IF;

  SELECT * INTO v_existing FROM sw_player.identity_binding
  WHERE principal_id=p_principal_id OR player_id=p_player_id OR person_id=v_person_id
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing.principal_id=p_principal_id
       AND v_existing.player_id=p_player_id
       AND v_existing.person_id=v_person_id THEN
      RAISE EXCEPTION 'identity binding already exists; use the explicit session lifecycle to issue another session';
    END IF;
    RAISE EXCEPTION 'principal, player or person is already bound to a different identity';
  END IF;

  INSERT INTO sw_player.identity_binding
    (principal_id,player_id,person_id,source_code)
  VALUES (p_principal_id,p_player_id,v_person_id,'accepted_recruit_career');

  UPDATE sw_auth.principal SET person_id=v_person_id, updated_at=now()
  WHERE principal_id=p_principal_id AND person_id IS NULL;

  RETURN v_person_id;
END
$function$
;

CREATE OR REPLACE FUNCTION sw_police.link_recruit_application_to_intake(
  p_player_id uuid,
  p_person_id integer,
  p_display_name text,
  p_personnel_file_record_id uuid,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, sw_police, sw_player, sw_core, sw_runtime, sw_bp03
AS $function$
DECLARE
  v_existing sw_police.recruit_intake%ROWTYPE;
  v_file sw_core.canonical_record%ROWTYPE;
  v_tick bigint;
  v_intake_id uuid := gen_random_uuid();
  v_event_type smallint;
  v_event_id bigint;
BEGIN
  IF p_player_id IS NULL OR p_person_id IS NULL OR p_person_id <= 0
     OR p_personnel_file_record_id IS NULL
     OR p_display_name IS NULL OR length(btrim(p_display_name)) NOT BETWEEN 1 AND 100
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 8 AND 128
     OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'valid player, person, display name, Personnel File and idempotency key are required';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_idempotency_key, 0));

  PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'applicant canonical person does not exist';
  END IF;

  IF EXISTS (SELECT 1 FROM sw_police.personnel WHERE person_id=p_person_id) THEN
    RAISE EXCEPTION 'person already has a police personnel appointment';
  END IF;

  SELECT * INTO STRICT v_file
  FROM sw_core.canonical_record
  WHERE record_id = p_personnel_file_record_id
    AND owner_domain = 'police_personnel'
    AND record_type = 'personnel.file'
    AND payload_json->>'file_type' = 'police_personnel'
    AND (payload_json->>'person_id')::integer = p_person_id
    AND references_json @> jsonb_build_array('person:' || p_person_id::text);

  SELECT * INTO v_existing
  FROM sw_police.recruit_intake
  WHERE request_idempotency_key = p_idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing.player_id <> p_player_id THEN
      RAISE EXCEPTION 'recruit application idempotency key belongs to another player';
    END IF;
    IF v_existing.personnel_file_record_id IS NOT NULL
       AND v_existing.personnel_file_record_id <> p_personnel_file_record_id THEN
      RAISE EXCEPTION 'recruit intake is already linked to a different Personnel File version';
    END IF;
    IF v_existing.personnel_file_record_id IS NULL THEN
      UPDATE sw_police.recruit_intake
      SET personnel_file_record_id = p_personnel_file_record_id
      WHERE intake_id = v_existing.intake_id;
    END IF;
    RETURN v_existing.intake_id;
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton = true;

  INSERT INTO sw_player.profile(player_id, display_name)
  VALUES (p_player_id, btrim(p_display_name))
  ON CONFLICT (player_id) DO NOTHING;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type
  WHERE event_code = 'RECRUIT_INTAKE_REQUESTED';

  INSERT INTO sw_core.simulation_event(
    event_type_id, occurred_at, world_tick, subject_kind, source_ref,
    attributes, idempotency_key
  ) VALUES (
    v_event_type, clock_timestamp(), v_tick, 'player', p_player_id::text,
    'bp06:personnel-file-application',
    jsonb_build_object(
      'intake_id', v_intake_id,
      'status', 'pending',
      'person_id', p_person_id,
      'personnel_file_record_id', p_personnel_file_record_id,
      'entry_channel', 'personnel_file_application'
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.recruit_intake(
    intake_id, player_id, status, requested_tick, request_event_id,
    request_idempotency_key, personnel_file_record_id
  ) VALUES (
    v_intake_id, p_player_id, 'pending', v_tick, v_event_id,
    p_idempotency_key, p_personnel_file_record_id
  );

  INSERT INTO sw_police.lifecycle_event(
    event_id, player_id, intake_id, event_kind, effective_tick,
    source_ref
  ) VALUES (
    v_event_id, p_player_id, v_intake_id, 'intake_requested', v_tick,
    'bp06:personnel-file-application:' || p_personnel_file_record_id::text
  );

  RETURN v_intake_id;
END
$function$;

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
LANGUAGE plpgsql
SET search_path = pg_catalog, sw_police, sw_auth, sw_core, sw_runtime, sw_bp03, sw_player
AS $$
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
  v_usual_resident boolean;
  v_physically_present boolean;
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

  PERFORM 1 FROM sw_bp03.person WHERE person_id=v_person_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'applicant canonical person does not exist';
  END IF;

  SELECT q.usual_resident,q.physically_present
    INTO v_usual_resident,v_physically_present
  FROM sw_bp03.person_lifecycle l
  JOIN sw_bp03.person_qualification q ON q.person_id=l.person_id
  WHERE l.person_id=v_person_id
    AND l.life_status=1
    AND (q.usual_resident OR q.physically_present OR q.active_police_service)
  FOR UPDATE OF l,q;
  IF NOT FOUND THEN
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

  -- Preserve the applicant's existing inclusion flags and add active police service.
  PERFORM sw_bp03.set_population_qualifications(
    v_person_id,v_usual_resident,v_physically_present,true,
    'BP03:RECRUIT-APPOINTMENT:'||p_intake_id::text,
    'principal:'||p_authorised_by_principal_id::text,
    'Police recruit appointment accepted'
  );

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

COMMENT ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)
 IS 'Shared name reservation with canonical BP03 person identity first and legacy compatibility fallback.';
COMMENT ON FUNCTION sw_player.bind_accepted_identity(uuid,uuid)
 IS 'Bind a player to the single accepted active recruit career using canonical BP03 lifecycle and population qualifications.';
COMMENT ON FUNCTION sw_police.link_recruit_application_to_intake(uuid,integer,text,uuid,text)
 IS 'Link a validated BP06 Personnel File application to the recruit intake using canonical BP03 person identity.';
COMMENT ON FUNCTION sw_police.accept_recruit_intake(uuid,integer,text,text,uuid,text,text,text)
 IS 'Authorised recruit appointment preserving latest Personnel File version, Academy Commandant acceptance, age eligibility and BP42 audit; reuses canonical BP03 identity and adds active police-service qualification.';

COMMIT;
