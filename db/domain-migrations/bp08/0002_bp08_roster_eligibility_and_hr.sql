-- BP08 roster schema, qualification, NPC eligibility and full-shift BP33 readiness.
BEGIN;
-- BP08 roster planning foundation: versioned plans, tick-based shifts and coverage slots.
-- No NPC assignments or policy defaults are created; BP37 owns calendar execution.


CREATE TABLE sw_police.duty_roster_plan (
  roster_plan_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_ref text NOT NULL UNIQUE CHECK(length(btrim(plan_ref)) BETWEEN 3 AND 120),
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  plan_version integer NOT NULL CHECK(plan_version>0),
  lifecycle_state text NOT NULL CHECK(lifecycle_state IN
    ('draft','validation_failed','awaiting_authorisation','authorised','published','superseded','withdrawn','archived')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  policy_ref text NOT NULL CHECK(length(btrim(policy_ref)) BETWEEN 3 AND 200),
  approval_ref text,
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(unit_id,plan_ref,plan_version),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(lifecycle_state NOT IN ('authorised','published') OR approval_ref IS NOT NULL)
);

CREATE TABLE sw_police.duty_shift_instance (
  shift_instance_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  roster_plan_id uuid NOT NULL REFERENCES sw_police.duty_roster_plan(roster_plan_id),
  shift_ref text NOT NULL UNIQUE CHECK(length(btrim(shift_ref)) BETWEEN 3 AND 120),
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  start_tick bigint NOT NULL CHECK(start_tick>=0),
  end_tick bigint NOT NULL CHECK(end_tick>start_tick),
  shift_state text NOT NULL CHECK(shift_state IN
    ('planned','cancelled','completed')),
  calendar_occurrence_ref text NOT NULL CHECK(length(btrim(calendar_occurrence_ref)) BETWEEN 3 AND 200),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  CHECK(start_tick<end_tick)
);

CREATE INDEX duty_shift_unit_interval_idx
  ON sw_police.duty_shift_instance(unit_id,start_tick,end_tick);

CREATE TABLE sw_police.duty_roster_coverage_slot (
  coverage_slot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  shift_instance_id uuid NOT NULL REFERENCES sw_police.duty_shift_instance(shift_instance_id),
  slot_ref text NOT NULL UNIQUE CHECK(length(btrim(slot_ref)) BETWEEN 3 AND 120),
  duty_function_code text NOT NULL CHECK(length(btrim(duty_function_code)) BETWEEN 2 AND 80),
  position_id text REFERENCES sw_police.position_definition(position_id),
  required_count smallint NOT NULL CHECK(required_count>0),
  capability_code text,
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  UNIQUE(shift_instance_id,duty_function_code,slot_ref)
);

CREATE FUNCTION sw_police.guard_duty_shift_instance()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08$
DECLARE
  v_plan sw_police.duty_roster_plan%ROWTYPE;
BEGIN
  SELECT * INTO STRICT v_plan FROM sw_police.duty_roster_plan
    WHERE roster_plan_id=NEW.roster_plan_id;
  IF NEW.unit_id<>v_plan.unit_id
     OR NEW.start_tick<v_plan.effective_from_tick
     OR (v_plan.effective_to_tick IS NOT NULL AND NEW.end_tick>v_plan.effective_to_tick) THEN
    RAISE EXCEPTION 'shift interval and unit must fit its owning roster plan';
  END IF;
  RETURN NEW;
END
$bp08$;

CREATE TRIGGER duty_shift_instance_guard
BEFORE INSERT OR UPDATE ON sw_police.duty_shift_instance
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_duty_shift_instance();

CREATE FUNCTION sw_police.guard_duty_roster_coverage_slot()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.duty_shift_instance s
    WHERE s.shift_instance_id=NEW.shift_instance_id
      AND s.shift_state='planned'
  ) THEN
    RAISE EXCEPTION 'coverage slots can only be added to a planned shift';
  END IF;
  RETURN NEW;
END
$bp08$;

CREATE TRIGGER duty_roster_coverage_slot_guard
BEFORE INSERT OR UPDATE ON sw_police.duty_roster_coverage_slot
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_duty_roster_coverage_slot();

COMMENT ON TABLE sw_police.duty_roster_plan IS
  'Versioned BP08 police roster plan. Calendar recurrence/execution belongs to BP37; approval and publication require authoritative policy and NPC authority.';
COMMENT ON TABLE sw_police.duty_shift_instance IS
  'One concrete BP37-calendar-referenced shift interval in simulation ticks. No timezone or recurrence arithmetic is duplicated here.';
COMMENT ON TABLE sw_police.duty_roster_coverage_slot IS
  'Required role/capability coverage for a shift. A requirement is not a person assignment or evidence of staffing.';

REVOKE ALL ON sw_police.duty_roster_plan,sw_police.duty_shift_instance,
  sw_police.duty_roster_coverage_slot FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.duty_roster_plan,sw_police.duty_shift_instance,
  sw_police.duty_roster_coverage_slot TO sw_game_readonly,sw_game_command;

-- BP08/BP06 civilian post classification gate.
-- Civilian employee category alone is not proof of suitability for a specific job.
-- This catalogues the six approved BP05 civilian position families and requires an
-- effective personnel classification before a civilian substantive post appointment.
-- No individual classifications are seeded or inferred by this proposal.


CREATE TABLE sw_police.civilian_classification_definition (
  classification_code text PRIMARY KEY
    CHECK(classification_code IN (
      'CALL_HANDLER','DISPATCHER','INTELLIGENCE_ANALYST',
      'RECRUITMENT_OFFICER','RESOURCE_OFFICER','RECORDS_OFFICER'
    )),
  classification_title text NOT NULL CHECK(length(btrim(classification_title)) BETWEEN 3 AND 120),
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO sw_police.civilian_classification_definition
(classification_code,classification_title,source_ref) VALUES
 ('CALL_HANDLER','Emergency Call Handler','BP05:POSITION:CALLHANDLER'),
 ('DISPATCHER','Police Dispatcher','BP05:POSITION:DISPATCHER'),
 ('INTELLIGENCE_ANALYST','Intelligence Analyst','BP05:POSITION:ANALYST'),
 ('RECRUITMENT_OFFICER','Recruitment Officer','BP05:POSITION:RECRUIT'),
 ('RESOURCE_OFFICER','Resource Officer','BP05:POSITION:RESOURCE'),
 ('RECORDS_OFFICER','Records Officer','BP05:POSITION:RECORDS');

CREATE TABLE sw_police.position_civilian_classification_requirement (
  position_id text NOT NULL REFERENCES sw_police.position_definition(position_id),
  classification_code text NOT NULL REFERENCES sw_police.civilian_classification_definition(classification_code),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  source_ref text NOT NULL,
  PRIMARY KEY(position_id,effective_from_tick),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick)
);

INSERT INTO sw_police.position_civilian_classification_requirement
(position_id,classification_code,effective_from_tick,source_ref) VALUES
 ('SWPS-POS-CALLHANDLER','CALL_HANDLER',0,'BP08:CIVILIAN-CLASS:CALLHANDLER'),
 ('SWPS-POS-DISPATCHER','DISPATCHER',0,'BP08:CIVILIAN-CLASS:DISPATCHER'),
 ('SWPS-POS-ANALYST','INTELLIGENCE_ANALYST',0,'BP08:CIVILIAN-CLASS:ANALYST'),
 ('SWPS-POS-RECRUIT','RECRUITMENT_OFFICER',0,'BP08:CIVILIAN-CLASS:RECRUIT'),
 ('SWPS-POS-RESOURCE','RESOURCE_OFFICER',0,'BP08:CIVILIAN-CLASS:RESOURCE'),
 ('SWPS-POS-RECORDS','RECORDS_OFFICER',0,'BP08:CIVILIAN-CLASS:RECORDS');

CREATE TABLE sw_police.personnel_civilian_classification (
  classification_assignment_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  classification_code text NOT NULL REFERENCES sw_police.civilian_classification_definition(classification_code),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick)
);
CREATE UNIQUE INDEX civilian_one_current_classification_per_person
  ON sw_police.personnel_civilian_classification(personnel_id)
  WHERE effective_to_tick IS NULL;

CREATE FUNCTION sw_police.reject_civilian_classification_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'civilian classification history is append-only; record a new effective assignment';
END
$guard$;
CREATE TRIGGER civilian_classification_immutable
BEFORE UPDATE OR DELETE ON sw_police.personnel_civilian_classification
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_civilian_classification_mutation();
CREATE TRIGGER civilian_classification_no_truncate
BEFORE TRUNCATE ON sw_police.personnel_civilian_classification
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_civilian_classification_mutation();

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CIVILIAN_CLASSIFICATION_ASSIGNED','Approved civilian job-family classification assigned to police personnel')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_npc_civilian_classification(
  p_personnel_id uuid,
  p_classification_code text,
  p_effective_from_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_runtime,sw_core
