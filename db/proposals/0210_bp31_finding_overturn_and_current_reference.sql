-- BP31 append-only authorised finding overturn and current outcome projection.
-- BP06 reads only the current reference through its BP42-scoped reader.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PS_FINDING_OVERTURNED','An authorised independent review overturned a prior professional-standards finding')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_professional_standards.finding_overturn (
  overturn_id text PRIMARY KEY CHECK(length(btrim(overturn_id)) BETWEEN 3 AND 80),
  finding_id text NOT NULL UNIQUE REFERENCES sw_professional_standards.final_finding(finding_id),
  decision_maker_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 3 AND 200),
  review_basis text NOT NULL CHECK(length(btrim(review_basis)) BETWEEN 30 AND 2000),
  previous_outcome text NOT NULL CHECK(previous_outcome IN
    ('substantiated','partly_substantiated','not_substantiated','inconclusive',
     'unable_to_determine','withdrawn','no_finding_jurisdiction')),
  replacement_outcome text NOT NULL CHECK(replacement_outcome IN
    ('substantiated','partly_substantiated','not_substantiated','inconclusive',
     'unable_to_determine','withdrawn','no_finding_jurisdiction')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(previous_outcome<>replacement_outcome)
);

CREATE INDEX ps_finding_overturn_current_idx
  ON sw_professional_standards.finding_overturn(finding_id,effective_tick DESC);

CREATE TRIGGER finding_overturn_immutable
BEFORE UPDATE OR DELETE ON sw_professional_standards.finding_overturn
FOR EACH ROW EXECUTE FUNCTION sw_professional_standards.reject_record_mutation();

CREATE TRIGGER finding_overturn_no_truncate
BEFORE TRUNCATE ON sw_professional_standards.finding_overturn
FOR EACH STATEMENT EXECUTE FUNCTION sw_professional_standards.reject_record_truncate();

CREATE FUNCTION sw_professional_standards.overturn_final_finding(
  p_overturn_id text,
  p_finding_id text,
  p_decision_maker_person_id integer,
  p_authority_ref text,
  p_review_basis text,
  p_replacement_outcome text,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_professional_standards,sw_people,sw_police,sw_runtime,sw_core
AS $bp31_overturn$
DECLARE
  v_tick bigint;
  v_event bigint;
  v_finding sw_professional_standards.final_finding%ROWTYPE;
  v_allegation sw_professional_standards.allegation%ROWTYPE;
  v_matter sw_professional_standards.matter%ROWTYPE;
  v_assignment sw_professional_standards.investigator_assignment%ROWTYPE;
  v_old sw_professional_standards.finding_overturn%ROWTYPE;
BEGIN
  IF p_overturn_id IS NULL OR length(btrim(p_overturn_id)) NOT BETWEEN 3 AND 80
     OR p_finding_id IS NULL OR p_decision_maker_person_id IS NULL
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_review_basis,''))) NOT BETWEEN 30 AND 2000
     OR p_replacement_outcome NOT IN
       ('substantiated','partly_substantiated','not_substantiated','inconclusive',
        'unable_to_determine','withdrawn','no_finding_jurisdiction')
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'invalid BP31 finding overturn request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP31:OVERTURN:'||p_finding_id,0));
  SELECT * INTO v_old FROM sw_professional_standards.finding_overturn
    WHERE finding_id=p_finding_id;
  IF FOUND THEN
    IF ROW(v_old.overturn_id,v_old.decision_maker_person_id,v_old.authority_ref,
           v_old.review_basis,v_old.replacement_outcome,v_old.source_ref)
       IS DISTINCT FROM
       ROW(p_overturn_id,p_decision_maker_person_id,p_authority_ref,
           p_review_basis,p_replacement_outcome,p_source_ref) THEN
      RAISE EXCEPTION 'BP31 finding overturn replay conflicts with original';
    END IF;
    RETURN v_old.overturn_id;
  END IF;

  SELECT * INTO STRICT v_finding FROM sw_professional_standards.final_finding
    WHERE finding_id=p_finding_id FOR UPDATE;
  SELECT * INTO STRICT v_allegation FROM sw_professional_standards.allegation
    WHERE allegation_id=v_finding.allegation_id;
  SELECT * INTO STRICT v_matter FROM sw_professional_standards.matter
    WHERE matter_id=v_allegation.matter_id;
  SELECT * INTO STRICT v_assignment FROM sw_professional_standards.investigator_assignment
    WHERE matter_id=v_matter.matter_id;

  IF p_replacement_outcome=v_finding.outcome THEN
    RAISE EXCEPTION 'BP31 overturn must change the prior finding outcome';
  END IF;
  IF p_decision_maker_person_id IN
      (v_finding.decision_maker_person_id,v_assignment.investigator_person_id,
       v_allegation.subject_person_id,v_matter.complainant_person_id) THEN
    RAISE EXCEPTION 'BP31 overturn reviewer must be independent of the prior decision-maker and matter participants';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel p
    JOIN sw_police.personnel_service_engagement e USING(personnel_id)
    WHERE p.person_id=p_decision_maker_person_id
      AND e.service_state='active'
      AND e.effective_from_tick<=(SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
      AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=(SELECT world_tick FROM sw_runtime.state WHERE singleton=1))
  ) THEN
    RAISE EXCEPTION 'BP31 overturn reviewer must be active BP06 personnel';
  END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF sw_professional_standards.has_supervision_conflict(
       p_decision_maker_person_id,v_allegation.subject_person_id,v_tick)
     OR sw_professional_standards.has_supervision_conflict(
       p_decision_maker_person_id,v_finding.decision_maker_person_id,v_tick)
     OR sw_professional_standards.has_supervision_conflict(
       p_decision_maker_person_id,v_assignment.investigator_person_id,v_tick)
     OR (v_matter.complainant_person_id IS NOT NULL AND
       sw_professional_standards.has_supervision_conflict(
         p_decision_maker_person_id,v_matter.complainant_person_id,v_tick)) THEN
    RAISE EXCEPTION 'BP31 known active BP06 supervision conflict prevents overturn';
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'professional_standards_allegation',
      v_allegation.subject_person_id,p_source_ref,
      jsonb_build_object('matter_id',v_matter.matter_id,'allegation_id',v_allegation.allegation_id,
        'finding_id',p_finding_id,'overturn_id',p_overturn_id,
        'previous_outcome',v_finding.outcome,'replacement_outcome',p_replacement_outcome,
        'decision_maker_person_id',p_decision_maker_person_id),
      'BP31:OVERTURN:'||p_finding_id
    FROM sw_core.event_type WHERE event_code='PS_FINDING_OVERTURNED'
    RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP31 finding-overturn event type is missing'; END IF;

  INSERT INTO sw_professional_standards.finding_overturn(
    overturn_id,finding_id,decision_maker_person_id,authority_ref,review_basis,
    previous_outcome,replacement_outcome,effective_tick,source_ref,event_id
  ) VALUES(
    p_overturn_id,p_finding_id,p_decision_maker_person_id,p_authority_ref,p_review_basis,
    v_finding.outcome,p_replacement_outcome,v_tick,p_source_ref,v_event
  );
  RETURN p_overturn_id;
