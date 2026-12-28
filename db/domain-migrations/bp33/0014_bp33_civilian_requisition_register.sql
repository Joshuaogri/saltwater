-- BP33 owner migration 0014 (promoted from 0287_bp33_civilian_requisition_register.sql).
-- Apply only through the BP33 disposable PostgreSQL workflow until separately authorised.
BEGIN;

CREATE TABLE sw_hr.civilian_requisition (
  requisition_id text PRIMARY KEY,
  employer_business_id text REFERENCES sw_property.business(business_id)
    DEFERRABLE INITIALLY DEFERRED,
  employer_organisation_id text REFERENCES sw_property.organisation(organisation_id)
    DEFERRABLE INITIALLY DEFERRED,
  establishment_id text REFERENCES sw_property.establishment(establishment_id)
    DEFERRABLE INITIALLY DEFERRED,
  role_title text NOT NULL CHECK (length(trim(role_title)) BETWEEN 1 AND 200),
  occupation_id text NOT NULL CHECK (occupation_id ~ '^OCC-[A-Z]{3}-[0-9]{3}$'),
  specialisation text NOT NULL CHECK (length(trim(specialisation)) BETWEEN 1 AND 120),
  career_level text NOT NULL CHECK (career_level IN ('entry','junior','experienced','senior','lead')),
  skill_ids text[] NOT NULL DEFAULT '{}',
  qualification_refs text[] NOT NULL DEFAULT '{}',
  schedule_template_id text NOT NULL CHECK (schedule_template_id IN (
    'standard_day','early_shift','late_shift','rotating_shift','part_time','flexible'
  )),
  weekly_hours numeric NOT NULL CHECK (weekly_hours > 0 AND weekly_hours <= 80),
  requisition_status text NOT NULL DEFAULT 'open'
    CHECK (requisition_status IN ('open','filled','withdrawn')),
  opened_tick bigint NOT NULL CHECK (opened_tick >= 0),
  recorded_tick bigint NOT NULL CHECK (recorded_tick >= 0),
  actor_ref text NOT NULL CHECK (actor_ref LIKE 'npc-director:%'),
  source_ref text NOT NULL CHECK (length(trim(source_ref)) BETWEEN 1 AND 200),
  evidence_class text NOT NULL CHECK (evidence_class IN (
    'source_documented','generated_fictional_canon','gameplay_action'
  )),
  idempotency_key text NOT NULL UNIQUE,
  filled_employment_id text REFERENCES sw_hr.employment(employment_id)
    DEFERRABLE INITIALLY DEFERRED,
  closed_tick bigint,
  lifecycle_actor_ref text,
  lifecycle_recorded_tick bigint,
  lifecycle_source_ref text,
  lifecycle_evidence_class text,
  lifecycle_idempotency_key text UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (num_nonnulls(employer_business_id,employer_organisation_id)=1),
  CHECK ((requisition_status='filled')=(filled_employment_id IS NOT NULL)),
  CHECK ((requisition_status='open')=(closed_tick IS NULL)),
  CHECK (closed_tick IS NULL OR closed_tick >= opened_tick)
);

CREATE INDEX civilian_requisition_opened_idx
  ON sw_hr.civilian_requisition(opened_tick,requisition_id)
  WHERE requisition_status='open';
CREATE INDEX civilian_requisition_business_idx
  ON sw_hr.civilian_requisition(employer_business_id,requisition_status);
CREATE INDEX civilian_requisition_org_idx
  ON sw_hr.civilian_requisition(employer_organisation_id,requisition_status);

