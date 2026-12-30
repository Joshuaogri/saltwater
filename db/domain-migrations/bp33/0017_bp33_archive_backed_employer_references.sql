-- BP33 uses BP04's compressed archives as the static employer source of truth.
-- Remove stale FKs and SQL lookups into intentionally empty typed business/property
-- tables. The trusted NPC Director application must resolve the exact business and
-- establishment through BP04Lookup before invoking these restricted writers.
BEGIN;

ALTER TABLE sw_hr.employment
  DROP CONSTRAINT IF EXISTS employment_employer_business_id_fkey,
  DROP CONSTRAINT IF EXISTS employment_establishment_id_fkey;

ALTER TABLE sw_hr.civilian_requisition
  DROP CONSTRAINT IF EXISTS civilian_requisition_employer_business_id_fkey,
  DROP CONSTRAINT IF EXISTS civilian_requisition_establishment_id_fkey;

CREATE OR REPLACE FUNCTION sw_hr.validate_employment_person_and_employer()
RETURNS trigger LANGUAGE plpgsql AS $hr$
DECLARE v_exists boolean;
BEGIN
  IF to_regclass('sw_people.person') IS NULL THEN
    RAISE EXCEPTION 'BP03 person register is not installed; BP33 cannot create substitute person identities';
  END IF;
  EXECUTE 'SELECT EXISTS (SELECT 1 FROM sw_people.person WHERE person_id=$1)'
    INTO v_exists USING NEW.person_id;
  IF NOT v_exists THEN
    RAISE EXCEPTION 'BP33 employment person_id does not resolve to BP03';
  END IF;
  -- Employer and establishment identity is verified by BP04Lookup in the trusted
  -- NPC Director application before the restricted BP33 writer is invoked.
  RETURN NEW;
END
$hr$;