END
$bp31_overturn$;

CREATE OR REPLACE VIEW sw_professional_standards.bp31_current_finding_reference
WITH (security_barrier=true)
AS
SELECT m.matter_id,a.allegation_id,a.subject_person_id,
  f.finding_id,
  COALESCE(o.replacement_outcome,f.outcome) AS outcome,
  COALESCE(o.effective_tick,f.effective_tick) AS effective_tick,
  COALESCE(o.authority_ref,f.authority_ref) AS authority_ref,
  f.standard_ref,
  COALESCE(o.source_ref,f.source_ref) AS source_ref
FROM sw_professional_standards.final_finding f
JOIN sw_professional_standards.allegation a USING(allegation_id)
JOIN sw_professional_standards.matter m USING(matter_id)
LEFT JOIN sw_professional_standards.finding_overturn o USING(finding_id);

REVOKE ALL ON ALL TABLES IN SCHEMA sw_professional_standards FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_professional_standards.bp31_downstream_finding_reference,
  sw_professional_standards.bp31_current_finding_reference TO sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_professional_standards.overturn_final_finding(
  text,text,integer,text,text,text,text
) TO sw_game_command;

CREATE OR REPLACE VIEW sw_professional_standards.bp31_downstream_finding_reference
WITH (security_barrier=true)
AS
SELECT m.matter_id,a.allegation_id,a.subject_person_id,
  f.finding_id,f.outcome,f.effective_tick,f.authority_ref,f.standard_ref,
  f.source_ref AS finding_source_ref
FROM sw_professional_standards.bp31_current_finding_reference f
JOIN sw_professional_standards.allegation a
  ON a.allegation_id=f.allegation_id
JOIN sw_professional_standards.matter m
  ON m.matter_id=f.matter_id;

CREATE OR REPLACE FUNCTION sw_police.personnel_conduct_outcome_at_tick(
  p_session_id uuid,
  p_person_id integer,
  p_tick bigint
)
RETURNS TABLE(
  person_id integer,
  allegation_id text,
  finding_id text,
  outcome text,
  effective_tick bigint,
  authority_ref text,
  standard_ref text,
  source_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_professional_standards,sw_auth,sw_runtime
AS $bp06_conduct$
  WITH decision AS (
    SELECT
      count(*) FILTER(WHERE g.effect='allow')>0 AS has_allow,
      count(*) FILTER(WHERE g.effect='deny')>0 AS has_deny
    FROM sw_auth.matching_permission_grants(
      p_session_id,
      'read_personnel_conduct_outcome',
      'personnel/'||p_person_id::text||'/conduct',
      'personnel_management',
      statement_timestamp()
    ) g
  ),
  current_tick AS (
    SELECT world_tick FROM sw_runtime.state WHERE singleton=1
  )
  SELECT a.subject_person_id,a.allegation_id,f.finding_id,f.outcome,
         f.effective_tick,f.authority_ref,f.standard_ref,f.source_ref
  FROM sw_professional_standards.bp31_current_finding_reference f
  JOIN sw_professional_standards.allegation a USING(allegation_id)
  CROSS JOIN decision d
  CROSS JOIN current_tick t
  WHERE p_session_id IS NOT NULL
    AND p_person_id IS NOT NULL
    AND p_tick>=0 AND p_tick=t.world_tick
    AND d.has_allow AND NOT d.has_deny
    AND a.subject_person_id=p_person_id
    AND f.effective_tick<=p_tick
  ORDER BY f.effective_tick,f.finding_id
$bp06_conduct$;

REVOKE ALL ON FUNCTION sw_police.personnel_conduct_outcome_at_tick(uuid,integer,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.personnel_conduct_outcome_at_tick(uuid,integer,bigint)
  TO sw_game_command;

COMMIT;