CREATE FUNCTION sw_hr.open_civilian_requisition(
  p_requisition_id text,
  p_employer_business_id text,
  p_employer_organisation_id text,
  p_establishment_id text,
  p_role_title text,
  p_occupation_id text,
  p_specialisation text,
  p_career_level text,
  p_skill_ids text[],
  p_qualification_refs text[],
  p_schedule_template_id text,
  p_weekly_hours numeric,
  p_opened_tick bigint,
  p_recorded_tick bigint,
  p_actor_ref text,
  p_source_ref text,
  p_evidence_class text,
  p_idempotency_key text
)
RETURNS TABLE(requisition_id text,requisition_status text,replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_property
AS $bp33$
DECLARE
  v_existing sw_hr.civilian_requisition%ROWTYPE;
BEGIN
  IF p_requisition_id IS NULL OR length(trim(p_requisition_id)) NOT BETWEEN 1 AND 120
     OR num_nonnulls(p_employer_business_id,p_employer_organisation_id)<>1
     OR p_role_title IS NULL OR length(trim(p_role_title)) NOT BETWEEN 1 AND 200
     OR p_occupation_id IS NULL OR p_occupation_id !~ '^OCC-[A-Z]{3}-[0-9]{3}$'
     OR p_specialisation IS NULL OR length(trim(p_specialisation)) NOT BETWEEN 1 AND 120
     OR p_career_level IS NULL OR p_career_level NOT IN ('entry','junior','experienced','senior','lead')
     OR p_schedule_template_id IS NULL OR p_schedule_template_id NOT IN (
       'standard_day','early_shift','late_shift','rotating_shift','part_time','flexible')
     OR p_weekly_hours IS NULL OR p_weekly_hours<=0 OR p_weekly_hours>80
     OR p_opened_tick IS NULL OR p_opened_tick<0
     OR p_recorded_tick IS NULL OR p_recorded_tick<0
     OR p_actor_ref IS NULL OR p_actor_ref NOT LIKE 'npc-director:%'
     OR p_source_ref IS NULL OR length(trim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_evidence_class IS NULL OR p_evidence_class NOT IN (
       'source_documented','generated_fictional_canon','gameplay_action')
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key)) NOT BETWEEN 1 AND 200
     OR EXISTS (SELECT 1 FROM unnest(coalesce(p_skill_ids,'{}'::text[])) x WHERE x IS NULL OR length(trim(x))=0)
     OR EXISTS (SELECT 1 FROM unnest(coalesce(p_qualification_refs,'{}'::text[])) x WHERE x IS NULL OR length(trim(x))=0)
  THEN
    RAISE EXCEPTION 'BP33 civilian requisition payload is invalid';
  END IF;

  IF p_establishment_id IS NOT NULL AND p_employer_business_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM sw_property.establishment e
       WHERE e.establishment_id=p_establishment_id
         AND e.business_id=p_employer_business_id
     )
  THEN RAISE EXCEPTION 'BP33 establishment must belong to the requisition business'; END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('bp33-civilian-requisition',0));

  SELECT * INTO v_existing
  FROM sw_hr.civilian_requisition
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_existing.requisition_id,v_existing.employer_business_id,
           v_existing.employer_organisation_id,v_existing.establishment_id,
           v_existing.role_title,v_existing.occupation_id,v_existing.specialisation,
           v_existing.career_level,v_existing.skill_ids,v_existing.qualification_refs,
           v_existing.schedule_template_id,v_existing.weekly_hours,v_existing.opened_tick,
           v_existing.actor_ref,v_existing.source_ref,v_existing.evidence_class)
       IS DISTINCT FROM
       ROW(p_requisition_id,p_employer_business_id,p_employer_organisation_id,
           p_establishment_id,p_role_title,p_occupation_id,p_specialisation,
           p_career_level,ARRAY(SELECT DISTINCT skill FROM unnest(coalesce(p_skill_ids,'{}'::text[])) AS skills(skill) ORDER BY skill),
           ARRAY(SELECT DISTINCT qualification FROM unnest(coalesce(p_qualification_refs,'{}'::text[])) AS qualifications(qualification) ORDER BY qualification),p_schedule_template_id,
           p_weekly_hours,p_opened_tick,p_actor_ref,p_source_ref,p_evidence_class)
    THEN RAISE EXCEPTION 'BP33 requisition idempotency key reused with changed payload'; END IF;
    RETURN QUERY SELECT v_existing.requisition_id,v_existing.requisition_status,true;
    RETURN;
  END IF;

  INSERT INTO sw_hr.civilian_requisition(
    requisition_id,employer_business_id,employer_organisation_id,establishment_id,
    role_title,occupation_id,specialisation,career_level,skill_ids,qualification_refs,
    schedule_template_id,weekly_hours,opened_tick,recorded_tick,actor_ref,source_ref,
    evidence_class,idempotency_key
  ) VALUES (
    p_requisition_id,p_employer_business_id,p_employer_organisation_id,p_establishment_id,
    trim(p_role_title),p_occupation_id,trim(p_specialisation),p_career_level,
    ARRAY(SELECT DISTINCT skill FROM unnest(coalesce(p_skill_ids,'{}'::text[])) AS skills(skill) ORDER BY skill),ARRAY(SELECT DISTINCT qualification FROM unnest(coalesce(p_qualification_refs,'{}'::text[])) AS qualifications(qualification) ORDER BY qualification),
    p_schedule_template_id,p_weekly_hours,p_opened_tick,p_recorded_tick,p_actor_ref,
    trim(p_source_ref),p_evidence_class,trim(p_idempotency_key)
  );

  RETURN QUERY SELECT p_requisition_id,'open'::text,false;