CREATE OR REPLACE FUNCTION sw_hr.start_civilian_employment(
  p_employment_id text,
  p_person_id integer,
  p_employer_business_id text,
  p_employer_organisation_id text,
  p_establishment_id text,
  p_role_title text,
  p_employment_status text,
  p_effective_from_tick bigint,
  p_recorded_tick bigint,
  p_source_ref text,
  p_actor_ref text,
  p_evidence_class text,
  p_idempotency_key text,
  p_occupation_id text,
  p_specialisation text,
  p_career_level text,
  p_skill_ids text[],
  p_qualification_refs text[],
  p_schedule_template_id text,
  p_weekly_hours numeric
) RETURNS TABLE(employment_id text, employment_status text, replayed boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_property,sw_people
AS $bp33_start$
DECLARE
  v_prior sw_hr.employment%ROWTYPE;
BEGIN
  IF p_employment_id IS NULL OR length(btrim(p_employment_id)) NOT BETWEEN 1 AND 160
     OR p_person_id IS NULL OR p_person_id<=0
     OR num_nonnulls(p_employer_business_id,p_employer_organisation_id)<>1
     OR (p_employer_business_id IS NOT NULL AND length(btrim(p_employer_business_id)) NOT BETWEEN 1 AND 160)
     OR (p_employer_organisation_id IS NOT NULL AND length(btrim(p_employer_organisation_id)) NOT BETWEEN 1 AND 160)
     OR (p_establishment_id IS NOT NULL AND length(btrim(p_establishment_id)) NOT BETWEEN 1 AND 160)
     OR p_role_title IS NULL OR length(btrim(p_role_title)) NOT BETWEEN 1 AND 200
     OR p_employment_status IS NULL OR p_employment_status NOT IN ('future','active')
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR p_recorded_tick IS NULL OR p_recorded_tick<0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
     OR p_evidence_class IS NULL OR p_evidence_class NOT IN ('source_documented','generated_fictional_canon','gameplay_action')
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_occupation_id IS NULL OR p_occupation_id !~ '^OCC-[A-Z]{3}-[0-9]{3}$'
     OR p_specialisation IS NULL OR length(btrim(p_specialisation)) NOT BETWEEN 1 AND 120
     OR p_career_level IS NULL OR p_career_level NOT IN ('entry','junior','experienced','senior','lead')
     OR p_skill_ids IS NULL OR array_position(p_skill_ids,NULL) IS NOT NULL
     OR cardinality(p_skill_ids)<>cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_skill_ids) x))
     OR p_qualification_refs IS NULL OR array_position(p_qualification_refs,NULL) IS NOT NULL
     OR cardinality(p_qualification_refs)<>cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_qualification_refs) x))
     OR p_schedule_template_id IS NULL OR p_schedule_template_id NOT IN ('standard_day','early_shift','late_shift','rotating_shift','part_time','flexible')
     OR p_weekly_hours IS NULL OR p_weekly_hours<=0 OR p_weekly_hours>80
  THEN
    RAISE EXCEPTION 'invalid BP33 civilian employment start request';
  END IF;

  -- One global transaction lock keeps employment-ID and idempotency replay checks
  -- race-safe without introducing lock-order complexity for this small simulation.
  PERFORM pg_advisory_xact_lock(hashtextextended('BP33:CIVILIAN:EMPLOYMENT:START',0));

  SELECT e.* INTO v_prior
  FROM sw_hr.employment AS e
  WHERE e.idempotency_key=p_idempotency_key
  FOR UPDATE;
  IF FOUND THEN
    IF ROW(v_prior.employment_id,v_prior.person_id,v_prior.employer_business_id,
       v_prior.employer_organisation_id,v_prior.establishment_id,v_prior.role_title,
       v_prior.employment_status,v_prior.effective_from_tick,v_prior.recorded_tick,
       v_prior.source_ref,v_prior.actor_ref,v_prior.evidence_class,v_prior.occupation_id,
       v_prior.specialisation,v_prior.career_level,v_prior.skill_ids,v_prior.qualification_refs,
       v_prior.schedule_template_id,v_prior.weekly_hours)
       IS DISTINCT FROM
       ROW(p_employment_id,p_person_id,p_employer_business_id,
       p_employer_organisation_id,p_establishment_id,btrim(p_role_title),
       p_employment_status,p_effective_from_tick,p_recorded_tick,
       btrim(p_source_ref),btrim(p_actor_ref),p_evidence_class,p_occupation_id,
       btrim(p_specialisation),p_career_level,ARRAY(SELECT DISTINCT skill FROM unnest(p_skill_ids) AS skills(skill) ORDER BY skill),ARRAY(SELECT DISTINCT qualification FROM unnest(p_qualification_refs) AS qualifications(qualification) ORDER BY qualification),
       p_schedule_template_id,p_weekly_hours)
    THEN
      RAISE EXCEPTION 'BP33 civilian employment idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_prior.employment_id,v_prior.employment_status,true;
    RETURN;
  END IF;

  IF EXISTS (SELECT 1 FROM sw_hr.employment e WHERE e.employment_id=p_employment_id) THEN
    RAISE EXCEPTION 'BP33 employment ID already exists under another request';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_people.person p WHERE p.person_id=p_person_id) THEN
    RAISE EXCEPTION 'BP33 person_id does not resolve to the canonical BP03 person register';
  END IF;
  -- BP04 business identity is validated by the trusted archive-backed resolver before this writer is called.
  IF p_employer_organisation_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM sw_property.organisation o WHERE o.organisation_id=p_employer_organisation_id
  ) THEN
    RAISE EXCEPTION 'BP33 employer organisation does not resolve to the canonical BP04 register';
  END IF;

  INSERT INTO sw_hr.employment(
    employment_id,person_id,employer_business_id,employer_organisation_id,establishment_id,
    role_title,employment_status,effective_from_tick,recorded_tick,source_ref,actor_ref,
    evidence_class,idempotency_key,occupation_id,specialisation,career_level,skill_ids,
    qualification_refs,schedule_template_id,weekly_hours
  ) VALUES (
    p_employment_id,p_person_id,p_employer_business_id,p_employer_organisation_id,p_establishment_id,
    btrim(p_role_title),p_employment_status,p_effective_from_tick,p_recorded_tick,btrim(p_source_ref),
    btrim(p_actor_ref),p_evidence_class,p_idempotency_key,p_occupation_id,btrim(p_specialisation),
    p_career_level,ARRAY(SELECT DISTINCT skill FROM unnest(p_skill_ids) AS skills(skill) ORDER BY skill),ARRAY(SELECT DISTINCT qualification FROM unnest(p_qualification_refs) AS qualifications(qualification) ORDER BY qualification),p_schedule_template_id,p_weekly_hours
  );

  RETURN QUERY SELECT p_employment_id,p_employment_status,false;
