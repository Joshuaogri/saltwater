-- BP31 minimum professional-standards owner interface.
-- Narrow closeout slice: NPC complaint, allegation, screened investigator assignment,
-- reasoned allegation-specific final finding, and read-only downstream reference.
-- Reuses BP03 identities, BP06 personnel/supervision, BP35 simulation events and BP37 time.
-- No parallel identity, evidence, personnel, career, disciplinary or authentication ledger.
BEGIN;

DO $bp31_preflight$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regclass('sw_core.event_type') IS NULL
     OR to_regclass('sw_police.personnel') IS NULL
     OR to_regclass('sw_police.personnel_service_engagement') IS NULL
     OR to_regclass('sw_police.personnel_supervision_link') IS NULL THEN
    RAISE EXCEPTION 'BP31 requires canonical BP03 identity, runtime/event and BP06 personnel/supervision contracts';
  END IF;
  -- The guarded runner creates the owner-controlled schema before applying this file.
  -- Reconcile only an existing domain relation; schema existence is expected here.
  IF to_regclass('sw_professional_standards.matter') IS NOT NULL THEN
    RAISE EXCEPTION 'BP31 relations already exist; reconcile before applying proposal 0110';
  END IF;
END
$bp31_preflight$;

-- The guarded BP31 runner creates this schema with sw_professional_standards_owner as owner.
GRANT USAGE ON SCHEMA sw_professional_standards TO sw_game_command,sw_game_readonly;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PS_MATTER_RECORDED','A professional-standards complaint or referral was received'),
 ('PS_ALLEGATION_RECORDED','An allegation was recorded within a professional-standards matter'),
 ('PS_INVESTIGATOR_ASSIGNED','A conflict-screened investigator was assigned to a professional-standards matter'),
 ('PS_FINDING_RECORDED','A reasoned final finding was recorded for an individual allegation')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_professional_standards.matter (
  matter_id text PRIMARY KEY CHECK(length(btrim(matter_id)) BETWEEN 3 AND 80),
  matter_type text NOT NULL CHECK(matter_type IN ('public_complaint','internal_referral')),
  intake_channel text NOT NULL CHECK(intake_channel IN
    ('public_text','in_person','written','internal_referral')),
  complainant_person_id integer REFERENCES sw_people.person(person_id),
  received_by_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  initial_account text NOT NULL CHECK(length(btrim(initial_account)) BETWEEN 10 AND 4000),
  received_tick bigint NOT NULL CHECK(received_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE TABLE sw_professional_standards.allegation (
  allegation_id text PRIMARY KEY CHECK(length(btrim(allegation_id)) BETWEEN 3 AND 80),
  matter_id text NOT NULL REFERENCES sw_professional_standards.matter(matter_id),
  subject_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  allegation_code text NOT NULL CHECK(allegation_code ~ '^[A-Z][A-Z0-9_]{1,63}$'),
  allegation_summary text NOT NULL CHECK(length(btrim(allegation_summary)) BETWEEN 10 AND 2000),
  recorded_by_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX ps_allegation_matter_idx
  ON sw_professional_standards.allegation(matter_id,allegation_id);

CREATE TABLE sw_professional_standards.investigator_assignment (
  assignment_id text PRIMARY KEY CHECK(length(btrim(assignment_id)) BETWEEN 3 AND 80),
  matter_id text NOT NULL UNIQUE REFERENCES sw_professional_standards.matter(matter_id),
  investigator_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  screened_by_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  competence_ref text NOT NULL CHECK(competence_ref LIKE 'BP32:%'),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  conflict_scope text NOT NULL DEFAULT
    'same-matter participants and active BP06 supervision links',
  screening_rationale text NOT NULL CHECK(length(btrim(screening_rationale)) BETWEEN 20 AND 1000),
  assigned_tick bigint NOT NULL CHECK(assigned_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(investigator_person_id<>screened_by_person_id)
);

CREATE TABLE sw_professional_standards.final_finding (
  finding_id text PRIMARY KEY CHECK(length(btrim(finding_id)) BETWEEN 3 AND 80),
  allegation_id text NOT NULL UNIQUE REFERENCES sw_professional_standards.allegation(allegation_id),
  decision_maker_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  standard_ref text NOT NULL CHECK(length(btrim(standard_ref)) BETWEEN 3 AND 160),
  issues_determined text NOT NULL CHECK(length(btrim(issues_determined)) BETWEEN 20 AND 2000),
  supporting_source_refs jsonb NOT NULL CHECK(jsonb_typeof(supporting_source_refs)='array'
    AND jsonb_array_length(supporting_source_refs)>0),
  contradicting_source_refs jsonb NOT NULL CHECK(jsonb_typeof(contradicting_source_refs)='array'
    AND jsonb_array_length(contradicting_source_refs)>0),
  reliability_assessment text NOT NULL CHECK(length(btrim(reliability_assessment)) BETWEEN 30 AND 2000),
  accepted_facts jsonb NOT NULL CHECK(jsonb_typeof(accepted_facts)='array'),
  rejected_facts jsonb NOT NULL CHECK(jsonb_typeof(rejected_facts)='array'),
  unresolved_facts jsonb NOT NULL CHECK(jsonb_typeof(unresolved_facts)='array'),
  rationale text NOT NULL CHECK(length(btrim(rationale)) BETWEEN 40 AND 4000),
  outcome text NOT NULL CHECK(outcome IN
    ('substantiated','partly_substantiated','not_substantiated','inconclusive',
     'unable_to_determine','withdrawn','no_finding_jurisdiction')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  review_route text NOT NULL CHECK(length(btrim(review_route)) BETWEEN 5 AND 500),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX ps_finding_allegation_idx
  ON sw_professional_standards.final_finding(allegation_id,effective_tick);

CREATE FUNCTION sw_professional_standards.reject_record_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_professional_standards
AS $bp31_immutable$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new authorised process event',TG_TABLE_NAME;
END
$bp31_immutable$;

CREATE FUNCTION sw_professional_standards.reject_record_truncate()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_professional_standards
AS $bp31_truncate$
BEGIN
  RAISE EXCEPTION '% cannot be truncated',TG_TABLE_NAME;
END
$bp31_truncate$;

DO $bp31_triggers$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['matter','allegation','investigator_assignment','final_finding'] LOOP
    EXECUTE format('CREATE TRIGGER %I_immutable BEFORE UPDATE OR DELETE ON sw_professional_standards.%I FOR EACH ROW EXECUTE FUNCTION sw_professional_standards.reject_record_mutation()',t,t);
    EXECUTE format('CREATE TRIGGER %I_no_truncate BEFORE TRUNCATE ON sw_professional_standards.%I FOR EACH STATEMENT EXECUTE FUNCTION sw_professional_standards.reject_record_truncate()',t,t);
  END LOOP;
END
$bp31_triggers$;

CREATE FUNCTION sw_professional_standards.record_matter(
  p_matter_id text,p_matter_type text,p_intake_channel text,
  p_complainant_person_id integer,p_received_by_person_id integer,
  p_initial_account text,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_professional_standards,sw_people,sw_runtime,sw_core
AS $bp31_matter$
DECLARE v_tick bigint; v_event bigint; v_old sw_professional_standards.matter%ROWTYPE;
BEGIN
  IF p_matter_id IS NULL OR length(btrim(p_matter_id)) NOT BETWEEN 3 AND 80
     OR p_matter_type NOT IN ('public_complaint','internal_referral')
     OR p_intake_channel NOT IN ('public_text','in_person','written','internal_referral')
     OR p_received_by_person_id IS NULL
     OR length(btrim(coalesce(p_initial_account,''))) NOT BETWEEN 10 AND 4000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'invalid BP31 matter intake request';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP31:MATTER:'||p_matter_id,0));
  SELECT * INTO v_old FROM sw_professional_standards.matter WHERE matter_id=p_matter_id;
  IF FOUND THEN
    IF ROW(v_old.matter_type,v_old.intake_channel,v_old.complainant_person_id,
           v_old.received_by_person_id,v_old.initial_account,v_old.source_ref)
       IS DISTINCT FROM
       ROW(p_matter_type,p_intake_channel,p_complainant_person_id,
           p_received_by_person_id,p_initial_account,p_source_ref) THEN
      RAISE EXCEPTION 'BP31 matter idempotency conflict';
    END IF;
    RETURN p_matter_id;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_people.person WHERE person_id=p_received_by_person_id)
     OR (p_complainant_person_id IS NOT NULL AND NOT EXISTS(
       SELECT 1 FROM sw_people.person WHERE person_id=p_complainant_person_id)) THEN
    RAISE EXCEPTION 'BP31 intake participants must be canonical BP03 persons';
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'professional_standards_matter',NULL,p_source_ref,
    jsonb_build_object('matter_id',p_matter_id,'matter_type',p_matter_type,
      'intake_channel',p_intake_channel,'received_by_person_id',p_received_by_person_id),
    'BP31:MATTER:'||p_matter_id
    FROM sw_core.event_type WHERE event_code='PS_MATTER_RECORDED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP31 matter event type is missing'; END IF;
  INSERT INTO sw_professional_standards.matter(
    matter_id,matter_type,intake_channel,complainant_person_id,received_by_person_id,
    initial_account,received_tick,source_ref,event_id
  ) VALUES(p_matter_id,p_matter_type,p_intake_channel,p_complainant_person_id,
    p_received_by_person_id,p_initial_account,v_tick,p_source_ref,v_event);
  RETURN p_matter_id;
END
$bp31_matter$;

CREATE FUNCTION sw_professional_standards.record_allegation(
  p_allegation_id text,p_matter_id text,p_subject_person_id integer,
  p_allegation_code text,p_allegation_summary text,p_recorded_by_person_id integer,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_professional_standards,sw_people,sw_runtime,sw_core
AS $bp31_allegation$
DECLARE v_tick bigint; v_event bigint; v_old sw_professional_standards.allegation%ROWTYPE;
BEGIN
  IF p_allegation_id IS NULL OR length(btrim(p_allegation_id)) NOT BETWEEN 3 AND 80
     OR p_matter_id IS NULL OR p_subject_person_id IS NULL
     OR p_allegation_code IS NULL OR p_allegation_code !~ '^[A-Z][A-Z0-9_]{1,63}$'
     OR length(btrim(coalesce(p_allegation_summary,''))) NOT BETWEEN 10 AND 2000
     OR p_recorded_by_person_id IS NULL
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'invalid BP31 allegation request';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP31:ALLEGATION:'||p_allegation_id,0));
  SELECT * INTO v_old FROM sw_professional_standards.allegation WHERE allegation_id=p_allegation_id;
  IF FOUND THEN
    IF ROW(v_old.matter_id,v_old.subject_person_id,v_old.allegation_code,
           v_old.allegation_summary,v_old.recorded_by_person_id,v_old.source_ref)
       IS DISTINCT FROM
       ROW(p_matter_id,p_subject_person_id,p_allegation_code,
           p_allegation_summary,p_recorded_by_person_id,p_source_ref) THEN
      RAISE EXCEPTION 'BP31 allegation idempotency conflict';
    END IF;
    RETURN p_allegation_id;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_professional_standards.matter WHERE matter_id=p_matter_id)
     OR NOT EXISTS(SELECT 1 FROM sw_people.person WHERE person_id=p_subject_person_id)
     OR NOT EXISTS(SELECT 1 FROM sw_people.person WHERE person_id=p_recorded_by_person_id) THEN
    RAISE EXCEPTION 'BP31 allegation requires an existing matter and canonical BP03 persons';
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'professional_standards_allegation',p_subject_person_id,p_source_ref,
    jsonb_build_object('matter_id',p_matter_id,'allegation_id',p_allegation_id,
      'allegation_code',p_allegation_code),
    'BP31:ALLEGATION:'||p_allegation_id
    FROM sw_core.event_type WHERE event_code='PS_ALLEGATION_RECORDED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP31 allegation event type is missing'; END IF;
  INSERT INTO sw_professional_standards.allegation(
    allegation_id,matter_id,subject_person_id,allegation_code,allegation_summary,
    recorded_by_person_id,recorded_tick,source_ref,event_id
  ) VALUES(p_allegation_id,p_matter_id,p_subject_person_id,p_allegation_code,
    p_allegation_summary,p_recorded_by_person_id,v_tick,p_source_ref,v_event);
  RETURN p_allegation_id;
END
$bp31_allegation$;

CREATE FUNCTION sw_professional_standards.has_supervision_conflict(
  p_actor_person_id integer,p_other_person_id integer,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_professional_standards,sw_police
AS $bp31_conflict$
  SELECT EXISTS(
    SELECT 1
    FROM sw_police.personnel_supervision_link l
    JOIN sw_police.personnel supervisor ON supervisor.personnel_id=l.supervisor_personnel_id
    JOIN sw_police.personnel supervisee ON supervisee.personnel_id=l.supervisee_personnel_id
    WHERE l.effective_from_tick<=p_tick
      AND (l.effective_to_tick IS NULL OR l.effective_to_tick>=p_tick)
      AND ((supervisor.person_id=p_actor_person_id AND supervisee.person_id=p_other_person_id)
        OR (supervisor.person_id=p_other_person_id AND supervisee.person_id=p_actor_person_id))
  )
$bp31_conflict$;

CREATE FUNCTION sw_professional_standards.assign_investigator(
  p_assignment_id text,p_matter_id text,p_investigator_person_id integer,
  p_screened_by_person_id integer,p_competence_ref text,p_authority_ref text,
  p_screening_rationale text,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_professional_standards,sw_people,sw_police,sw_runtime,sw_core
AS $bp31_assignment$
DECLARE
  v_tick bigint; v_event bigint; v_matter sw_professional_standards.matter%ROWTYPE;
  v_old sw_professional_standards.investigator_assignment%ROWTYPE;
BEGIN
  IF p_assignment_id IS NULL OR length(btrim(p_assignment_id)) NOT BETWEEN 3 AND 80
     OR p_matter_id IS NULL OR p_investigator_person_id IS NULL OR p_screened_by_person_id IS NULL
     OR p_investigator_person_id=p_screened_by_person_id
     OR length(btrim(coalesce(p_competence_ref,''))) NOT BETWEEN 5 AND 200
     OR p_competence_ref NOT LIKE 'BP32:%'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_screening_rationale,''))) NOT BETWEEN 20 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'invalid BP31 investigator assignment or conflict-screen provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP31:ASSIGN:'||p_matter_id,0));
  SELECT * INTO v_old FROM sw_professional_standards.investigator_assignment
    WHERE matter_id=p_matter_id;
  IF FOUND THEN
    IF ROW(v_old.assignment_id,v_old.investigator_person_id,v_old.screened_by_person_id,
           v_old.competence_ref,v_old.authority_ref,v_old.screening_rationale,v_old.source_ref)
       IS DISTINCT FROM
       ROW(p_assignment_id,p_investigator_person_id,p_screened_by_person_id,
           p_competence_ref,p_authority_ref,p_screening_rationale,p_source_ref) THEN
      RAISE EXCEPTION 'BP31 investigator assignment replay conflicts with original';
    END IF;
    RETURN v_old.assignment_id;
  END IF;
  SELECT * INTO STRICT v_matter FROM sw_professional_standards.matter
    WHERE matter_id=p_matter_id FOR UPDATE;
  IF NOT EXISTS(SELECT 1 FROM sw_professional_standards.allegation WHERE matter_id=p_matter_id) THEN
    RAISE EXCEPTION 'BP31 investigator assignment requires at least one recorded allegation';
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_professional_standards.allegation a
    WHERE a.matter_id=p_matter_id
      AND (p_investigator_person_id=a.subject_person_id
        OR p_screened_by_person_id=a.subject_person_id)
  ) OR p_investigator_person_id=v_matter.complainant_person_id
     OR p_screened_by_person_id=v_matter.complainant_person_id THEN
    RAISE EXCEPTION 'BP31 investigator or conflict screener is a matter participant';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.personnel p
      JOIN sw_police.personnel_service_engagement e USING(personnel_id)
      WHERE p.person_id=p_investigator_person_id
        AND e.service_state='active' AND e.effective_from_tick<=
          (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
        AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=
          (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)))
     OR NOT EXISTS(SELECT 1 FROM sw_police.personnel p
      JOIN sw_police.personnel_service_engagement e USING(personnel_id)
      WHERE p.person_id=p_screened_by_person_id
        AND e.service_state='active' AND e.effective_from_tick<=
          (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
        AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=
          (SELECT world_tick FROM sw_runtime.state WHERE singleton=1))) THEN
    RAISE EXCEPTION 'BP31 investigator and independent screener must be active BP06 personnel';
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF EXISTS(
    SELECT 1 FROM sw_professional_standards.allegation a
    WHERE a.matter_id=p_matter_id
      AND (sw_professional_standards.has_supervision_conflict(p_investigator_person_id,a.subject_person_id,v_tick)
        OR sw_professional_standards.has_supervision_conflict(p_screened_by_person_id,a.subject_person_id,v_tick))
  ) OR (v_matter.complainant_person_id IS NOT NULL AND (
       sw_professional_standards.has_supervision_conflict(p_investigator_person_id,v_matter.complainant_person_id,v_tick)
       OR sw_professional_standards.has_supervision_conflict(p_screened_by_person_id,v_matter.complainant_person_id,v_tick))) THEN
    RAISE EXCEPTION 'BP31 known active BP06 supervision conflict prevents assignment';
  END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'professional_standards_matter',NULL,p_source_ref,
    jsonb_build_object('matter_id',p_matter_id,'investigator_person_id',p_investigator_person_id,
      'screened_by_person_id',p_screened_by_person_id,'competence_ref',p_competence_ref,
      'authority_ref',p_authority_ref,'conflict_scope','same_matter_participants_and_active_BP06_supervision'),
    'BP31:ASSIGNMENT:'||p_matter_id
    FROM sw_core.event_type WHERE event_code='PS_INVESTIGATOR_ASSIGNED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP31 assignment event type is missing'; END IF;
  INSERT INTO sw_professional_standards.investigator_assignment(
    assignment_id,matter_id,investigator_person_id,screened_by_person_id,
    competence_ref,authority_ref,screening_rationale,assigned_tick,source_ref,event_id
  ) VALUES(p_assignment_id,p_matter_id,p_investigator_person_id,p_screened_by_person_id,
    p_competence_ref,p_authority_ref,p_screening_rationale,v_tick,p_source_ref,v_event);
  RETURN p_assignment_id;
END
$bp31_assignment$;

CREATE FUNCTION sw_professional_standards.record_final_finding(
  p_finding_id text,p_allegation_id text,p_decision_maker_person_id integer,
  p_authority_ref text,p_standard_ref text,p_issues_determined text,
  p_supporting_source_refs jsonb,p_contradicting_source_refs jsonb,
  p_reliability_assessment text,p_accepted_facts jsonb,p_rejected_facts jsonb,
  p_unresolved_facts jsonb,p_rationale text,p_outcome text,p_review_route text,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_professional_standards,sw_people,sw_police,sw_runtime,sw_core
AS $bp31_finding$
DECLARE
  v_tick bigint; v_event bigint; v_allegation sw_professional_standards.allegation%ROWTYPE;
  v_matter sw_professional_standards.matter%ROWTYPE;
  v_assignment sw_professional_standards.investigator_assignment%ROWTYPE;
  v_old sw_professional_standards.final_finding%ROWTYPE;
BEGIN
  IF p_finding_id IS NULL OR length(btrim(p_finding_id)) NOT BETWEEN 3 AND 80
     OR p_allegation_id IS NULL OR p_decision_maker_person_id IS NULL
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_standard_ref,''))) NOT BETWEEN 3 AND 160
     OR length(btrim(coalesce(p_issues_determined,''))) NOT BETWEEN 20 AND 2000
     OR jsonb_typeof(p_supporting_source_refs)<>'array' OR jsonb_array_length(p_supporting_source_refs)=0
     OR jsonb_typeof(p_contradicting_source_refs)<>'array' OR jsonb_array_length(p_contradicting_source_refs)=0
     OR length(btrim(coalesce(p_reliability_assessment,''))) NOT BETWEEN 30 AND 2000
     OR jsonb_typeof(p_accepted_facts)<>'array'
     OR jsonb_typeof(p_rejected_facts)<>'array'
     OR jsonb_typeof(p_unresolved_facts)<>'array'
     OR length(btrim(coalesce(p_rationale,''))) NOT BETWEEN 40 AND 4000
     OR p_outcome NOT IN ('substantiated','partly_substantiated','not_substantiated',
       'inconclusive','unable_to_determine','withdrawn','no_finding_jurisdiction')
     OR length(btrim(coalesce(p_review_route,''))) NOT BETWEEN 5 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'BP31 final finding requires a reasoned allegation-specific decision and evidence balance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('BP31:FINDING:'||p_allegation_id,0));
  SELECT * INTO v_old FROM sw_professional_standards.final_finding
    WHERE allegation_id=p_allegation_id;
  IF FOUND THEN
    IF ROW(v_old.finding_id,v_old.decision_maker_person_id,v_old.authority_ref,v_old.standard_ref,
      v_old.issues_determined,v_old.supporting_source_refs,v_old.contradicting_source_refs,
      v_old.reliability_assessment,v_old.accepted_facts,v_old.rejected_facts,v_old.unresolved_facts,
      v_old.rationale,v_old.outcome,v_old.review_route,v_old.source_ref)
     IS DISTINCT FROM
     ROW(p_finding_id,p_decision_maker_person_id,p_authority_ref,p_standard_ref,
      p_issues_determined,p_supporting_source_refs,p_contradicting_source_refs,
      p_reliability_assessment,p_accepted_facts,p_rejected_facts,p_unresolved_facts,
      p_rationale,p_outcome,p_review_route,p_source_ref) THEN
      RAISE EXCEPTION 'BP31 final finding replay conflicts with original';
    END IF;
    RETURN v_old.finding_id;
  END IF;
  SELECT * INTO STRICT v_allegation FROM sw_professional_standards.allegation
    WHERE allegation_id=p_allegation_id FOR UPDATE;
  SELECT * INTO STRICT v_matter FROM sw_professional_standards.matter
    WHERE matter_id=v_allegation.matter_id;
  SELECT * INTO STRICT v_assignment FROM sw_professional_standards.investigator_assignment
    WHERE matter_id=v_matter.matter_id;
  IF p_decision_maker_person_id IN
      (v_assignment.investigator_person_id,v_allegation.subject_person_id,
       v_matter.complainant_person_id) THEN
    RAISE EXCEPTION 'BP31 final decision-maker must be independent of investigator and matter participants';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.personnel p
      JOIN sw_police.personnel_service_engagement e USING(personnel_id)
      WHERE p.person_id=p_decision_maker_person_id
        AND e.service_state='active' AND e.effective_from_tick<=
          (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
        AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=
          (SELECT world_tick FROM sw_runtime.state WHERE singleton=1))) THEN
    RAISE EXCEPTION 'BP31 decision-maker must be active BP06 personnel';
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF sw_professional_standards.has_supervision_conflict(p_decision_maker_person_id,v_allegation.subject_person_id,v_tick)
     OR sw_professional_standards.has_supervision_conflict(p_decision_maker_person_id,v_assignment.investigator_person_id,v_tick)
     OR (v_matter.complainant_person_id IS NOT NULL AND
       sw_professional_standards.has_supervision_conflict(p_decision_maker_person_id,v_matter.complainant_person_id,v_tick)) THEN
    RAISE EXCEPTION 'BP31 known active BP06 supervision conflict prevents final decision';
  END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'professional_standards_allegation',v_allegation.subject_person_id,p_source_ref,
    jsonb_build_object('matter_id',v_matter.matter_id,'allegation_id',p_allegation_id,
      'finding_id',p_finding_id,'outcome',p_outcome,'decision_maker_person_id',p_decision_maker_person_id),
    'BP31:FINDING:'||p_allegation_id
    FROM sw_core.event_type WHERE event_code='PS_FINDING_RECORDED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP31 finding event type is missing'; END IF;
  INSERT INTO sw_professional_standards.final_finding(
    finding_id,allegation_id,decision_maker_person_id,authority_ref,standard_ref,
    issues_determined,supporting_source_refs,contradicting_source_refs,reliability_assessment,
    accepted_facts,rejected_facts,unresolved_facts,rationale,outcome,effective_tick,
    review_route,source_ref,event_id
  ) VALUES(p_finding_id,p_allegation_id,p_decision_maker_person_id,p_authority_ref,
    p_standard_ref,p_issues_determined,p_supporting_source_refs,p_contradicting_source_refs,
    p_reliability_assessment,p_accepted_facts,p_rejected_facts,p_unresolved_facts,
    p_rationale,p_outcome,v_tick,p_review_route,p_source_ref,v_event);
  RETURN p_finding_id;
END
$bp31_finding$;

CREATE VIEW sw_professional_standards.bp31_downstream_finding_reference
WITH (security_barrier=true)
AS
SELECT m.matter_id,a.allegation_id,a.subject_person_id,
  f.finding_id,f.outcome,f.effective_tick,f.authority_ref,f.standard_ref,
  f.source_ref AS finding_source_ref
FROM sw_professional_standards.final_finding f
JOIN sw_professional_standards.allegation a USING(allegation_id)
JOIN sw_professional_standards.matter m USING(matter_id);

REVOKE ALL ON ALL TABLES IN SCHEMA sw_professional_standards FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_professional_standards FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_professional_standards FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_professional_standards.bp31_downstream_finding_reference TO sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_professional_standards.record_matter(text,text,text,integer,integer,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_professional_standards.record_allegation(text,text,integer,text,text,integer,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_professional_standards.assign_investigator(text,text,integer,integer,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_professional_standards.record_final_finding(text,text,integer,text,text,text,jsonb,jsonb,text,jsonb,jsonb,jsonb,text,text,text,text) TO sw_game_command;

COMMIT;