AS $writer$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.personnel_civilian_classification%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_assignment_id uuid;
BEGIN
  IF p_personnel_id IS NULL
     OR p_classification_code IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR (p_authority_ref NOT LIKE 'BP06:%' AND p_authority_ref NOT LIKE 'BP33:%')
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'civilian classification assignment requires personnel, classification and complete provenance';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.civilian_classification_definition
                WHERE classification_code=p_classification_code) THEN
    RAISE EXCEPTION 'unknown approved civilian classification';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:CIVCLASS:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_police.personnel_civilian_classification
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.personnel_id<>p_personnel_id
       OR v_existing.classification_code<>p_classification_code
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'civilian classification idempotency key conflicts with a different assignment';
    END IF;
    RETURN v_existing.classification_assignment_id;
  END IF;

  SELECT * INTO v_personnel FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id FOR UPDATE;
  IF NOT FOUND OR v_personnel.dossier_state<>'serving' OR v_personnel.identity_link_state<>'verified'
     OR v_personnel.service_standing<>'established'
     OR v_personnel.personnel_category<>'civilian_employee' THEN
    RAISE EXCEPTION 'civilian classification requires active established BP06 civilian employee';
  END IF;
  IF sw_auth.is_player_person_bound(v_personnel.person_id) THEN
    RAISE EXCEPTION 'player-bound identity cannot use NPC civilian classification pathway';
  END IF;
  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id AND player_id IS NULL AND career_status='active'
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'civilian classification requires one active non-player career episode';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'civilian classification requires a running, player-present simulation';
  END IF;
  IF p_effective_from_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'civilian classification cannot be backdated before the current simulation tick';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.personnel_civilian_classification
            WHERE personnel_id=p_personnel_id AND effective_to_tick IS NULL) THEN
    RAISE EXCEPTION 'civilian employee already has a current classification; a new classification requires a separately authorised BP33 reclassification transaction';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='CIVILIAN_CLASSIFICATION_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    p_source_ref,
    jsonb_build_object('operation','npc_civilian_classification_assigned',
      'personnel_id',p_personnel_id,'classification_code',p_classification_code,
      'effective_from_tick',p_effective_from_tick,'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,'reason',p_reason,'player_controlled',false),
    'BP08:CIVCLASS:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_assignment_id:=gen_random_uuid();
  INSERT INTO sw_police.personnel_civilian_classification(
    classification_assignment_id,personnel_id,source_event_id,classification_code,effective_from_tick,
    actor_ref,authority_ref,reason,source_ref,idempotency_key
  ) VALUES (
    v_assignment_id,p_personnel_id,v_event_id,p_classification_code,p_effective_from_tick,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref,p_idempotency_key
  );
  RETURN v_assignment_id;
END
$writer$;

CREATE FUNCTION sw_police.enforce_civilian_classification_for_post()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
DECLARE
  v_required text;
  v_actual text;
BEGIN
  IF EXISTS(SELECT 1 FROM sw_police.position_definition
            WHERE position_id=NEW.position_id AND position_type='civilian') THEN
    SELECT requirement.classification_code INTO v_required
    FROM sw_police.position_civilian_classification_requirement requirement
    WHERE requirement.position_id=NEW.position_id
      AND requirement.effective_from_tick<=NEW.effective_from_tick
      AND (requirement.effective_to_tick IS NULL
           OR requirement.effective_to_tick>=NEW.effective_from_tick);
    IF v_required IS NULL THEN
      RAISE EXCEPTION 'civilian post has no effective approved classification requirement';
    END IF;
    SELECT assignment.classification_code INTO v_actual
    FROM sw_police.personnel_civilian_classification assignment
    WHERE assignment.personnel_id=NEW.personnel_id
      AND assignment.effective_from_tick<=NEW.effective_from_tick
      AND (assignment.effective_to_tick IS NULL
           OR assignment.effective_to_tick>=NEW.effective_from_tick)
    ORDER BY assignment.effective_from_tick DESC,assignment.classification_assignment_id
    LIMIT 1;
    IF v_actual IS DISTINCT FROM v_required THEN
      RAISE EXCEPTION 'civilian employee lacks the matching effective classification for this authorised post';
    END IF;
  END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER career_post_civilian_classification_guard
BEFORE INSERT ON sw_police.career_post_appointment
FOR EACH ROW EXECUTE FUNCTION sw_police.enforce_civilian_classification_for_post();

CREATE VIEW sw_police.personnel_civilian_classification_current AS
SELECT DISTINCT ON (assignment.personnel_id)
  assignment.personnel_id,assignment.classification_code,
  assignment.effective_from_tick,assignment.effective_to_tick,
  assignment.actor_ref,assignment.authority_ref,assignment.source_ref
FROM sw_police.personnel_civilian_classification assignment
CROSS JOIN sw_runtime.state runtime
WHERE runtime.singleton=1
  AND assignment.effective_from_tick<=runtime.world_tick
  AND (assignment.effective_to_tick IS NULL OR assignment.effective_to_tick>=runtime.world_tick)
ORDER BY assignment.personnel_id,assignment.effective_from_tick DESC,
  assignment.classification_assignment_id;

REVOKE ALL ON sw_police.civilian_classification_definition,
  sw_police.position_civilian_classification_requirement,
  sw_police.personnel_civilian_classification
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.civilian_classification_definition,
  sw_police.position_civilian_classification_requirement,
  sw_police.personnel_civilian_classification
  TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_npc_civilian_classification(
  uuid,text,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_npc_civilian_classification(
  uuid,text,bigint,text,text,text,text,text
) TO sw_game_command;

-- BP08/BP06 fail-closed position qualification policy.
-- A missing requirement row is not proof that no qualification is required.
-- Civilian entry job families use the approved BP08 classification gate instead of
-- an additional BP32 qualification. Investigator posts retain their explicit BP32
-- requirement. Other sworn positions remain not_configured until an approved policy
-- is recorded; they cannot be appointed by relying on an empty requirement table.


CREATE TABLE sw_police.position_qualification_policy (
  policy_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position_id text NOT NULL REFERENCES sw_police.position_definition(position_id),
  policy_status text NOT NULL CHECK(policy_status IN ('required','not_required')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 1000),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick)
);
CREATE UNIQUE INDEX position_qualification_policy_one_current
  ON sw_police.position_qualification_policy(position_id)
  WHERE effective_to_tick IS NULL;

-- Position requirements are BP08-owned references to BP32 qualification codes/versions.
-- BP06 remains the owner of verified personnel qualification evidence.
CREATE TABLE sw_police.position_qualification_requirement (
  requirement_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position_id text NOT NULL REFERENCES sw_police.position_definition(position_id),
  qualification_ref text NOT NULL CHECK(qualification_ref ~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'),
  qualification_version text NOT NULL CHECK(length(btrim(qualification_version)) BETWEEN 1 AND 40),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(position_id,qualification_ref,qualification_version,effective_from_tick),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick)
);
CREATE INDEX position_qualification_requirement_effective_idx
  ON sw_police.position_qualification_requirement(position_id,effective_from_tick DESC);
CREATE FUNCTION sw_police.reject_position_qualification_requirement_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'position qualification requirements are append-only; supersede with a new effective record';
END
$guard$;
CREATE TRIGGER position_qualification_requirement_immutable
BEFORE UPDATE OR DELETE ON sw_police.position_qualification_requirement
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_position_qualification_requirement_mutation();
CREATE TRIGGER position_qualification_requirement_no_truncate
BEFORE TRUNCATE ON sw_police.position_qualification_requirement
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_position_qualification_requirement_mutation();

INSERT INTO sw_police.position_qualification_policy
(position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason)
VALUES
 ('SWPS-POS-CALLHANDLER','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:CALLHANDLER',
  'Approved call-handler entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-DISPATCHER','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:DISPATCHER',
  'Approved dispatcher entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-ANALYST','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:ANALYST',
  'Approved intelligence-analyst entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-RECRUIT','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:RECRUIT',
  'Approved recruitment-officer entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-RESOURCE','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:RESOURCE',
  'Approved resource-officer entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-RECORDS','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:RECORDS',
  'Approved records-officer entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-PATROL','not_required',0,'BP08:OPENING-CONSTABLE-ENTRY-POSITIONS',
  'BP08:QUAL-POLICY:SWORN:PATROL',
  'Initial substantive Constable rank is sufficient for Patrol post appointment; operational capability and deployment authority remain separately controlled.'),
 ('SWPS-POS-TRAFFIC','not_required',0,'BP08:OPENING-CONSTABLE-ENTRY-POSITIONS',
  'BP08:QUAL-POLICY:SWORN:TRAFFIC',
  'Initial substantive Constable rank is sufficient for Traffic post appointment; vehicle/operator capability and deployment authority remain separately controlled.'),
 ('SWPS-POS-PORT','not_required',0,'BP08:OPENING-CONSTABLE-ENTRY-POSITIONS',
  'BP08:QUAL-POLICY:SWORN:PORT',
  'Initial substantive Constable rank is sufficient for Port post appointment; maritime capability and deployment authority remain separately controlled.'),
 ('SWPS-POS-PUBLICORDER','not_required',0,'BP08:OPENING-CONSTABLE-ENTRY-POSITIONS',
  'BP08:QUAL-POLICY:SWORN:PUBLICORDER',
  'Initial substantive Constable rank is sufficient for Public Order post appointment; specialist deployment authority and capability remain separately controlled.'),
 ('SWPS-POS-INVESTIGATOR','required',0,'BP06:POSITION-QUALIFICATION-REQUIREMENT',
  'BP08:QUAL-POLICY:INVESTIGATOR',
  'Investigator posts require the existing verified BP32 investigative-practice qualification.');

INSERT INTO sw_police.position_qualification_requirement(
  position_id,qualification_ref,qualification_version,effective_from_tick,
  authority_ref,source_ref,reason
) VALUES (
  'SWPS-POS-INVESTIGATOR','SWPS-QUAL-INVESTIGATIVE-PRACTICE','1',0,
  'BP32:QUALIFICATION-REQUIREMENT:INVESTIGATOR',
  'BP08:QUAL-REQUIREMENT:INVESTIGATOR:V1',
  'Investigator assignment requires the verified BP32 investigative-practice qualification at version 1.'
);

CREATE FUNCTION sw_police.reject_position_qualification_policy_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'position qualification policy is immutable; supersede it through a separately approved policy migration';
END
$guard$;
CREATE TRIGGER position_qualification_policy_immutable
BEFORE UPDATE OR DELETE ON sw_police.position_qualification_policy
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_position_qualification_policy_mutation();
CREATE TRIGGER position_qualification_policy_no_truncate
BEFORE TRUNCATE ON sw_police.position_qualification_policy
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_position_qualification_policy_mutation();

CREATE OR REPLACE FUNCTION sw_police.enforce_personnel_qualification_for_post()
RETURNS trigger LANGUAGE plpgsql AS $bp06$
DECLARE
  v_policy sw_police.position_qualification_policy%ROWTYPE;
  v_requirement sw_police.position_qualification_requirement%ROWTYPE;
  v_qualification sw_police.personnel_qualification_reference%ROWTYPE;
BEGIN
  SELECT * INTO v_policy
  FROM sw_police.position_qualification_policy
  WHERE position_id=NEW.position_id
    AND effective_from_tick<=NEW.effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=NEW.effective_from_tick)
  ORDER BY effective_from_tick DESC,policy_id DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'qualification policy is not configured for position %',NEW.position_id;
  END IF;

  IF v_policy.policy_status='not_required' THEN
    IF EXISTS (
      SELECT 1 FROM sw_police.position_qualification_requirement requirement
      WHERE requirement.position_id=NEW.position_id
        AND requirement.effective_from_tick<=NEW.effective_from_tick
        AND (requirement.effective_to_tick IS NULL
             OR requirement.effective_to_tick>=NEW.effective_from_tick)
    ) THEN
      RAISE EXCEPTION 'not_required qualification policy conflicts with active qualification requirements for position %',NEW.position_id;
    END IF;
    RETURN NEW;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_requirement requirement
    WHERE requirement.position_id=NEW.position_id
      AND requirement.effective_from_tick<=NEW.effective_from_tick
      AND (requirement.effective_to_tick IS NULL
           OR requirement.effective_to_tick>=NEW.effective_from_tick)
  ) THEN
    RAISE EXCEPTION 'required qualification policy has no effective requirements for position %',NEW.position_id;
  END IF;

  FOR v_requirement IN
    SELECT requirement.* FROM sw_police.position_qualification_requirement requirement
    WHERE requirement.position_id=NEW.position_id
      AND requirement.effective_from_tick<=NEW.effective_from_tick
      AND (requirement.effective_to_tick IS NULL
           OR requirement.effective_to_tick>=NEW.effective_from_tick)
  LOOP
    SELECT qualification.* INTO v_qualification
    FROM sw_police.personnel_qualification_reference qualification
    WHERE qualification.personnel_id=NEW.personnel_id
      AND qualification.qualification_ref=v_requirement.qualification_ref
      AND qualification.qualification_version=v_requirement.qualification_version
      AND qualification.effective_from_tick<=NEW.effective_from_tick
    ORDER BY qualification.effective_from_tick DESC,qualification.qualification_record_id DESC
    LIMIT 1;

    IF NOT FOUND
       OR v_qualification.verification_status<>'verified'
       OR (v_qualification.valid_to_tick IS NOT NULL
           AND v_qualification.valid_to_tick<NEW.effective_from_tick) THEN
      RAISE EXCEPTION 'personnel lacks a current verified qualification % required for position %',
        v_requirement.qualification_ref,NEW.position_id;
    END IF;
  END LOOP;
  RETURN NEW;
