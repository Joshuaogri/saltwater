-- BP33 owner migration 0013 (promoted from 0286_bp33_civilian_employment_start_writer.sql).
-- Additive proposal only; apply in disposable PostgreSQL until separately authorised.
-- Uses the canonical BP03 person and BP04 employer registers; creates no identities.
BEGIN;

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
  IF p_employer_business_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM sw_property.business b WHERE b.business_id=p_employer_business_id
  ) THEN
    RAISE EXCEPTION 'BP33 employer business does not resolve to the canonical BP04 register';
  END IF;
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

REVOKE ALL ON sw_hr.employment,sw_hr.employment_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_hr.employment,sw_hr.employment_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_hr.start_civilian_employment(
  text,integer,text,text,text,text,text,bigint,bigint,text,text,text,text,text,text,text,text[],text[],text,numeric
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.start_civilian_employment(
  text,integer,text,text,text,text,text,bigint,bigint,text,text,text,text,text,text,text,text[],text[],text,numeric
) TO sw_game_command;

COMMENT ON FUNCTION sw_hr.start_civilian_employment(
  text,integer,text,text,text,text,text,bigint,bigint,text,text,text,text,text,text,text,text[],text[],text,numeric
) IS 'Controlled BP33 civilian employment writer. Requires existing BP03 person and BP04 employer; idempotent; creates no identities or employee roster.';

COMMIT;