END
$bp33_start$;

CREATE OR REPLACE FUNCTION sw_hr.open_civilian_requisition(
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

  -- BP04 establishment-to-business identity is validated by the trusted archive-backed resolver before this writer is called.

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

COMMENT ON FUNCTION sw_hr.validate_employment_person_and_employer() IS
  'BP33 trigger validates BP03 person identity. BP04 business and establishment references are validated by the trusted archive-backed NPC Director application.';
COMMENT ON TABLE sw_hr.employment IS
  'BP33 employment records reference BP04 archive-backed business and establishment IDs; trusted application validation uses the pinned BP04 lookup, not duplicated typed property rows.';
COMMENT ON TABLE sw_hr.civilian_requisition IS
  'BP33 civilian requisitions reference BP04 archive-backed business and establishment IDs; trusted application validation uses the pinned BP04 lookup, not duplicated typed property rows.';
COMMENT ON FUNCTION sw_hr.start_civilian_employment(
  text,integer,text,text,text,text,text,bigint,bigint,text,text,text,text,text,text,text,text[],text[],text,numeric
) IS
  'Controlled BP33 civilian employment writer. Requires an existing BP03 person; BP04 business/establishment references must be resolved by the trusted archive-backed application before invocation.';
COMMENT ON FUNCTION sw_hr.open_civilian_requisition(
  text,text,text,text,text,text,text,text,text[],text[],text,numeric,bigint,bigint,text,text,text,text
) IS
  'Controlled NPC Director requisition writer. BP04 business/establishment references must be resolved by the trusted archive-backed application before invocation.';

DO $verify$
DECLARE
  v_start text;
  v_requisition text;
  v_trigger text;
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid IN ('sw_hr.employment'::regclass,'sw_hr.civilian_requisition'::regclass)
      AND conname IN (
        'employment_employer_business_id_fkey','employment_establishment_id_fkey',
        'civilian_requisition_employer_business_id_fkey','civilian_requisition_establishment_id_fkey'
      )
  ) THEN
    RAISE EXCEPTION 'BP33 archive-backed employer reference migration left stale BP04 foreign keys';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_hr.employment'::regclass
      AND conname='employment_employer_organisation_id_fkey'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_hr.civilian_requisition'::regclass
      AND conname='civilian_requisition_employer_organisation_id_fkey'
  ) THEN
    RAISE EXCEPTION 'BP33 migration must preserve typed organisation foreign keys';
  END IF;
  SELECT pg_get_functiondef('sw_hr.start_civilian_employment(text,integer,text,text,text,text,text,bigint,bigint,text,text,text,text,text,text,text,text[],text[],text,numeric)'::regprocedure)
    INTO v_start;
  SELECT pg_get_functiondef('sw_hr.open_civilian_requisition(text,text,text,text,text,text,text,text,text[],text[],text,numeric,bigint,bigint,text,text,text,text)'::regprocedure)
    INTO v_requisition;
  SELECT pg_get_functiondef('sw_hr.validate_employment_person_and_employer()'::regprocedure)
    INTO v_trigger;
  IF v_start ILIKE '%FROM sw_property.business%'
     OR v_requisition ILIKE '%FROM sw_property.establishment%'
     OR v_trigger ILIKE '%FROM sw_property.establishment%'
     OR v_trigger NOT ILIKE '%sw_people.person%' THEN
    RAISE EXCEPTION 'BP33 writer or integrity trigger still depends on archive-incompatible typed BP04 rows';
  END IF;
END
$verify$;

COMMIT;