END
$bp06$;

REVOKE ALL ON sw_police.position_qualification_policy
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.position_qualification_policy
  TO sw_game_readonly,sw_game_command;

-- BP08 roster candidates must be the already-appointed members of a unit.
-- Vacancy candidates are for recruitment/posting and cannot staff an operational shift.


CREATE FUNCTION sw_police.unit_assigned_post_qualification_candidates_at_tick(p_tick bigint)
RETURNS TABLE (
  unit_id text,
  post_id text,
  position_code text,
  personnel_id uuid,
  career_id uuid,
  substantive_rank_code text,
  rank_order smallint,
  rank_fit_state text,
  qualification_requirement_count integer,
  verified_qualification_count integer,
  qualification_shortfall integer,
  qualification_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth
AS $bp08_assigned_roster_candidates$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 assigned-post roster candidate reader requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH appointed AS (
    SELECT owner.unit_id,post.post_id,position.position_code,position.position_id,
           position.position_type,position.minimum_rank_order,position.maximum_rank_order,
           appointment.personnel_id,appointment.career_id,service.personnel_category,
           p.person_id
    FROM sw_police.authorised_post post
    JOIN sw_police.position_definition position ON position.position_id=post.position_id
    JOIN LATERAL (
      SELECT sw_police.authorised_post_component_owner_at(post.post_id,p_tick) AS unit_id
    ) owner ON owner.unit_id IS NOT NULL
    JOIN sw_police.career_post_appointment appointment
      ON appointment.post_id=post.post_id
     AND appointment.appointment_type='substantive'
     AND appointment.effective_from_tick<=p_tick
     AND (appointment.effective_to_tick IS NULL OR appointment.effective_to_tick>=p_tick)
    JOIN sw_police.personnel p ON p.personnel_id=appointment.personnel_id
      AND p.dossier_state='serving' AND p.identity_link_state='verified'
    JOIN sw_police.career_episode career
      ON career.career_id=appointment.career_id
     AND career.personnel_id=appointment.personnel_id
     AND career.player_id IS NULL
     AND career.career_status='active'
     AND career.started_tick<=p_tick
    JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,p_tick) service
      ON service.service_state='active'
    JOIN sw_police.unit_membership membership
      ON membership.personnel_id=appointment.personnel_id
     AND membership.unit_id=owner.unit_id
     AND membership.effective_from_tick<=p_tick
     AND (membership.planned_end_tick IS NULL OR membership.planned_end_tick>=p_tick)
     AND (membership.actual_end_tick IS NULL OR membership.actual_end_tick>p_tick)
    WHERE post.post_status='filled'
      AND service.personnel_category IN ('sworn_officer','civilian_employee')
      AND NOT sw_auth.is_player_person_bound(p.person_id)
  ),
  rank_evidence AS (
    SELECT a.*,
      rank_evidence.rank_count,rank_evidence.rank_code,rank_evidence.rank_order
    FROM appointed a
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS rank_count,
             (array_agg(assignment.rank_code ORDER BY assignment.effective_from_tick DESC))[1] AS rank_code,
             (array_agg(rank.rank_order ORDER BY assignment.effective_from_tick DESC))[1]::smallint AS rank_order
      FROM sw_police.career_rank_assignment assignment
      JOIN sw_police.rank_definition rank ON rank.rank_code=assignment.rank_code
      WHERE assignment.personnel_id=a.personnel_id
        AND assignment.career_id=a.career_id
        AND assignment.assignment_type='substantive'
        AND assignment.effective_from_tick<=p_tick
        AND (assignment.effective_to_tick IS NULL OR assignment.effective_to_tick>p_tick)
    ) rank_evidence ON true
  ),
  qualification_evidence AS (
    SELECT r.*,
      CASE WHEN r.personnel_category='sworn_officer' THEN
        (SELECT policy.policy_status
         FROM sw_police.position_qualification_policy policy
         WHERE policy.position_id=r.position_id
           AND policy.effective_from_tick<=p_tick
           AND (policy.effective_to_tick IS NULL OR policy.effective_to_tick>=p_tick)
         ORDER BY policy.effective_from_tick DESC
         LIMIT 1)
      ELSE NULL END AS sworn_policy_status,
      sworn.requirement_count AS sworn_requirement_count,
      sworn.verified_count AS sworn_verified_count,
      civilian.classification_required,
      civilian.classification_verified
    FROM rank_evidence r
    LEFT JOIN LATERAL (
      SELECT count(requirement.qualification_ref)::integer AS requirement_count,
             count(requirement.qualification_ref) FILTER (
               WHERE evidence.verification_status='verified'
                 AND (evidence.valid_to_tick IS NULL OR evidence.valid_to_tick>=p_tick)
             )::integer AS verified_count
      FROM sw_police.position_qualification_requirement requirement
      LEFT JOIN LATERAL (
        SELECT outcome.verification_status,outcome.valid_to_tick
        FROM sw_police.personnel_qualification_reference outcome
        WHERE outcome.personnel_id=r.personnel_id
          AND outcome.qualification_ref=requirement.qualification_ref
          AND outcome.qualification_version=requirement.qualification_version
          AND outcome.effective_from_tick<=p_tick
        ORDER BY outcome.effective_from_tick DESC,outcome.qualification_record_id DESC
        LIMIT 1
      ) evidence ON true
      WHERE requirement.position_id=r.position_id
        AND requirement.effective_from_tick<=p_tick
        AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=p_tick)
    ) sworn ON r.personnel_category='sworn_officer'
    LEFT JOIN LATERAL (
      SELECT count(requirement.classification_code)::integer AS classification_required,
             count(requirement.classification_code) FILTER (
               WHERE assignment.classification_code=requirement.classification_code
             )::integer AS classification_verified
      FROM sw_police.position_civilian_classification_requirement requirement
      LEFT JOIN LATERAL (
        SELECT current.classification_code
        FROM sw_police.personnel_civilian_classification current
        WHERE current.personnel_id=r.personnel_id
          AND current.effective_from_tick<=p_tick
          AND (current.effective_to_tick IS NULL OR current.effective_to_tick>=p_tick)
        ORDER BY current.effective_from_tick DESC,current.classification_assignment_id
        LIMIT 1
      ) assignment ON true
      WHERE requirement.position_id=r.position_id
        AND requirement.effective_from_tick<=p_tick
        AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=p_tick)
    ) civilian ON r.personnel_category='civilian_employee'
  )
  SELECT q.unit_id,q.post_id,q.position_code,q.personnel_id,q.career_id,
         CASE WHEN q.personnel_category='sworn_officer' THEN q.rank_code ELSE NULL END,
         CASE WHEN q.personnel_category='sworn_officer' THEN q.rank_order ELSE NULL END,
         CASE
           WHEN q.personnel_category='civilian_employee' THEN 'rank_not_applicable'
           WHEN q.rank_count=1 AND q.rank_order BETWEEN q.minimum_rank_order AND q.maximum_rank_order
             THEN 'rank_fit'
           ELSE 'rank_gap'
         END,
         CASE WHEN q.personnel_category='sworn_officer'
              THEN COALESCE(q.sworn_requirement_count,0)
              ELSE COALESCE(q.classification_required,0) END,
         CASE WHEN q.personnel_category='sworn_officer'
              THEN COALESCE(q.sworn_verified_count,0)
              ELSE COALESCE(q.classification_verified,0) END,
         CASE WHEN q.personnel_category='sworn_officer'
              THEN COALESCE(q.sworn_requirement_count,0)-COALESCE(q.sworn_verified_count,0)
              ELSE COALESCE(q.classification_required,0)-COALESCE(q.classification_verified,0) END,
         CASE
           WHEN q.personnel_category='sworn_officer'
             AND q.rank_count=1
             AND q.rank_order BETWEEN q.minimum_rank_order AND q.maximum_rank_order
             AND q.sworn_policy_status='not_required'
             AND COALESCE(q.sworn_requirement_count,0)=0 THEN 'verified'
           WHEN q.personnel_category='sworn_officer'
             AND q.rank_count=1
             AND q.rank_order BETWEEN q.minimum_rank_order AND q.maximum_rank_order
             AND q.sworn_policy_status='required'
             AND q.sworn_requirement_count>0
             AND q.sworn_verified_count=q.sworn_requirement_count THEN 'verified'
           WHEN q.personnel_category='civilian_employee'
             AND q.classification_required>0
             AND q.classification_verified=q.classification_required THEN 'verified'
           ELSE 'qualification_gap'
         END
  FROM qualification_evidence q
  WHERE (q.personnel_category='sworn_officer'
          AND q.position_type IN ('sworn','mixed')
          AND q.rank_count=1
          AND q.rank_order BETWEEN q.minimum_rank_order AND q.maximum_rank_order)
     OR (q.personnel_category='civilian_employee'
          AND q.position_type IN ('civilian','mixed')
          AND q.classification_required>0
          AND q.classification_verified=q.classification_required)
  ORDER BY q.unit_id,q.post_id,q.rank_order NULLS LAST,q.personnel_id;