END
$bp33$;

CREATE FUNCTION sw_hr.fill_civilian_requisition(
  p_requisition_id text,p_employment_id text,p_transition_tick bigint,
  p_recorded_tick bigint,p_actor_ref text,p_source_ref text,
  p_evidence_class text,p_idempotency_key text
) RETURNS TABLE(requisition_id text,requisition_status text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr
AS $fill$
DECLARE v_req sw_hr.civilian_requisition%ROWTYPE; v_emp sw_hr.employment%ROWTYPE;
BEGIN
  IF p_requisition_id IS NULL OR p_employment_id IS NULL
     OR p_transition_tick IS NULL OR p_transition_tick<0
     OR p_recorded_tick IS NULL OR p_recorded_tick<0
     OR p_actor_ref IS NULL OR p_actor_ref NOT LIKE 'npc-director:%'
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0
     OR p_evidence_class IS NULL OR p_evidence_class NOT IN ('source_documented','generated_fictional_canon','gameplay_action')
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))=0
  THEN RAISE EXCEPTION 'invalid BP33 requisition fill transition'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('bp33-civilian-requisition',0));
  SELECT cr.* INTO v_req FROM sw_hr.civilian_requisition cr WHERE cr.requisition_id=p_requisition_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP33 requisition not found'; END IF;
  IF v_req.requisition_status='filled'
     AND v_req.filled_employment_id=p_employment_id
     AND v_req.lifecycle_idempotency_key=p_idempotency_key
  THEN RETURN QUERY SELECT v_req.requisition_id,v_req.requisition_status,true; RETURN; END IF;
  IF v_req.requisition_status<>'open' THEN RAISE EXCEPTION 'only an open BP33 requisition can be filled'; END IF;
  IF p_transition_tick<v_req.opened_tick THEN RAISE EXCEPTION 'fill tick precedes requisition opening'; END IF;
  IF EXISTS (SELECT 1 FROM sw_hr.civilian_requisition cr WHERE cr.lifecycle_idempotency_key=p_idempotency_key) THEN
    RAISE EXCEPTION 'BP33 requisition transition idempotency key already used';
  END IF;
  SELECT * INTO v_emp FROM sw_hr.employment WHERE employment_id=p_employment_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP33 employment record not found'; END IF;
  IF v_emp.employer_business_id IS DISTINCT FROM v_req.employer_business_id
     OR v_emp.employer_organisation_id IS DISTINCT FROM v_req.employer_organisation_id
     OR v_emp.occupation_id IS DISTINCT FROM v_req.occupation_id
     OR v_emp.specialisation IS DISTINCT FROM v_req.specialisation
     OR v_emp.career_level IS DISTINCT FROM v_req.career_level
     OR v_emp.skill_ids IS DISTINCT FROM v_req.skill_ids
     OR v_emp.qualification_refs IS DISTINCT FROM v_req.qualification_refs
     OR v_emp.schedule_template_id IS DISTINCT FROM v_req.schedule_template_id
     OR v_emp.weekly_hours IS DISTINCT FROM v_req.weekly_hours
     OR v_emp.role_title IS DISTINCT FROM v_req.role_title
  THEN RAISE EXCEPTION 'BP33 employment does not satisfy this requisition'; END IF;
  UPDATE sw_hr.civilian_requisition SET requisition_status='filled',
    filled_employment_id=p_employment_id,closed_tick=p_transition_tick,
    lifecycle_actor_ref=p_actor_ref,lifecycle_recorded_tick=p_recorded_tick,lifecycle_source_ref=p_source_ref,
    lifecycle_evidence_class=p_evidence_class,lifecycle_idempotency_key=p_idempotency_key
  WHERE civilian_requisition.requisition_id=p_requisition_id;
  RETURN QUERY SELECT p_requisition_id,'filled'::text,false;
