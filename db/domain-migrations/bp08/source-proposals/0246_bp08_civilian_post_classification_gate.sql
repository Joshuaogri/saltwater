-- BP08/BP06 civilian post classification gate.
-- Civilian employee category alone is not proof of suitability for a specific job.
-- This catalogues the six approved BP05 civilian position families and requires an
-- effective personnel classification before a civilian substantive post appointment.
-- No individual classifications are seeded or inferred by this proposal.
BEGIN;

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
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core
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
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'established'
     OR v_personnel.personnel_category<>'civilian_employee' THEN
    RAISE EXCEPTION 'civilian classification requires active established BP06 civilian employee';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_personnel.person_id) THEN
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

COMMIT;