END
$bp08_assigned_roster_candidates$;

-- 0128 created the earlier candidate projection with a shorter RETURNS TABLE.
-- PostgreSQL cannot change a function's table return shape with CREATE OR REPLACE.
-- Drop this read-only projection before recreating it with BP33 availability fields.
DROP FUNCTION IF EXISTS sw_police.roster_slot_npc_candidates_at_tick(bigint);

CREATE FUNCTION sw_police.roster_slot_npc_candidates_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  unit_id text,
  personnel_id uuid,
  post_id text,
  position_code text,
  substantive_rank_code text,
  rank_order smallint,
  qualification_state text,
  membership_state text,
  employment_id text,
  employment_availability_state text,
  candidate_state text
)
LANGUAGE plpgsql STABLE
AS $bp08_roster_candidate_reader$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 roster candidate reader requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  SELECT plan.roster_plan_id,shift.shift_instance_id,slot.coverage_slot_id,
         slot.slot_ref,shift.unit_id,candidate.personnel_id,candidate.post_id,
         candidate.position_code,candidate.substantive_rank_code,candidate.rank_order,
         candidate.qualification_state,
         'effective_unit_membership'::text,
         availability.employment_id,
         COALESCE(availability.availability_status,'employment_availability_unverified'),
         CASE
           WHEN candidate.qualification_state<>'verified' THEN 'qualification_not_verified'
           WHEN availability.employment_id IS NULL THEN 'employment_availability_unverified'
           WHEN availability.availability_status='on_approved_leave' THEN 'on_approved_leave'
           ELSE 'rank_qualification_membership_availability_fit_only'
         END
  FROM sw_police.duty_roster_plan plan
  JOIN sw_police.duty_shift_instance shift
    ON shift.roster_plan_id=plan.roster_plan_id
   AND shift.shift_state='planned'
   AND shift.start_tick<=p_tick AND p_tick<shift.end_tick
  JOIN sw_police.duty_roster_coverage_slot slot
    ON slot.shift_instance_id=shift.shift_instance_id
  JOIN sw_police.authorised_post post
    ON post.position_id=slot.position_id
   AND sw_police.authorised_post_component_owner_at(post.post_id,p_tick)=shift.unit_id
  JOIN LATERAL sw_police.unit_assigned_post_qualification_candidates_at_tick(p_tick) candidate
    ON candidate.post_id=post.post_id
   AND candidate.unit_id=shift.unit_id
  JOIN sw_police.personnel personnel
    ON personnel.personnel_id=candidate.personnel_id
  LEFT JOIN LATERAL (
    SELECT a.employment_id,a.availability_status
    FROM sw_hr.employment_availability_at_tick(p_tick) a
    WHERE a.person_id=personnel.person_id
      AND a.employment_id='SWPS-EMP-OPENING-'||candidate.personnel_id::text
    ORDER BY a.employment_id
    LIMIT 1
  ) availability ON true
  WHERE plan.lifecycle_state IN ('authorised','published')
    AND plan.effective_from_tick<=p_tick
    AND (plan.effective_to_tick IS NULL OR plan.effective_to_tick>p_tick)
  ORDER BY plan.roster_plan_id,shift.shift_instance_id,slot.slot_ref,
           candidate.rank_order NULLS LAST,candidate.personnel_id;
END
$bp08_roster_candidate_reader$;

REVOKE ALL ON FUNCTION sw_police.unit_assigned_post_qualification_candidates_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.unit_assigned_post_qualification_candidates_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;

