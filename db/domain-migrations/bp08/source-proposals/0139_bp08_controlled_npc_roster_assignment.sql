-- BP08 controlled NPC roster assignment. No player assignment or invented personnel.
-- Requires consolidated full-shift eligibility and an effective NPC unit command authority.
BEGIN;

CREATE TABLE sw_police.duty_roster_assignment (
  roster_assignment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  roster_plan_id uuid NOT NULL REFERENCES sw_police.duty_roster_plan(roster_plan_id),
  shift_instance_id uuid NOT NULL REFERENCES sw_police.duty_shift_instance(shift_instance_id),
  coverage_slot_id uuid NOT NULL REFERENCES sw_police.duty_roster_coverage_slot(coverage_slot_id),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint NOT NULL CHECK(effective_to_tick>effective_from_tick),
  assignment_state text NOT NULL DEFAULT 'assigned'
    CHECK(assignment_state IN ('assigned','released','cancelled')),
  actor_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 180),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(shift_instance_id,coverage_slot_id,personnel_id)
);

CREATE INDEX duty_roster_assignment_person_interval_idx
  ON sw_police.duty_roster_assignment(personnel_id,effective_from_tick,effective_to_tick)
  WHERE assignment_state='assigned';
CREATE INDEX duty_roster_assignment_slot_state_idx
  ON sw_police.duty_roster_assignment(coverage_slot_id,assignment_state);