END
$fill$;

CREATE FUNCTION sw_hr.withdraw_civilian_requisition(
  p_requisition_id text,p_transition_tick bigint,p_recorded_tick bigint,
  p_actor_ref text,p_source_ref text,p_evidence_class text,p_idempotency_key text
) RETURNS TABLE(requisition_id text,requisition_status text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr
AS $withdraw$
DECLARE v_req sw_hr.civilian_requisition%ROWTYPE;
BEGIN
  IF p_requisition_id IS NULL OR p_transition_tick IS NULL OR p_transition_tick<0
     OR p_recorded_tick IS NULL OR p_recorded_tick<0
     OR p_actor_ref IS NULL OR p_actor_ref NOT LIKE 'npc-director:%'
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0
     OR p_evidence_class IS NULL OR p_evidence_class NOT IN ('source_documented','generated_fictional_canon','gameplay_action')
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))=0
  THEN RAISE EXCEPTION 'invalid BP33 requisition withdrawal transition'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('bp33-civilian-requisition',0));
  SELECT cr.* INTO v_req FROM sw_hr.civilian_requisition cr WHERE cr.requisition_id=p_requisition_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'BP33 requisition not found'; END IF;
  IF v_req.requisition_status='withdrawn'
     AND v_req.lifecycle_idempotency_key=p_idempotency_key
  THEN RETURN QUERY SELECT v_req.requisition_id,v_req.requisition_status,true; RETURN; END IF;
  IF v_req.requisition_status<>'open' THEN RAISE EXCEPTION 'only an open BP33 requisition can be withdrawn'; END IF;
  IF p_transition_tick<v_req.opened_tick THEN RAISE EXCEPTION 'withdrawal tick precedes requisition opening'; END IF;
  IF EXISTS (SELECT 1 FROM sw_hr.civilian_requisition cr WHERE cr.lifecycle_idempotency_key=p_idempotency_key) THEN
    RAISE EXCEPTION 'BP33 requisition transition idempotency key already used';
  END IF;
  UPDATE sw_hr.civilian_requisition SET requisition_status='withdrawn',
    closed_tick=p_transition_tick,lifecycle_actor_ref=p_actor_ref,lifecycle_recorded_tick=p_recorded_tick,
    lifecycle_source_ref=p_source_ref,lifecycle_evidence_class=p_evidence_class,
    lifecycle_idempotency_key=p_idempotency_key
  WHERE civilian_requisition.requisition_id=p_requisition_id;
  RETURN QUERY SELECT p_requisition_id,'withdrawn'::text,false;
END
$withdraw$;

REVOKE ALL ON FUNCTION sw_hr.fill_civilian_requisition(text,text,bigint,bigint,text,text,text,text) FROM PUBLIC,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_hr.withdraw_civilian_requisition(text,bigint,bigint,text,text,text,text) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_hr.fill_civilian_requisition(text,text,bigint,bigint,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.withdraw_civilian_requisition(text,bigint,bigint,text,text,text,text) TO sw_game_command;

REVOKE ALL ON sw_hr.civilian_requisition FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_hr.open_civilian_requisition(
  text,text,text,text,text,text,text,text,text[],text[],text,numeric,bigint,bigint,text,text,text,text
) FROM PUBLIC;
GRANT SELECT ON sw_hr.civilian_requisition TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.open_civilian_requisition(
  text,text,text,text,text,text,text,text,text[],text[],text,numeric,bigint,bigint,text,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_hr.civilian_requisition IS
  'One-seat BP33 civilian vacancy/requisition records. References existing BP04 employers; does not create people, employers or employment records.';
COMMENT ON FUNCTION sw_hr.open_civilian_requisition(
  text,text,text,text,text,text,text,text,text[],text[],text,numeric,bigint,bigint,text,text,text,text
) IS
  'Controlled NPC Director requisition writer. Idempotent open only; filling/withdrawal requires a separate controlled transition.';

COMMIT;