COMMENT ON FUNCTION sw_police.roster_slot_npc_candidates_at_tick(bigint) IS
 'Read-only BP08 roster candidate projection from already-appointed effective unit members, not vacancy candidates. Requires current substantive post, unit membership, rank/qualification or civilian classification, and the canonical BP33 police-employment availability record.';

-- BP08 full-shift work/rest compliance projection using authoritative BP33 policy and attendance.
-- Read-only: never creates assignments or treats missing policy/history as compliant.


CREATE FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  employment_id text,
  work_rest_policy_ref text,
  work_rest_policy_version integer,
  work_rest_state text,
  prior_verified_work_ticks bigint,
  minimum_rest_ticks bigint,
  candidate_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_work_rest$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 work/rest readiness requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH candidates AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.personnel_id,c.employment_id,s.start_tick,s.end_tick,s.shift_ref,
           p.person_id
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
    JOIN sw_police.personnel p USING(personnel_id)
  ),
  policy_counts AS (
    SELECT c.shift_instance_id,count(w.work_rest_policy_id) AS policy_count,
           (array_agg(w.work_rest_policy_id ORDER BY w.policy_ref,w.policy_version))[1] AS policy_id
    FROM candidates c
    LEFT JOIN sw_hr.work_rest_policy_version w
      ON w.lifecycle_state='approved'
     AND w.effective_from_tick<=c.start_tick
     AND (w.effective_to_tick IS NULL OR w.effective_to_tick>=c.end_tick)
    GROUP BY c.shift_instance_id
  ),
  evaluated AS (
    SELECT c.*,
           w.policy_ref,w.policy_version,
           w.maximum_consecutive_work_ticks,
           w.minimum_rest_between_shifts_ticks,
           w.rolling_window_ticks,
           w.maximum_work_in_rolling_window_ticks,
           pc.policy_count,
           prior.last_work_end,
           COALESCE(prior.rolling_work_ticks,0)::bigint AS rolling_work_ticks,
           COALESCE(prior.consecutive_work_ticks,0)::bigint AS consecutive_work_ticks,
           prior.history_count
    FROM candidates c
    JOIN policy_counts pc USING(shift_instance_id)
    LEFT JOIN sw_hr.work_rest_policy_version w ON w.work_rest_policy_id=pc.policy_id
    LEFT JOIN LATERAL (
      WITH history AS (
        SELECT a.actual_start_tick AS work_start,a.actual_end_tick AS work_end
        FROM sw_hr.actual_attendance_reference a
        WHERE a.person_id=c.person_id
          AND a.verification_status='verified'
          AND a.attendance_status IN ('present','late','early_departure')
          AND a.actual_start_tick IS NOT NULL
          AND a.actual_end_tick IS NOT NULL
          AND a.recorded_tick<=p_tick
          AND a.actual_start_tick<c.start_tick
      ),
      ordered AS (
        SELECT h.*,
          lag(h.work_end) OVER(ORDER BY h.work_start,h.work_end) AS previous_end
        FROM history h
      ),
      streaks AS (
        SELECT o.*,
          sum(CASE WHEN o.previous_end IS NULL
                     OR o.work_start-o.previous_end>=w.minimum_rest_between_shifts_ticks
                   THEN 1 ELSE 0 END)
            OVER(ORDER BY o.work_start,o.work_end) AS streak_id
        FROM ordered o
      )
      SELECT max(h.work_end) AS last_work_end,
        sum(greatest(0::bigint,least(h.work_end,c.start_tick)-
          greatest(h.work_start,c.start_tick-w.rolling_window_ticks)))::bigint AS rolling_work_ticks,
        sum(h.work_end-h.work_start) FILTER (
          WHERE h.streak_id=(SELECT max(streak_id) FROM streaks)
        )::bigint AS consecutive_work_ticks,
        count(*)::integer AS history_count
      FROM streaks h
    ) prior ON w.work_rest_policy_id IS NOT NULL
  )
  SELECT e.roster_plan_id,e.shift_instance_id,e.coverage_slot_id,e.slot_ref,
         e.personnel_id,e.employment_id,e.policy_ref,e.policy_version,
         CASE
           WHEN e.policy_count=0 THEN 'policy_not_configured'
           WHEN e.policy_count>1 THEN 'policy_ambiguous'
           WHEN e.history_count IS NULL OR e.history_count=0 THEN 'attendance_history_unverified'
           WHEN e.last_work_end>e.start_tick THEN 'prior_work_overlap'
           WHEN e.start_tick-e.last_work_end<e.minimum_rest_between_shifts_ticks THEN 'minimum_rest_not_met'
           WHEN e.rolling_work_ticks+(e.end_tick-e.start_tick)>e.maximum_work_in_rolling_window_ticks THEN 'rolling_work_limit_exceeded'
           WHEN e.consecutive_work_ticks+(e.end_tick-e.start_tick)>e.maximum_consecutive_work_ticks THEN 'consecutive_work_limit_exceeded'
           ELSE 'work_rest_limits_fit_verified_history'
         END,
         e.rolling_work_ticks,
         CASE WHEN e.last_work_end IS NULL THEN NULL ELSE e.start_tick-e.last_work_end END,
         CASE
           WHEN e.policy_count<>1 THEN 'work_rest_blocked'
           WHEN e.history_count IS NULL OR e.history_count=0 THEN 'work_rest_blocked'
           WHEN e.last_work_end>e.start_tick THEN 'work_rest_blocked'
           WHEN e.start_tick-e.last_work_end<e.minimum_rest_between_shifts_ticks THEN 'work_rest_blocked'
           WHEN e.rolling_work_ticks+(e.end_tick-e.start_tick)>e.maximum_work_in_rolling_window_ticks THEN 'work_rest_blocked'
           WHEN e.consecutive_work_ticks+(e.end_tick-e.start_tick)>e.maximum_consecutive_work_ticks THEN 'work_rest_blocked'
           ELSE 'work_rest_limits_fit_verified_history_only'
         END
  FROM evaluated e
  ORDER BY e.roster_plan_id,e.shift_instance_id,e.slot_ref,e.personnel_id;
END
$bp08_work_rest$;

COMMENT ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint) IS
  'Read-only BP08 full-shift work/rest readiness using one approved BP33 policy effective across the entire shift and verified BP33 actual attendance. Fails closed for absent/ambiguous policy or missing verified attendance history. Evaluates minimum inter-shift rest, rolling-window work and consecutive-work streak from verified intervals. Fit is historical-evidence-only, not assignment, full future schedule or legal compliance.';

REVOKE ALL ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;

-- BP08 binds each roster plan to one exact BP33 work/rest policy version.
-- The evaluator consumes that explicit binding; unrelated policies cannot make it ambiguous.


ALTER TABLE sw_police.duty_roster_plan
  ADD COLUMN work_rest_policy_ref text,
  ADD COLUMN work_rest_policy_version integer;

ALTER TABLE sw_police.duty_roster_plan
  ADD CONSTRAINT duty_roster_plan_work_rest_policy_fk
  FOREIGN KEY(work_rest_policy_ref,work_rest_policy_version)
  REFERENCES sw_hr.work_rest_policy_version(policy_ref,policy_version);

CREATE FUNCTION sw_police.guard_roster_plan_work_rest_policy()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08_plan_policy$
BEGIN
  IF NEW.lifecycle_state IN ('authorised','published')
     AND (NEW.work_rest_policy_ref IS NULL OR NEW.work_rest_policy_version IS NULL) THEN
    RAISE EXCEPTION 'authorised or published roster plans require an exact BP33 work/rest policy version';
  END IF;
  IF (NEW.work_rest_policy_ref IS NULL) <> (NEW.work_rest_policy_version IS NULL) THEN
    RAISE EXCEPTION 'BP08 work/rest policy reference and version must be supplied together';
  END IF;
  RETURN NEW;
END
$bp08_plan_policy$;

CREATE TRIGGER duty_roster_plan_work_rest_policy_guard
BEFORE INSERT OR UPDATE OF lifecycle_state,work_rest_policy_ref,work_rest_policy_version
ON sw_police.duty_roster_plan
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_roster_plan_work_rest_policy();

