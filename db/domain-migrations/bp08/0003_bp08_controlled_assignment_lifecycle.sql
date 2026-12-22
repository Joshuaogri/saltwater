-- BP08 controlled NPC assignment, closure/reassignment history and plan lifecycle.
BEGIN;
-- BP08 controlled NPC roster assignment. No player assignment or invented personnel.
-- Requires consolidated full-shift eligibility and an effective NPC unit command authority.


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
SET search_path=pg_catalog,sw_police,sw_people,sw_auth,sw_runtime,sw_core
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
  IF NOT FOUND OR v_person.dossier_state<>'serving' OR v_person.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'roster assignment requires active BP06 personnel';
  END IF;
  v_person_id:=v_person.person_id;
  IF sw_auth.is_player_person_bound(v_person_id)
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.career_episode ce
       WHERE ce.personnel_id=p_personnel_id AND ce.player_id IS NULL
         AND ce.career_status='active'
     ) THEN
    RAISE EXCEPTION 'roster assignment is restricted to active NPC career holders';
  END IF;

  SELECT * INTO v_actor FROM sw_police.personnel
  WHERE personnel_id=p_actor_personnel_id FOR SHARE;
  IF NOT FOUND OR v_actor.dossier_state<>'serving' OR v_actor.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'roster assignment actor must be active NPC command personnel';
  END IF;
  v_actor_person_id:=v_actor.person_id;
  IF sw_auth.is_player_person_bound(v_actor_person_id)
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

-- BP08 audited NPC roster assignment release and cancellation.


ALTER TABLE sw_police.duty_roster_assignment
  ADD COLUMN closed_tick bigint,
  ADD COLUMN closed_by_personnel_id uuid REFERENCES sw_police.personnel(personnel_id),
  ADD COLUMN closure_reason text,
  ADD COLUMN closure_source_ref text UNIQUE,
  ADD COLUMN closure_idempotency_key text UNIQUE,
  ADD COLUMN closure_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id);

DO $bp08_drop_legacy_unique$
DECLARE
  v_constraint_name text;
BEGIN
  SELECT c.conname INTO v_constraint_name
  FROM pg_constraint c
  WHERE c.conrelid='sw_police.duty_roster_assignment'::regclass
    AND c.contype='u'
    AND (
      SELECT array_agg(a.attname::text ORDER BY k.ordinality)
      FROM unnest(c.conkey) WITH ORDINALITY AS k(attnum,ordinality)
      JOIN pg_attribute a
        ON a.attrelid=c.conrelid AND a.attnum=k.attnum
    )=ARRAY['shift_instance_id','coverage_slot_id','personnel_id']::text[];

  IF v_constraint_name IS NULL THEN
    RAISE EXCEPTION 'BP08 legacy assignment uniqueness constraint was not found by its column definition';
  END IF;

  EXECUTE format(
    'ALTER TABLE sw_police.duty_roster_assignment DROP CONSTRAINT %I',
    v_constraint_name
  );
END
$bp08_drop_legacy_unique$;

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
SET search_path=pg_catalog,sw_police,sw_auth,sw_runtime,sw_core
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
    IF v_existing.roster_assignment_id<>p_roster_assignment_id
       OR v_existing.assignment_state<>(CASE WHEN p_action='release' THEN 'released' ELSE 'cancelled' END)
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
  IF NOT FOUND OR v_actor.dossier_state<>'serving' OR v_actor.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'assignment closure actor must be active NPC command personnel';
  END IF;
  v_actor_person_id:=v_actor.person_id;
  IF sw_auth.is_player_person_bound(v_actor_person_id)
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

-- BP08 controlled roster-plan submission, authorisation and publication.


ALTER TABLE sw_police.duty_roster_plan
  ADD COLUMN submitted_tick bigint,
  ADD COLUMN submitted_by_personnel_id uuid REFERENCES sw_police.personnel(personnel_id),
  ADD COLUMN authorised_tick bigint,
  ADD COLUMN authorised_by_personnel_id uuid REFERENCES sw_police.personnel(personnel_id),
  ADD COLUMN published_tick bigint,
  ADD COLUMN published_by_personnel_id uuid REFERENCES sw_police.personnel(personnel_id);

