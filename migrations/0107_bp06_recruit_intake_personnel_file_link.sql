-- Saltwater migration 0107: connect BP06 applicant files to the existing recruit lifecycle.
-- The Personnel File remains the application system of record; this adds only a durable link.
BEGIN;

ALTER TABLE sw_police.recruit_intake
  ADD COLUMN personnel_file_record_id uuid
  REFERENCES sw_core.canonical_record(record_id);

CREATE UNIQUE INDEX recruit_intake_personnel_file_record_uidx
  ON sw_police.recruit_intake(personnel_file_record_id)
  WHERE personnel_file_record_id IS NOT NULL;

CREATE FUNCTION sw_police.link_recruit_application_to_intake(
  p_player_id uuid,
  p_person_id integer,
  p_display_name text,
  p_personnel_file_record_id uuid,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, sw_police, sw_player, sw_core, sw_runtime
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

  PERFORM 1 FROM sw_people.person WHERE person_id=p_person_id;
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

REVOKE ALL ON FUNCTION sw_police.link_recruit_application_to_intake(uuid,integer,text,uuid,text)
  FROM PUBLIC, sw_game_readonly, sw_game_command;
COMMENT ON FUNCTION sw_police.link_recruit_application_to_intake(uuid,integer,text,uuid,text) IS
  'Creates or idempotently retrieves the existing recruit intake linked to a validated BP06 Personnel File application. Does not appoint the applicant.';

COMMIT;