CREATE OR REPLACE FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  employment_id text,
  work_rest_policy_ref text,
  work_rest_policy_version integer,
  work_rest_state text,
  prior_verified_work_ticks bigint,
  minimum_rest_ticks bigint,
  candidate_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_work_rest$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 work/rest readiness requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH candidates AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.personnel_id,c.employment_id,s.start_tick,s.end_tick,s.shift_ref,
           p.person_id,pl.work_rest_policy_ref,pl.work_rest_policy_version
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
    JOIN sw_police.duty_roster_plan pl USING(roster_plan_id)
    JOIN sw_police.personnel p USING(personnel_id)
  ),
  evaluated AS (
    SELECT c.*,
           w.policy_ref,w.policy_version,
           w.maximum_consecutive_work_ticks,
           w.minimum_rest_between_shifts_ticks,
           w.rolling_window_ticks,
           w.maximum_work_in_rolling_window_ticks,
           (w.work_rest_policy_id IS NOT NULL) AS policy_found,
           (w.lifecycle_state='approved'
             AND w.effective_from_tick<=c.start_tick
             AND (w.effective_to_tick IS NULL OR w.effective_to_tick>=c.end_tick)) AS policy_effective,
           prior.last_work_end,
           COALESCE(prior.rolling_work_ticks,0)::bigint AS rolling_work_ticks,
           COALESCE(prior.consecutive_work_ticks,0)::bigint AS consecutive_work_ticks,
           prior.history_count
    FROM candidates c
    LEFT JOIN sw_hr.work_rest_policy_version w
      ON w.policy_ref=c.work_rest_policy_ref
     AND w.policy_version=c.work_rest_policy_version
    LEFT JOIN LATERAL (
      WITH history AS (
        SELECT a.actual_start_tick AS work_start,a.actual_end_tick AS work_end
        FROM sw_hr.actual_attendance_reference a
        WHERE a.person_id=c.person_id
          AND a.verification_status='verified'
          AND a.attendance_status IN ('present','late','early_departure')
          AND a.actual_start_tick IS NOT NULL
          AND a.actual_end_tick IS NOT NULL
          AND a.recorded_tick<=p_tick
          AND a.actual_start_tick<c.start_tick
      ),
      ordered AS (
        SELECT h.*,lag(h.work_end) OVER(ORDER BY h.work_start,h.work_end) AS previous_end
        FROM history h
      ),
      streaks AS (
        SELECT o.*,
          sum(CASE WHEN o.previous_end IS NULL
                     OR o.work_start-o.previous_end>=w.minimum_rest_between_shifts_ticks
                   THEN 1 ELSE 0 END)
            OVER(ORDER BY o.work_start,o.work_end) AS streak_id
        FROM ordered o
      )
      SELECT max(h.work_end) AS last_work_end,
        sum(greatest(0::bigint,least(h.work_end,c.start_tick)-
          greatest(h.work_start,c.start_tick-w.rolling_window_ticks)))::bigint AS rolling_work_ticks,
        sum(h.work_end-h.work_start) FILTER (
          WHERE h.streak_id=(SELECT max(streak_id) FROM streaks)
        )::bigint AS consecutive_work_ticks,
        count(*)::integer AS history_count
      FROM streaks h
    ) prior ON w.work_rest_policy_id IS NOT NULL
  )
  SELECT e.roster_plan_id,e.shift_instance_id,e.coverage_slot_id,e.slot_ref,
         e.personnel_id,e.employment_id,e.work_rest_policy_ref,e.work_rest_policy_version,
         CASE
           WHEN e.work_rest_policy_ref IS NULL THEN 'policy_not_bound_to_roster_plan'
           WHEN NOT e.policy_found THEN 'bound_policy_version_missing'
           WHEN NOT e.policy_effective THEN 'bound_policy_not_approved_or_not_effective_for_full_shift'
           WHEN e.history_count IS NULL OR e.history_count=0 THEN 'attendance_history_unverified'
           WHEN e.last_work_end>e.start_tick THEN 'prior_work_overlap'
           WHEN e.start_tick-e.last_work_end<e.minimum_rest_between_shifts_ticks THEN 'minimum_rest_not_met'
           WHEN e.rolling_work_ticks+(e.end_tick-e.start_tick)>e.maximum_work_in_rolling_window_ticks THEN 'rolling_work_limit_exceeded'
           WHEN e.consecutive_work_ticks+(e.end_tick-e.start_tick)>e.maximum_consecutive_work_ticks THEN 'consecutive_work_limit_exceeded'
           ELSE 'work_rest_limits_fit_verified_history'
         END,
         e.rolling_work_ticks,
         CASE WHEN e.last_work_end IS NULL THEN NULL ELSE e.start_tick-e.last_work_end END,
         CASE
           WHEN e.work_rest_policy_ref IS NULL OR NOT e.policy_found OR NOT e.policy_effective
             THEN 'work_rest_blocked'
           WHEN e.history_count IS NULL OR e.history_count=0 THEN 'work_rest_blocked'
           WHEN e.last_work_end>e.start_tick THEN 'work_rest_blocked'
           WHEN e.start_tick-e.last_work_end<e.minimum_rest_between_shifts_ticks THEN 'work_rest_blocked'
           WHEN e.rolling_work_ticks+(e.end_tick-e.start_tick)>e.maximum_work_in_rolling_window_ticks THEN 'work_rest_blocked'
           WHEN e.consecutive_work_ticks+(e.end_tick-e.start_tick)>e.maximum_consecutive_work_ticks THEN 'work_rest_blocked'
           ELSE 'work_rest_limits_fit_verified_history_only'
         END
  FROM evaluated e
  ORDER BY e.roster_plan_id,e.shift_instance_id,e.slot_ref,e.personnel_id;
END
$bp08_work_rest$;

COMMENT ON COLUMN sw_police.duty_roster_plan.work_rest_policy_ref IS
  'Exact BP33 work/rest policy reference selected for this roster plan; never inferred from unrelated active policies.';
COMMENT ON COLUMN sw_police.duty_roster_plan.work_rest_policy_version IS
  'Exact immutable BP33 work/rest policy version selected for this roster plan.';
COMMENT ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint) IS
  'BP08 read-only full-shift work/rest readiness. Uses only the exact BP33 policy version bound to the roster plan, requires it approved and effective for the whole shift, and fails closed for missing binding or verified attendance history.';

-- BP08 full-shift leave and employment-episode coverage, sourced from BP33.
-- Leave overlap is interval-based; endpoint snapshots are deliberately not used.


CREATE FUNCTION sw_police.roster_slot_leave_coverage_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  employment_id text,
  shift_start_tick bigint,
  shift_end_tick bigint,
  leave_coverage_state text,
  conflicting_leave_refs text[],
  candidate_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_leave_coverage$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 leave coverage requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH candidate_shifts AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.personnel_id,c.employment_id,s.start_tick,s.end_tick,
           p.person_id
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
    JOIN sw_police.personnel p USING(personnel_id)
  ),
  coverage AS (
    SELECT c.*,
      e.employment_status,e.effective_from_tick AS employment_from_tick,
      e.effective_to_tick AS employment_to_tick,
      COALESCE(l.conflicting_leave_refs,ARRAY[]::text[]) AS leave_refs
    FROM candidate_shifts c
    LEFT JOIN sw_hr.employment e ON e.employment_id=c.employment_id
    LEFT JOIN LATERAL (
      SELECT array_agg(d.leave_ref ORDER BY d.effective_from_tick,d.leave_ref) AS conflicting_leave_refs
      FROM sw_hr.leave_decision d
      LEFT JOIN LATERAL (
        SELECT min(x.effective_tick) AS cancelled_from_tick
        FROM sw_hr.leave_cancellation_event x
        WHERE x.leave_ref=d.leave_ref
      ) cancellation ON true
      WHERE d.employment_id=c.employment_id
        AND d.decision_status='approved'
        AND d.effective_from_tick<c.end_tick
        AND LEAST(d.effective_to_tick,COALESCE(cancellation.cancelled_from_tick,d.effective_to_tick))>c.start_tick
    ) l ON true
  )
  SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
         c.personnel_id,c.employment_id,c.start_tick,c.end_tick,
         CASE
           WHEN c.employment_status IS DISTINCT FROM 'active'
             OR c.employment_from_tick IS NULL
             OR c.employment_from_tick>c.start_tick
             OR (c.employment_to_tick IS NOT NULL AND c.employment_to_tick<c.end_tick)
             THEN 'employment_episode_does_not_cover_full_shift'
           WHEN cardinality(c.leave_refs)>0 THEN 'approved_leave_overlaps_shift'
           ELSE 'no_approved_leave_overlap_full_shift'
         END,
         c.leave_refs,
         CASE
           WHEN c.employment_status IS DISTINCT FROM 'active'
             OR c.employment_from_tick IS NULL
             OR c.employment_from_tick>c.start_tick
             OR (c.employment_to_tick IS NOT NULL AND c.employment_to_tick<c.end_tick)
             THEN 'leave_coverage_blocked'
           WHEN cardinality(c.leave_refs)>0 THEN 'leave_coverage_blocked'
           ELSE 'leave_coverage_verified_for_recorded_leave'
         END
  FROM coverage c
  ORDER BY c.roster_plan_id,c.shift_instance_id,c.slot_ref,c.personnel_id;
END
$bp08_leave_coverage$;

COMMENT ON FUNCTION sw_police.roster_slot_leave_coverage_at_tick(bigint) IS
  'Read-only BP08 full-shift leave coverage. Uses BP33 approved leave intervals and cancellation effective ticks, tests interval overlap across the entire shift, and verifies the employment episode covers the full shift. Does not infer leave from endpoint snapshots or create assignments.';

