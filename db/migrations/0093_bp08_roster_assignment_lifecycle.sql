-- BP08 audited NPC roster assignment release and cancellation.
BEGIN;

ALTER TABLE sw_police.duty_roster_assignment
  ADD COLUMN closed_tick bigint,
  ADD COLUMN closed_by_personnel_id uuid REFERENCES sw_police.personnel(personnel_id),
  ADD COLUMN closure_reason text,
  ADD COLUMN closure_source_ref text UNIQUE,
  ADD COLUMN closure_idempotency_key text UNIQUE,
  ADD COLUMN closure_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id);

DO $drop_assignment_uniqueness$
DECLARE v_constraint_name text;
BEGIN
  -- PostgreSQL may suffix/truncate the generated UNIQUE constraint name when
  -- another object already owns that schema-wide index name. Match the exact
  -- column contract rather than assuming the generated identifier.
  SELECT conname INTO v_constraint_name
  FROM pg_constraint
  WHERE conrelid='sw_police.duty_roster_assignment'::regclass
    AND contype='u'
    AND regexp_replace(pg_get_constraintdef(oid),'\s+',' ','g')
      = 'UNIQUE (shift_instance_id, coverage_slot_id, personnel_id)';
  IF v_constraint_name IS NOT NULL THEN
    EXECUTE format(
      'ALTER TABLE sw_police.duty_roster_assignment DROP CONSTRAINT %I',
      v_constraint_name
    );
  END IF;
END;
$drop_assignment_uniqueness$;

CREATE UNIQUE INDEX duty_roster_assignment_active_unique_idx
  ON sw_police.duty_roster_assignment(shift_instance_id,coverage_slot_id,personnel_id)
  WHERE assignment_state='assigned';

CREATE FUNCTION sw_police.close_npc_roster_assignment(
  p_roster_assignment_id uuid,
  p_action text,
  p_actor_personnel_id uuid,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core
AS $bp08_roster_assignment_close$
DECLARE
  v_tick bigint;
  v_assignment sw_police.duty_roster_assignment%ROWTYPE;
  v_shift sw_police.duty_shift_instance%ROWTYPE;
  v_actor sw_police.personnel%ROWTYPE;
  v_actor_person_id integer;
  v_existing sw_police.duty_roster_assignment%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_authority_ok boolean;
  v_expected_state text;
BEGIN
  IF p_roster_assignment_id IS NULL OR p_actor_personnel_id IS NULL
     OR p_action NOT IN ('release','cancel')
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'BP08 assignment closure requires action, NPC command actor and complete provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ROSTER:CLOSE:IDEMPOTENCY:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_police.duty_roster_assignment
  WHERE closure_idempotency_key=p_idempotency_key;
  IF FOUND THEN
    v_expected_state := CASE WHEN p_action='release' THEN 'released' ELSE 'cancelled' END;
    IF v_existing.roster_assignment_id<>p_roster_assignment_id
       OR v_existing.assignment_state<>v_expected_state
       OR v_existing.closed_by_personnel_id<>p_actor_personnel_id
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.closure_reason<>p_reason
       OR v_existing.closure_source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP08 assignment closure idempotency key conflicts with another request';
    END IF;
    RETURN v_existing.roster_assignment_id;
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;

  SELECT * INTO STRICT v_assignment
  FROM sw_police.duty_roster_assignment
  WHERE roster_assignment_id=p_roster_assignment_id FOR UPDATE;
  IF v_assignment.assignment_state<>'assigned' THEN
    RAISE EXCEPTION 'only an active assigned roster record can be released or cancelled';
  END IF;

  SELECT * INTO STRICT v_shift
  FROM sw_police.duty_shift_instance
  WHERE shift_instance_id=v_assignment.shift_instance_id FOR SHARE;

  IF p_action='cancel' AND v_tick>=v_shift.start_tick THEN
    RAISE EXCEPTION 'future assignment cancellation is only permitted before the shift starts; use release after commencement';
  END IF;

  SELECT * INTO v_actor FROM sw_police.personnel
  WHERE personnel_id=p_actor_personnel_id FOR SHARE;
  IF NOT FOUND OR v_actor.service_status<>'active' THEN
    RAISE EXCEPTION 'assignment closure actor must be active NPC command personnel';
  END IF;
  v_actor_person_id:=v_actor.person_id;
  IF EXISTS(SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=v_actor_person_id)
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.career_episode ce
       WHERE ce.personnel_id=p_actor_personnel_id AND ce.player_id IS NULL
         AND ce.career_status='active'
     ) THEN
    RAISE EXCEPTION 'player-bound or non-NPC identities cannot close NPC roster assignments';
  END IF;

  SELECT EXISTS(
    SELECT 1 FROM sw_police.unit_command_roles_at_tick(v_tick) command_role
    WHERE command_role.unit_id=v_shift.unit_id
      AND (
        (command_role.substantive_holder_personnel_id=p_actor_personnel_id
          AND command_role.substantive_position_appointment_id::text=p_authority_ref)
        OR
        (command_role.acting_command_holder_personnel_id=p_actor_personnel_id
          AND command_role.acting_command_authority_ref=p_authority_ref)
      )
  ) INTO v_authority_ok;
  IF NOT v_authority_ok THEN
    RAISE EXCEPTION 'assignment closure actor lacks matching effective unit command authority';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code=CASE WHEN p_action='release'
    THEN 'POLICE_ROSTER_NPC_ASSIGNMENT_RELEASED'
    ELSE 'POLICE_ROSTER_NPC_ASSIGNMENT_CANCELLED' END;
  IF v_event_type IS NULL THEN
    INSERT INTO sw_core.event_type(event_code,description)
    VALUES (
      CASE WHEN p_action='release' THEN 'POLICE_ROSTER_NPC_ASSIGNMENT_RELEASED'
           ELSE 'POLICE_ROSTER_NPC_ASSIGNMENT_CANCELLED' END,
      CASE WHEN p_action='release' THEN 'BP08 NPC roster assignment released'
           ELSE 'BP08 future NPC roster assignment cancelled' END
    ) RETURNING event_type_id INTO v_event_type;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_tick,'person',v_actor_person_id,p_source_ref,
    jsonb_build_object(
      'operation','bp08_npc_roster_assignment_'||p_action,
      'roster_assignment_id',p_roster_assignment_id,
      'personnel_id',v_assignment.personnel_id,
      'shift_instance_id',v_assignment.shift_instance_id,
      'coverage_slot_id',v_assignment.coverage_slot_id,
      'actor_personnel_id',p_actor_personnel_id,
      'authority_ref',p_authority_ref,
      'reason',p_reason,
      'player_controlled',false
    ),
    'BP08:ROSTER:CLOSE:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  UPDATE sw_police.duty_roster_assignment
  SET assignment_state=CASE WHEN p_action='release' THEN 'released' ELSE 'cancelled' END,
      closed_tick=v_tick,closed_by_personnel_id=p_actor_personnel_id,
      closure_reason=p_reason,closure_source_ref=p_source_ref,
      closure_idempotency_key=p_idempotency_key,closure_event_id=v_event_id
  WHERE roster_assignment_id=p_roster_assignment_id;

  RETURN p_roster_assignment_id;
END
$bp08_roster_assignment_close$;

REVOKE ALL ON FUNCTION sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text) IS
  'Audited NPC roster assignment lifecycle. Future assignments may be cancelled before shift start; assignments may be released after commencement. Requires active NPC unit command authority, running player-present simulation and complete provenance. Preserves assignment history and frees active slot/person overlap.';

COMMIT;