CREATE TABLE sw_police.duty_roster_plan_event (
  roster_plan_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  roster_plan_id uuid NOT NULL REFERENCES sw_police.duty_roster_plan(roster_plan_id),
  action text NOT NULL CHECK(action IN ('submitted','authorised','published')),
  actor_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE INDEX duty_roster_plan_event_plan_idx
  ON sw_police.duty_roster_plan_event(roster_plan_id,recorded_tick);

CREATE FUNCTION sw_police.transition_duty_roster_plan(
  p_roster_plan_id uuid,
  p_action text,
  p_actor_personnel_id uuid,
  p_authority_ref text,
  p_approval_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr,sw_auth,sw_runtime,sw_core
AS $bp08_roster_plan_transition$
DECLARE
  v_tick bigint;
  v_plan sw_police.duty_roster_plan%ROWTYPE;
  v_actor sw_police.personnel%ROWTYPE;
  v_actor_person_id integer;
  v_existing sw_police.duty_roster_plan_event%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_authority_ok boolean;
  v_slot record;
  v_policy sw_hr.work_rest_policy_version%ROWTYPE;
  v_assignment_count integer;
  v_eligible_count integer;
BEGIN
  IF p_roster_plan_id IS NULL OR p_actor_personnel_id IS NULL OR p_action IS NULL
     OR p_action NOT IN ('submit','authorise','publish')
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180
     OR (p_action='authorise' AND length(btrim(coalesce(p_approval_ref,''))) NOT BETWEEN 3 AND 200) THEN
    RAISE EXCEPTION 'BP08 roster plan transition requires action, NPC command authority and complete provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:PLAN:IDEMPOTENCY:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_police.duty_roster_plan_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.roster_plan_id<>p_roster_plan_id
       OR v_existing.action<>(CASE p_action WHEN 'submit' THEN 'submitted' WHEN 'authorise' THEN 'authorised' ELSE 'published' END)
       OR v_existing.actor_personnel_id<>p_actor_personnel_id
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP08 roster plan transition idempotency key conflicts with another request';
    END IF;
    RETURN v_existing.roster_plan_id;
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;

  SELECT * INTO STRICT v_plan FROM sw_police.duty_roster_plan
  WHERE roster_plan_id=p_roster_plan_id FOR UPDATE;

  SELECT * INTO v_actor FROM sw_police.personnel
  WHERE personnel_id=p_actor_personnel_id FOR SHARE;
  IF NOT FOUND OR v_actor.dossier_state<>'serving' OR v_actor.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'roster plan actor must be active NPC command personnel';
  END IF;
  v_actor_person_id:=v_actor.person_id;
  IF sw_auth.is_player_person_bound(v_actor_person_id)
     OR NOT EXISTS(SELECT 1 FROM sw_police.career_episode ce
       WHERE ce.personnel_id=p_actor_personnel_id AND ce.player_id IS NULL AND ce.career_status='active') THEN
    RAISE EXCEPTION 'player-bound or non-NPC identities cannot transition NPC roster plans';
  END IF;

  SELECT EXISTS(
    SELECT 1 FROM sw_police.unit_command_roles_at_tick(v_tick) command_role
    WHERE command_role.unit_id=v_plan.unit_id
      AND ((command_role.substantive_holder_personnel_id=p_actor_personnel_id
            AND command_role.substantive_position_appointment_id::text=p_authority_ref)
        OR (command_role.acting_command_holder_personnel_id=p_actor_personnel_id
            AND command_role.acting_command_authority_ref=p_authority_ref))
  ) INTO v_authority_ok;
  IF NOT v_authority_ok THEN
    RAISE EXCEPTION 'roster plan actor lacks matching effective unit command authority';
  END IF;

  IF p_action='submit' THEN
    IF v_plan.lifecycle_state<>'draft' THEN
      RAISE EXCEPTION 'only a draft roster plan can be submitted for authorisation';
    END IF;
    IF NOT EXISTS(SELECT 1 FROM sw_police.duty_shift_instance s WHERE s.roster_plan_id=v_plan.roster_plan_id) THEN
      RAISE EXCEPTION 'roster plan requires at least one shift before submission';
    END IF;
    UPDATE sw_police.duty_roster_plan SET lifecycle_state='awaiting_authorisation',
      submitted_tick=v_tick,submitted_by_personnel_id=p_actor_personnel_id
    WHERE roster_plan_id=p_roster_plan_id;

  ELSIF p_action='authorise' THEN
    IF v_plan.lifecycle_state<>'awaiting_authorisation' THEN
      RAISE EXCEPTION 'only a submitted roster plan can be authorised';
    END IF;
    IF v_plan.work_rest_policy_ref IS NULL OR v_plan.work_rest_policy_version IS NULL THEN
      RAISE EXCEPTION 'roster plan must bind an exact BP33 work/rest policy version';
    END IF;
    SELECT * INTO STRICT v_policy FROM sw_hr.work_rest_policy_version
    WHERE policy_ref=v_plan.work_rest_policy_ref
      AND policy_version=v_plan.work_rest_policy_version;
    IF v_policy.lifecycle_state<>'approved'
       OR v_policy.effective_from_tick>v_plan.effective_from_tick
       OR (v_policy.effective_to_tick IS NOT NULL AND
          (v_plan.effective_to_tick IS NULL OR v_policy.effective_to_tick<v_plan.effective_to_tick)) THEN
      RAISE EXCEPTION 'exact BP33 work/rest policy must be approved and cover the full roster plan interval';
    END IF;
    IF EXISTS(
      SELECT 1 FROM sw_police.duty_shift_instance s
      WHERE s.roster_plan_id=v_plan.roster_plan_id
        AND (s.shift_state<>'planned' OR s.start_tick<v_plan.effective_from_tick
          OR (v_plan.effective_to_tick IS NOT NULL AND s.end_tick>v_plan.effective_to_tick))
    ) THEN
      RAISE EXCEPTION 'all roster shifts must remain planned and fit the full plan interval';
    END IF;
    UPDATE sw_police.duty_roster_plan SET lifecycle_state='authorised',
      approval_ref=p_approval_ref,authorised_tick=v_tick,
      authorised_by_personnel_id=p_actor_personnel_id
    WHERE roster_plan_id=p_roster_plan_id;

  ELSE
    IF v_plan.lifecycle_state<>'authorised' THEN
      RAISE EXCEPTION 'only an authorised roster plan can be published';
    END IF;
    IF NOT EXISTS(SELECT 1 FROM sw_police.duty_shift_instance s
      WHERE s.roster_plan_id=v_plan.roster_plan_id) THEN
      RAISE EXCEPTION 'roster plan has no shifts to publish';
    END IF;
    FOR v_slot IN
      SELECT s.shift_instance_id,s.start_tick,s.end_tick,c.coverage_slot_id,c.required_count
      FROM sw_police.duty_shift_instance s
      JOIN sw_police.duty_roster_coverage_slot c USING(shift_instance_id)
      WHERE s.roster_plan_id=v_plan.roster_plan_id
      ORDER BY s.start_tick,c.coverage_slot_id
    LOOP
      SELECT count(*) INTO v_assignment_count
      FROM sw_police.duty_roster_assignment a
      WHERE a.shift_instance_id=v_slot.shift_instance_id
        AND a.coverage_slot_id=v_slot.coverage_slot_id
        AND a.assignment_state='assigned'
        AND a.effective_from_tick<=v_slot.start_tick
        AND a.effective_to_tick>=v_slot.end_tick;
      IF v_assignment_count<>v_slot.required_count THEN
        RAISE EXCEPTION 'every roster coverage slot must be fully staffed before publication';
      END IF;
      SELECT count(*) INTO v_eligible_count
      FROM sw_police.duty_roster_assignment a
      JOIN sw_police.roster_slot_eligibility_at_tick(v_tick) e
        ON e.shift_instance_id=a.shift_instance_id
       AND e.coverage_slot_id=a.coverage_slot_id
       AND e.personnel_id=a.personnel_id
      WHERE a.shift_instance_id=v_slot.shift_instance_id
        AND a.coverage_slot_id=v_slot.coverage_slot_id
        AND a.assignment_state='assigned'
        AND e.eligibility_state='eligible_for_controlled_assignment_only';
      IF v_eligible_count<>v_slot.required_count THEN
        RAISE EXCEPTION 'every assigned NPC must still pass consolidated BP08/BP33 eligibility at publication';
      END IF;
    END LOOP;
    IF EXISTS(SELECT 1 FROM sw_police.duty_shift_instance s
      WHERE s.roster_plan_id=v_plan.roster_plan_id
        AND NOT EXISTS(SELECT 1 FROM sw_police.duty_roster_coverage_slot c
          WHERE c.shift_instance_id=s.shift_instance_id)) THEN
      RAISE EXCEPTION 'every published shift must define at least one coverage slot';
    END IF;
    UPDATE sw_police.duty_roster_plan SET lifecycle_state='published',
      published_tick=v_tick,published_by_personnel_id=p_actor_personnel_id
    WHERE roster_plan_id=p_roster_plan_id;
  END IF;

  SELECT event_type_id INTO v_event_type FROM sw_core.event_type
  WHERE event_code=CASE p_action
    WHEN 'submit' THEN 'POLICE_ROSTER_PLAN_SUBMITTED'
    WHEN 'authorise' THEN 'POLICE_ROSTER_PLAN_AUTHORISED'
    ELSE 'POLICE_ROSTER_PLAN_PUBLISHED' END;
  IF v_event_type IS NULL THEN
    INSERT INTO sw_core.event_type(event_code,description)
    VALUES (
      CASE p_action WHEN 'submit' THEN 'POLICE_ROSTER_PLAN_SUBMITTED'
        WHEN 'authorise' THEN 'POLICE_ROSTER_PLAN_AUTHORISED'
        ELSE 'POLICE_ROSTER_PLAN_PUBLISHED' END,
      'BP08 controlled roster plan '||p_action
    ) RETURNING event_type_id INTO v_event_type;
  END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_tick,'person',v_actor_person_id,p_source_ref,
    jsonb_build_object('operation','bp08_roster_plan_'||p_action,
      'roster_plan_id',p_roster_plan_id,'unit_id',v_plan.unit_id,
      'actor_personnel_id',p_actor_personnel_id,'authority_ref',p_authority_ref,
      'approval_ref',CASE WHEN p_action='authorise' THEN p_approval_ref ELSE NULL END,
      'reason',p_reason,'player_controlled',false),
    'BP08:PLAN:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.duty_roster_plan_event(
    roster_plan_id,action,actor_personnel_id,authority_ref,reason,source_ref,
    idempotency_key,source_event_id,recorded_tick
  ) VALUES (
    p_roster_plan_id,
    CASE p_action WHEN 'submit' THEN 'submitted' WHEN 'authorise' THEN 'authorised' ELSE 'published' END,
    p_actor_personnel_id,p_authority_ref,p_reason,p_source_ref,p_idempotency_key,v_event_id,v_tick
  );
  RETURN p_roster_plan_id;
END
$bp08_roster_plan_transition$;

REVOKE ALL ON TABLE sw_police.duty_roster_plan_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON TABLE sw_police.duty_roster_plan_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text) IS
  'Controlled BP08 roster plan lifecycle: submit draft, authorise against exact approved BP33 work/rest policy, then publish only when all slots are fully assigned and every assigned NPC still passes consolidated eligibility. Requires effective NPC unit command authority, player-present running simulation and complete audit provenance.';
COMMIT;