REVOKE ALL ON FUNCTION sw_police.roster_slot_leave_coverage_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_leave_coverage_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;

-- BP08 consolidated roster eligibility: one read-only decision across existing authoritative gates.
-- Also makes BP33 leave cancellation visibility historical at the requested simulation tick.


CREATE OR REPLACE FUNCTION sw_police.roster_slot_leave_coverage_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  employment_id text,
  shift_start_tick bigint,
  shift_end_tick bigint,
  leave_coverage_state text,
  conflicting_leave_refs text[],
  candidate_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_leave_coverage$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 leave coverage requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH candidate_shifts AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.personnel_id,c.employment_id,s.start_tick,s.end_tick
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
  ),
  coverage AS (
    SELECT c.*,
      e.employment_status,e.effective_from_tick AS employment_from_tick,
      e.effective_to_tick AS employment_to_tick,
      COALESCE(l.conflicting_leave_refs,ARRAY[]::text[]) AS leave_refs
    FROM candidate_shifts c
    LEFT JOIN sw_hr.employment e ON e.employment_id=c.employment_id
    LEFT JOIN LATERAL (
      SELECT array_agg(d.leave_ref ORDER BY d.effective_from_tick,d.leave_ref) AS conflicting_leave_refs
      FROM sw_hr.leave_decision d
      LEFT JOIN LATERAL (
        SELECT min(x.effective_tick) AS cancelled_from_tick
        FROM sw_hr.leave_cancellation_event x
        JOIN sw_core.simulation_event recorded ON recorded.event_id=x.event_id
        WHERE x.leave_ref=d.leave_ref AND recorded.world_tick<=p_tick
      ) cancellation ON true
      WHERE d.employment_id=c.employment_id
        AND d.decision_status='approved'
        AND d.decision_tick<=p_tick
        AND d.effective_from_tick<c.end_tick
        AND LEAST(d.effective_to_tick,COALESCE(cancellation.cancelled_from_tick,d.effective_to_tick))>c.start_tick
    ) l ON true
  )
  SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
         c.personnel_id,c.employment_id,c.start_tick,c.end_tick,
         CASE
           WHEN c.employment_status IS DISTINCT FROM 'active'
             OR c.employment_from_tick IS NULL
             OR c.employment_from_tick>c.start_tick
             OR (c.employment_to_tick IS NOT NULL AND c.employment_to_tick<c.end_tick)
             THEN 'employment_episode_does_not_cover_full_shift'
           WHEN cardinality(c.leave_refs)>0 THEN 'approved_leave_overlaps_shift'
           ELSE 'no_approved_leave_overlap_full_shift'
         END,
         c.leave_refs,
         CASE
           WHEN c.employment_status IS DISTINCT FROM 'active'
             OR c.employment_from_tick IS NULL
             OR c.employment_from_tick>c.start_tick
             OR (c.employment_to_tick IS NOT NULL AND c.employment_to_tick<c.end_tick)
             THEN 'leave_coverage_blocked'
           WHEN cardinality(c.leave_refs)>0 THEN 'leave_coverage_blocked'
           ELSE 'leave_coverage_verified_for_recorded_leave'
         END
  FROM coverage c
  ORDER BY c.roster_plan_id,c.shift_instance_id,c.slot_ref,c.personnel_id;
END
$bp08_leave_coverage$;

CREATE FUNCTION sw_police.roster_slot_eligibility_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  unit_id text,
  personnel_id uuid,
  employment_id text,
  qualification_state text,
  membership_state text,
  employment_availability_state text,
  leave_coverage_state text,
  conflicting_leave_refs text[],
  work_rest_state text,
  eligibility_state text,
  blocker_codes text[]
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08_roster_eligibility$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 roster eligibility requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH evaluated AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.unit_id,c.personnel_id,c.employment_id,c.qualification_state,
           c.membership_state,c.employment_availability_state,c.candidate_state,
           leave.leave_coverage_state,leave.conflicting_leave_refs,
           work.work_rest_state,work.candidate_state AS work_rest_candidate_state
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    LEFT JOIN sw_police.roster_slot_leave_coverage_at_tick(p_tick) leave
      ON leave.roster_plan_id=c.roster_plan_id
     AND leave.shift_instance_id=c.shift_instance_id
     AND leave.coverage_slot_id=c.coverage_slot_id
     AND leave.personnel_id=c.personnel_id
    LEFT JOIN sw_police.roster_slot_work_rest_readiness_at_tick(p_tick) work
      ON work.roster_plan_id=c.roster_plan_id
     AND work.shift_instance_id=c.shift_instance_id
     AND work.coverage_slot_id=c.coverage_slot_id
     AND work.personnel_id=c.personnel_id
  ),
  classified AS (
    SELECT e.*,
      array_remove(ARRAY[
        CASE WHEN e.candidate_state<>'rank_qualification_membership_availability_fit_only'
          THEN 'base_candidate_gate:'||e.candidate_state END,
        CASE WHEN e.leave_coverage_state IS NULL
          THEN 'leave_coverage_unavailable'
          WHEN e.leave_coverage_state<>'no_approved_leave_overlap_full_shift'
          THEN 'leave:'||e.leave_coverage_state END,
        CASE WHEN e.work_rest_state IS NULL
          THEN 'work_rest_evaluation_unavailable'
          WHEN e.work_rest_state<>'work_rest_limits_fit_verified_history'
          THEN 'work_rest:'||e.work_rest_state END
      ],NULL)::text[] AS blockers
    FROM evaluated e
  )
  SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
         c.unit_id,c.personnel_id,c.employment_id,c.qualification_state,
         c.membership_state,c.employment_availability_state,
         c.leave_coverage_state,c.conflicting_leave_refs,c.work_rest_state,
         CASE WHEN cardinality(c.blockers)=0
           THEN 'eligible_for_controlled_assignment_only'
           ELSE 'blocked' END,
         c.blockers
  FROM classified c
  ORDER BY c.roster_plan_id,c.shift_instance_id,c.slot_ref,c.personnel_id;
END
$bp08_roster_eligibility$;

COMMENT ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint) IS
  'Consolidated read-only BP08 NPC roster eligibility projection. Requires verified qualification, effective unit membership, BP33 employment availability, full-shift BP33 leave coverage and BP33 work/rest fit on verified attendance history. A fit is eligibility for a subsequent controlled assignment decision only; it is not an assignment, authorisation, publication or deployment.';

REVOKE ALL ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint)
  TO sw_game_readonly,sw_game_command;

-- Tick-zero first-shift rest baseline: no prior work is recorded because
-- the BP06/BP33 opening employment begins at tick zero. No attendance is invented.


CREATE OR REPLACE FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  personnel_id uuid,
  employment_id text,
  work_rest_policy_ref text,
  work_rest_policy_version integer,
  work_rest_state text,
  prior_verified_work_ticks bigint,
  minimum_rest_ticks bigint,
  candidate_state text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr
AS $bp08_work_rest$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 work/rest readiness requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH candidates AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.personnel_id,c.employment_id,s.start_tick,s.end_tick,s.shift_ref,
           p.person_id,employment.effective_from_tick AS employment_from_tick,
           employment.recorded_tick AS employment_recorded_tick,
           plan.work_rest_policy_ref,plan.work_rest_policy_version
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    JOIN sw_police.duty_shift_instance s USING(shift_instance_id)
    JOIN sw_police.duty_roster_plan plan ON plan.roster_plan_id=c.roster_plan_id
    JOIN sw_police.personnel p USING(personnel_id)
    JOIN sw_hr.employment employment ON employment.employment_id=c.employment_id
  ),
  policy_counts AS (
    SELECT c.shift_instance_id,count(DISTINCT w.work_rest_policy_id) AS policy_count,
           (array_agg(DISTINCT w.work_rest_policy_id ORDER BY w.work_rest_policy_id))[1] AS policy_id
    FROM candidates c
    LEFT JOIN sw_hr.work_rest_policy_version w
      ON w.policy_ref=c.work_rest_policy_ref
     AND w.policy_version=c.work_rest_policy_version
     AND w.lifecycle_state='approved'
     AND w.effective_from_tick<=c.start_tick
     AND (w.effective_to_tick IS NULL OR w.effective_to_tick>=c.end_tick)
    GROUP BY c.shift_instance_id
  ),
  evaluated AS (
    SELECT c.*,
           w.policy_ref,w.policy_version,
           w.maximum_consecutive_work_ticks,
           w.minimum_rest_between_shifts_ticks,
           w.rolling_window_ticks,
           w.maximum_work_in_rolling_window_ticks,
           pc.policy_count,
           prior.last_work_end,
           COALESCE(prior.rolling_work_ticks,0)::bigint AS rolling_work_ticks,
           COALESCE(prior.consecutive_work_ticks,0)::bigint AS consecutive_work_ticks,
           prior.history_count,
           (p_tick=0 AND c.start_tick=0
             AND c.employment_from_tick=0 AND c.employment_recorded_tick=0
             AND COALESCE(prior.history_count,0)=0
             AND NOT EXISTS (
               SELECT 1 FROM sw_hr.actual_attendance_reference prior_attendance
               WHERE prior_attendance.person_id=c.person_id
                 AND prior_attendance.actual_start_tick IS NOT NULL
                 AND prior_attendance.actual_start_tick<c.start_tick
             )) AS opening_baseline
    FROM candidates c
    JOIN policy_counts pc USING(shift_instance_id)
    LEFT JOIN sw_hr.work_rest_policy_version w ON w.work_rest_policy_id=pc.policy_id
    LEFT JOIN LATERAL (
      WITH history AS (
        SELECT a.actual_start_tick AS work_start,a.actual_end_tick AS work_end
        FROM sw_hr.actual_attendance_reference a
        WHERE a.person_id=c.person_id
          AND a.verification_status='verified'
          AND a.attendance_status IN ('present','late','early_departure')
          AND a.actual_start_tick IS NOT NULL
          AND a.actual_end_tick IS NOT NULL
          AND a.recorded_tick<=p_tick
          AND a.actual_start_tick<c.start_tick
      ),
      ordered AS (
        SELECT h.*,
          lag(h.work_end) OVER(ORDER BY h.work_start,h.work_end) AS previous_end
        FROM history h
      ),
      streaks AS (
        SELECT o.*,
          sum(CASE WHEN o.previous_end IS NULL
                     OR o.work_start-o.previous_end>=w.minimum_rest_between_shifts_ticks
                   THEN 1 ELSE 0 END)
            OVER(ORDER BY o.work_start,o.work_end) AS streak_id
        FROM ordered o
      )
      SELECT max(h.work_end) AS last_work_end,
        sum(greatest(0::bigint,least(h.work_end,c.start_tick)-
          greatest(h.work_start,c.start_tick-w.rolling_window_ticks)))::bigint AS rolling_work_ticks,
        sum(h.work_end-h.work_start) FILTER (
          WHERE h.streak_id=(SELECT max(streak_id) FROM streaks)
        )::bigint AS consecutive_work_ticks,
        count(*)::integer AS history_count
      FROM streaks h
    ) prior ON w.work_rest_policy_id IS NOT NULL
  )
  SELECT e.roster_plan_id,e.shift_instance_id,e.coverage_slot_id,e.slot_ref,
         e.personnel_id,e.employment_id,e.policy_ref,e.policy_version,
         CASE
           WHEN e.policy_count=0 THEN 'policy_not_configured'
           WHEN e.policy_count>1 THEN 'policy_ambiguous'
           WHEN e.history_count IS NULL OR e.history_count=0 THEN
             CASE WHEN e.opening_baseline THEN 'opening_baseline_no_prior_work'
                  ELSE 'attendance_history_unverified' END
           WHEN e.last_work_end>e.start_tick THEN 'prior_work_overlap'
           WHEN e.start_tick-e.last_work_end<e.minimum_rest_between_shifts_ticks THEN 'minimum_rest_not_met'
           WHEN e.rolling_work_ticks+(e.end_tick-e.start_tick)>e.maximum_work_in_rolling_window_ticks THEN 'rolling_work_limit_exceeded'
           WHEN e.consecutive_work_ticks+(e.end_tick-e.start_tick)>e.maximum_consecutive_work_ticks THEN 'consecutive_work_limit_exceeded'
           ELSE 'work_rest_limits_fit_verified_history'
         END,
         e.rolling_work_ticks,
         CASE WHEN e.last_work_end IS NULL THEN NULL ELSE e.start_tick-e.last_work_end END,
         CASE
           WHEN e.policy_count<>1 THEN 'work_rest_blocked'
           WHEN e.history_count IS NULL OR e.history_count=0 THEN
             CASE WHEN e.opening_baseline THEN 'opening_baseline_no_prior_work'
                  ELSE 'work_rest_blocked' END
           WHEN e.last_work_end>e.start_tick THEN 'work_rest_blocked'
           WHEN e.start_tick-e.last_work_end<e.minimum_rest_between_shifts_ticks THEN 'work_rest_blocked'
           WHEN e.rolling_work_ticks+(e.end_tick-e.start_tick)>e.maximum_work_in_rolling_window_ticks THEN 'work_rest_blocked'
           WHEN e.consecutive_work_ticks+(e.end_tick-e.start_tick)>e.maximum_consecutive_work_ticks THEN 'work_rest_blocked'
           ELSE 'work_rest_limits_fit_verified_history_only'
         END
  FROM evaluated e
  ORDER BY e.roster_plan_id,e.shift_instance_id,e.slot_ref,e.personnel_id;
END
$bp08_work_rest$;


CREATE OR REPLACE FUNCTION sw_police.roster_slot_eligibility_at_tick(p_tick bigint)
RETURNS TABLE (
  roster_plan_id uuid,
  shift_instance_id uuid,
  coverage_slot_id uuid,
  slot_ref text,
  unit_id text,
  personnel_id uuid,
  employment_id text,
  qualification_state text,
  membership_state text,
  employment_availability_state text,
  leave_coverage_state text,
  conflicting_leave_refs text[],
  work_rest_state text,
  eligibility_state text,
  blocker_codes text[]
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08_roster_eligibility$
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP08 roster eligibility requires a non-negative simulation tick';
  END IF;

  RETURN QUERY
  WITH evaluated AS (
    SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
           c.unit_id,c.personnel_id,c.employment_id,c.qualification_state,
           c.membership_state,c.employment_availability_state,c.candidate_state,
           leave.leave_coverage_state,leave.conflicting_leave_refs,
           work.work_rest_state,work.candidate_state AS work_rest_candidate_state
    FROM sw_police.roster_slot_npc_candidates_at_tick(p_tick) c
    LEFT JOIN sw_police.roster_slot_leave_coverage_at_tick(p_tick) leave
      ON leave.roster_plan_id=c.roster_plan_id
     AND leave.shift_instance_id=c.shift_instance_id
     AND leave.coverage_slot_id=c.coverage_slot_id
     AND leave.personnel_id=c.personnel_id
    LEFT JOIN sw_police.roster_slot_work_rest_readiness_at_tick(p_tick) work
      ON work.roster_plan_id=c.roster_plan_id
     AND work.shift_instance_id=c.shift_instance_id
     AND work.coverage_slot_id=c.coverage_slot_id
     AND work.personnel_id=c.personnel_id
  ),
  classified AS (
    SELECT e.*,
      array_remove(ARRAY[
        CASE WHEN e.candidate_state<>'rank_qualification_membership_availability_fit_only'
          THEN 'base_candidate_gate:'||e.candidate_state END,
        CASE WHEN e.leave_coverage_state IS NULL
          THEN 'leave_coverage_unavailable'
          WHEN e.leave_coverage_state<>'no_approved_leave_overlap_full_shift'
          THEN 'leave:'||e.leave_coverage_state END,
        CASE WHEN e.work_rest_state IS NULL
          THEN 'work_rest_evaluation_unavailable'
          WHEN e.work_rest_state NOT IN ('work_rest_limits_fit_verified_history','opening_baseline_no_prior_work')
          THEN 'work_rest:'||e.work_rest_state END
      ],NULL)::text[] AS blockers
    FROM evaluated e
  )
  SELECT c.roster_plan_id,c.shift_instance_id,c.coverage_slot_id,c.slot_ref,
         c.unit_id,c.personnel_id,c.employment_id,c.qualification_state,
         c.membership_state,c.employment_availability_state,
         c.leave_coverage_state,c.conflicting_leave_refs,c.work_rest_state,
         CASE WHEN cardinality(c.blockers)=0
           THEN 'eligible_for_controlled_assignment_only'
           ELSE 'blocked' END,
         c.blockers
  FROM classified c
  ORDER BY c.roster_plan_id,c.shift_instance_id,c.slot_ref,c.personnel_id;
END
$bp08_roster_eligibility$;


COMMENT ON FUNCTION sw_police.roster_slot_work_rest_readiness_at_tick(bigint) IS
 'Read-only BP08 full-shift work/rest readiness. Requires one approved BP33 policy across the shift and verified prior attendance, except the opening tick-zero first shift where active BP33 employment starts at tick zero and no prior attendance exists. The opening exception records no prior work; it does not fabricate attendance.';

COMMENT ON FUNCTION sw_police.roster_slot_eligibility_at_tick(bigint) IS
 'Consolidated read-only BP08/BP33 eligibility. Requires rank/qualification, unit membership, employment availability, full-shift leave coverage and work/rest compliance. The only no-history exception is the tick-zero first opening shift for employment commencing at tick zero.';
COMMIT;