CREATE FUNCTION sw_police.assign_npc_to_roster_slot(
  p_shift_instance_id uuid,
  p_coverage_slot_id uuid,
  p_personnel_id uuid,
  p_actor_personnel_id uuid,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp08_roster_assignment$
DECLARE
  v_tick bigint;
  v_shift sw_police.duty_shift_instance%ROWTYPE;
  v_plan sw_police.duty_roster_plan%ROWTYPE;
  v_slot sw_police.duty_roster_coverage_slot%ROWTYPE;
  v_actor sw_police.personnel%ROWTYPE;
  v_actor_person_id integer;
  v_person sw_police.personnel%ROWTYPE;
  v_person_id integer;
  v_existing sw_police.duty_roster_assignment%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_assignment_id uuid;
  v_authority_ok boolean;
  v_eligibility text;
  v_assigned_count integer;
BEGIN
  IF p_shift_instance_id IS NULL OR p_coverage_slot_id IS NULL OR p_personnel_id IS NULL
     OR p_actor_personnel_id IS NULL
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'BP08 roster assignment requires NPC, shift, slot, command actor and complete provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ROSTER:IDEMPOTENCY:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_police.duty_roster_assignment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.shift_instance_id<>p_shift_instance_id
       OR v_existing.coverage_slot_id<>p_coverage_slot_id
       OR v_existing.personnel_id<>p_personnel_id
       OR v_existing.actor_personnel_id<>p_actor_personnel_id
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP08 roster assignment idempotency key conflicts with a different request';
    END IF;
    RETURN v_existing.roster_assignment_id;
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;

  SELECT * INTO STRICT v_shift
  FROM sw_police.duty_shift_instance
  WHERE shift_instance_id=p_shift_instance_id
  FOR UPDATE;
  SELECT * INTO STRICT v_plan
  FROM sw_police.duty_roster_plan
  WHERE roster_plan_id=v_shift.roster_plan_id
  FOR SHARE;
  SELECT * INTO STRICT v_slot
  FROM sw_police.duty_roster_coverage_slot
  WHERE coverage_slot_id=p_coverage_slot_id
    AND shift_instance_id=p_shift_instance_id
  FOR UPDATE;

  IF v_shift.shift_state<>'planned' OR v_shift.end_tick<=v_tick
     OR v_plan.lifecycle_state NOT IN ('authorised','published')
     OR v_plan.effective_from_tick>v_shift.start_tick
     OR (v_plan.effective_to_tick IS NOT NULL AND v_plan.effective_to_tick<v_shift.end_tick) THEN
    RAISE EXCEPTION 'roster assignment requires an authorised active plan and upcoming or active planned shift';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ROSTER:PERSON:'||p_personnel_id::text,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ROSTER:SLOT:'||p_coverage_slot_id::text,0));

  SELECT * INTO v_person FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id FOR UPDATE;
  IF NOT FOUND OR v_person.service_status<>'active' THEN
    RAISE EXCEPTION 'roster assignment requires active BP06 personnel';
  END IF;
  v_person_id:=v_person.person_id;
  IF EXISTS(SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=v_person_id)
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.career_episode ce
       WHERE ce.personnel_id=p_personnel_id AND ce.player_id IS NULL
         AND ce.career_status='active'
     ) THEN
    RAISE EXCEPTION 'roster assignment is restricted to active NPC career holders';
  END IF;

  SELECT * INTO v_actor FROM sw_police.personnel
  WHERE personnel_id=p_actor_personnel_id FOR SHARE;
  IF NOT FOUND OR v_actor.service_status<>'active' THEN
    RAISE EXCEPTION 'roster assignment actor must be active NPC command personnel';
  END IF;
  v_actor_person_id:=v_actor.person_id;
  IF EXISTS(SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=v_actor_person_id)
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.career_episode ce
       WHERE ce.personnel_id=p_actor_personnel_id AND ce.player_id IS NULL
         AND ce.career_status='active'
     ) THEN
    RAISE EXCEPTION 'player-bound or non-NPC identities cannot author NPC roster assignments';
  END IF;

  SELECT EXISTS(
    SELECT 1
    FROM sw_police.unit_command_roles_at_tick(v_tick) command_role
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
    RAISE EXCEPTION 'roster assignment actor lacks matching effective unit command authority';
  END IF;

  SELECT e.eligibility_state INTO v_eligibility
  FROM sw_police.roster_slot_eligibility_at_tick(v_tick) e
  WHERE e.shift_instance_id=p_shift_instance_id
    AND e.coverage_slot_id=p_coverage_slot_id
    AND e.personnel_id=p_personnel_id;
  IF v_eligibility IS DISTINCT FROM 'eligible_for_controlled_assignment_only' THEN
    RAISE EXCEPTION 'NPC does not pass consolidated BP08/BP33 roster eligibility for this shift';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_police.duty_roster_assignment a
    WHERE a.personnel_id=p_personnel_id
      AND a.assignment_state='assigned'
      AND a.effective_from_tick<v_shift.end_tick
      AND a.effective_to_tick>v_shift.start_tick
  ) THEN
    RAISE EXCEPTION 'NPC already has an overlapping assigned duty interval';
  END IF;

  SELECT count(*) INTO v_assigned_count
  FROM sw_police.duty_roster_assignment a
  WHERE a.coverage_slot_id=p_coverage_slot_id
    AND a.assignment_state='assigned';
  IF v_assigned_count>=v_slot.required_count THEN
    RAISE EXCEPTION 'roster coverage slot is already fully assigned';
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code='POLICE_ROSTER_NPC_ASSIGNED';
  IF v_event_type IS NULL THEN
    INSERT INTO sw_core.event_type(event_code,description)
    VALUES ('POLICE_ROSTER_NPC_ASSIGNED','BP08 NPC assigned to an authorised roster coverage slot')
    RETURNING event_type_id INTO v_event_type;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_tick,'person',v_person_id,p_source_ref,
    jsonb_build_object(
      'operation','bp08_npc_roster_assignment',
      'roster_plan_id',v_plan.roster_plan_id,
      'shift_instance_id',p_shift_instance_id,
      'coverage_slot_id',p_coverage_slot_id,
      'personnel_id',p_personnel_id,
      'unit_id',v_shift.unit_id,
      'effective_from_tick',v_shift.start_tick,
      'effective_to_tick',v_shift.end_tick,
      'actor_personnel_id',p_actor_personnel_id,
      'authority_ref',p_authority_ref,
      'reason',p_reason,
      'player_controlled',false
    ),
    'BP08:ROSTER:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_assignment_id:=gen_random_uuid();
  INSERT INTO sw_police.duty_roster_assignment(
    roster_assignment_id,roster_plan_id,shift_instance_id,coverage_slot_id,
    personnel_id,effective_from_tick,effective_to_tick,assignment_state,
    actor_personnel_id,authority_ref,reason,source_ref,idempotency_key,
    source_event_id,recorded_tick
  ) VALUES (
    v_assignment_id,v_plan.roster_plan_id,p_shift_instance_id,p_coverage_slot_id,
    p_personnel_id,v_shift.start_tick,v_shift.end_tick,'assigned',
    p_actor_personnel_id,p_authority_ref,p_reason,p_source_ref,p_idempotency_key,
    v_event_id,v_tick
  );
  RETURN v_assignment_id;
END
$bp08_roster_assignment$;

REVOKE ALL ON TABLE sw_police.duty_roster_assignment
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON TABLE sw_police.duty_roster_assignment
  TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.assign_npc_to_roster_slot(
  uuid,uuid,uuid,uuid,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.assign_npc_to_roster_slot(
  uuid,uuid,uuid,uuid,text,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_police.duty_roster_assignment IS
  'Audited individual NPC-to-coverage-slot assignments. Assignment records are not attendance, dispatch availability or proof of deployment.';
COMMENT ON FUNCTION sw_police.assign_npc_to_roster_slot(
  uuid,uuid,uuid,uuid,text,text,text,text
) IS
  'Controlled BP08 NPC roster assignment. Requires running player-present simulation, effective NPC unit command authority, an active NPC career, consolidated full-shift BP08/BP33 eligibility, no overlapping assignment and available slot capacity. Idempotent and event-audited; never assigns a player identity.';

COMMIT;
