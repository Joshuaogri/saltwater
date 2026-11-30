-- BP05 persistent, term-bound Chief selection cycles and controlled interview assessment.
-- The runtime freezes a BP07-verified shortlist; this writer rechecks live rank/service
-- identity and records the exact snapshot before any interview score is accepted.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('BP05_CHIEF_SELECTION_CYCLE_OPENED','A term-bound Chief succession selection cycle and frozen shortlist were recorded'),
 ('BP05_CHIEF_INTERVIEW_ASSESSED','A six-dimension Chief succession interview assessment was recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.chief_selection_cycle (
  cycle_id uuid PRIMARY KEY,
  outgoing_term_id uuid NOT NULL UNIQUE REFERENCES sw_police.chief_term(term_id),
  opened_tick bigint NOT NULL CHECK(opened_tick>=0),
  selection_route text NOT NULL CHECK(selection_route IN (
    'service_year_interview','highest_rank_below_30_years'
  )),
  cohort_year integer CHECK(cohort_year BETWEEN 30 AND 35),
  shortlist jsonb NOT NULL CHECK(jsonb_typeof(shortlist)='array'),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 240),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (
    (selection_route='service_year_interview' AND cohort_year IS NOT NULL
      AND jsonb_array_length(shortlist) BETWEEN 1 AND 3)
    OR
    (selection_route='highest_rank_below_30_years' AND cohort_year IS NULL
      AND jsonb_array_length(shortlist)=1)
  )
);
CREATE INDEX chief_selection_cycle_term_idx
  ON sw_police.chief_selection_cycle(outgoing_term_id,opened_tick);

CREATE FUNCTION sw_police.reject_chief_selection_cycle_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog
AS $bp05$
BEGIN
  RAISE EXCEPTION 'Chief selection cycles and frozen shortlists are append-only';
END
$bp05$;
CREATE TRIGGER chief_selection_cycle_immutable
BEFORE UPDATE OR DELETE ON sw_police.chief_selection_cycle
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_chief_selection_cycle_mutation();

-- Existing assessment rows are retained. Refuse the FK if any legacy row has
-- no corresponding cycle rather than deleting or silently remapping history.
DO $bp05$
BEGIN
  IF EXISTS (
    SELECT 1 FROM sw_police.chief_interview_assessment a
    LEFT JOIN sw_police.chief_selection_cycle c ON c.cycle_id=a.selection_cycle_id
    WHERE c.cycle_id IS NULL
  ) THEN
    RAISE EXCEPTION 'BP05 legacy Chief interview assessments require cycle reconciliation before FK enforcement';
  END IF;
END
$bp05$;
ALTER TABLE sw_police.chief_interview_assessment
  ADD CONSTRAINT chief_interview_assessment_cycle_fk
  FOREIGN KEY(selection_cycle_id)
  REFERENCES sw_police.chief_selection_cycle(cycle_id);

CREATE FUNCTION sw_police.record_chief_selection_cycle(
  p_cycle_id uuid,
  p_outgoing_term_id uuid,
  p_selection_route text,
  p_cohort_year integer,
  p_shortlist jsonb,
  p_source_ref text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp05$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_term sw_police.chief_term%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_existing sw_police.chief_selection_cycle%ROWTYPE;
  v_item jsonb;
  v_personnel_id uuid;
  v_rank_order integer;
  v_service_year integer;
  v_service_number text;
  v_live_rank integer;
  v_service_state text;
  v_person_id integer;
  v_life_status smallint;
  v_scope_status smallint;
  v_previous_rank integer := 10;
  v_previous_id uuid;
  v_count integer := 0;
  v_snapshot jsonb;
  v_terminal_kind text;
BEGIN
  IF p_cycle_id IS NULL OR p_outgoing_term_id IS NULL
     OR p_selection_route NOT IN ('service_year_interview','highest_rank_below_30_years')
     OR jsonb_typeof(p_shortlist)<>'array'
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'Chief selection cycle requires a term, route, shortlist and source reference';
  END IF;
  IF p_selection_route='service_year_interview'
     AND (p_cohort_year IS NULL OR p_cohort_year NOT BETWEEN 30 AND 35
          OR jsonb_array_length(p_shortlist) NOT BETWEEN 1 AND 3) THEN
    RAISE EXCEPTION 'service-year interview cycle requires one to three candidates in cohort 30–35';
  ELSIF p_selection_route='highest_rank_below_30_years'
     AND (p_cohort_year IS NOT NULL OR jsonb_array_length(p_shortlist)<>1) THEN
    RAISE EXCEPTION 'below-30 fallback cycle requires exactly one candidate and no cohort year';
  END IF;

  SELECT * INTO STRICT v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'Chief selection cycle requires a running, player-present game';
  END IF;
  SELECT * INTO STRICT v_term FROM sw_police.chief_term
  WHERE term_id=p_outgoing_term_id FOR SHARE;
  SELECT e.event_kind INTO v_terminal_kind
  FROM sw_police.chief_term_event e
  WHERE e.term_id=p_outgoing_term_id
    AND (
      (e.event_kind='renewal_rejected'
        AND e.effective_tick=v_term.ends_at_tick_exclusive-1)
      OR
      (e.event_kind='term_ended_retirement'
        AND e.effective_tick=v_term.ends_at_tick_exclusive)
    )
  ORDER BY e.chief_term_event_id DESC
  LIMIT 1;
  IF v_terminal_kind IS NULL THEN
    RAISE EXCEPTION 'Chief succession requires a rejected renewal or mandatory-retirement event at the correct term boundary';
  END IF;
  IF v_runtime.world_tick<>v_term.ends_at_tick_exclusive THEN
    RAISE EXCEPTION 'Chief succession cycle must open at the outgoing term exclusive boundary';
  END IF;

  SELECT * INTO v_existing FROM sw_police.chief_selection_cycle
  WHERE source_ref=p_source_ref OR cycle_id=p_cycle_id;
  IF FOUND THEN
    IF v_existing.cycle_id<>p_cycle_id
       OR v_existing.outgoing_term_id<>p_outgoing_term_id
       OR v_existing.selection_route<>p_selection_route
       OR v_existing.cohort_year IS DISTINCT FROM p_cohort_year
       OR v_existing.shortlist IS DISTINCT FROM p_shortlist THEN
      RAISE EXCEPTION 'Chief selection cycle source reference or identity is already bound to different content';
    END IF;
    RETURN v_existing.cycle_id;
  END IF;

  IF EXISTS (SELECT 1 FROM sw_police.chief_selection_cycle WHERE outgoing_term_id=p_outgoing_term_id) THEN
    RAISE EXCEPTION 'outgoing Chief term already has a selection cycle';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_shortlist)
  LOOP
    v_count:=v_count+1;
    IF jsonb_typeof(v_item)<>'object'
       OR NULLIF(v_item->>'personnel_id','') IS NULL
       OR NULLIF(v_item->>'service_number','') IS NULL
       OR NULLIF(v_item->>'rank_order','') IS NULL
       OR NULLIF(v_item->>'service_year','') IS NULL THEN
      RAISE EXCEPTION 'each frozen shortlist entry requires personnel_id, service_number, rank_order and service_year';
    END IF;
    v_personnel_id:=(v_item->>'personnel_id')::uuid;
    v_rank_order:=(v_item->>'rank_order')::integer;
    v_service_year:=(v_item->>'service_year')::integer;
    v_service_number:=btrim(v_item->>'service_number');
    IF v_rank_order NOT BETWEEN 1 AND 9 OR v_service_year NOT BETWEEN 1 AND 35
       OR v_service_number='' OR length(v_service_number)>80 THEN
      RAISE EXCEPTION 'frozen shortlist entry has an invalid rank, service year or service number';
    END IF;
    IF v_rank_order>v_previous_rank
       OR (v_rank_order=v_previous_rank AND v_previous_id IS NOT NULL
           AND v_personnel_id<=v_previous_id) THEN
      RAISE EXCEPTION 'frozen shortlist must be ordered by descending substantive rank and stable personnel identity';
    END IF;
    v_previous_rank:=v_rank_order;
    v_previous_id:=v_personnel_id;

    SELECT rd.rank_order INTO STRICT v_live_rank
    FROM sw_police.career_rank_assignment ra
    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
    JOIN sw_police.career_episode ce ON ce.career_id=ra.career_id
      AND ce.personnel_id=ra.personnel_id AND ce.career_status='active'
    WHERE ra.personnel_id=v_personnel_id
      AND ra.assignment_type='substantive'
      AND ra.effective_from_tick<=v_runtime.world_tick
      AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>v_runtime.world_tick)
      AND ce.started_tick<=v_runtime.world_tick;
    IF v_live_rank<>v_rank_order THEN
      RAISE EXCEPTION 'frozen shortlist rank does not match current substantive rank';
    END IF;
    SELECT service_state INTO STRICT v_service_state
    FROM sw_police.personnel_service_at_tick(v_personnel_id,v_runtime.world_tick);
    IF v_service_state NOT IN ('active','probationary','leave','notice') THEN
      RAISE EXCEPTION 'frozen shortlist contains a non-serving officer';
    END IF;

    SELECT p.person_id,h.life_status,h.scope_status
      INTO v_person_id,v_life_status,v_scope_status
    FROM sw_police.personnel p
    CROSS JOIN LATERAL sw_people.population_state_at_tick(p.person_id,v_runtime.world_tick) h
    WHERE p.personnel_id=v_personnel_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'frozen shortlist candidate has no historical BP03 life/scope state at the selection tick';
    END IF;
    IF v_life_status<>1 OR v_scope_status<>1 THEN
      RAISE EXCEPTION 'frozen shortlist candidate is not living and included in the Saltwater population at the selection tick';
    END IF;
    IF p_selection_route='service_year_interview' AND v_service_year<>p_cohort_year THEN
      RAISE EXCEPTION 'all shortlisted candidates must belong to the selected first eligible service-year cohort';
    ELSIF p_selection_route='highest_rank_below_30_years' AND v_service_year>=30 THEN
      RAISE EXCEPTION 'below-30 fallback candidate must have fewer than 30 completed service years';
    END IF;
  END LOOP;

  v_snapshot:=p_shortlist;
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='BP05_CHIEF_SELECTION_CYCLE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'personnel',p_source_ref,
    jsonb_build_object('cycle_id',p_cycle_id,'outgoing_term_id',p_outgoing_term_id,
      'selection_route',p_selection_route,'cohort_year',p_cohort_year,'shortlist',v_snapshot),
    'SW-BP05:CHIEF-SELECTION-CYCLE:'||p_source_ref
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.chief_selection_cycle(
    cycle_id,outgoing_term_id,opened_tick,selection_route,cohort_year,
    shortlist,source_event_id,source_ref
  ) VALUES (
    p_cycle_id,p_outgoing_term_id,v_runtime.world_tick,p_selection_route,
    p_cohort_year,v_snapshot,v_event_id,p_source_ref
  );
  RETURN p_cycle_id;
END
$bp05$;

CREATE FUNCTION sw_police.record_chief_interview_assessment(
  p_assessment_id uuid,
  p_cycle_id uuid,
  p_personnel_id uuid,
  p_assessor_ref text,
  p_metrics jsonb,
  p_source_ref text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp05$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_cycle sw_police.chief_selection_cycle%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_existing sw_police.chief_interview_assessment%ROWTYPE;
BEGIN
  IF p_assessment_id IS NULL OR p_cycle_id IS NULL OR p_personnel_id IS NULL
     OR length(btrim(coalesce(p_assessor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 240
     OR NOT sw_police.valid_chief_interview_metrics(p_metrics) THEN
    RAISE EXCEPTION 'Chief interview assessment requires a cycle candidate, assessor, source and exactly six scores from 0 to 100';
  END IF;
  SELECT * INTO STRICT v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'Chief interview assessment requires a running, player-present game';
  END IF;
  SELECT * INTO STRICT v_cycle FROM sw_police.chief_selection_cycle
  WHERE cycle_id=p_cycle_id FOR SHARE;
  IF v_runtime.world_tick<>v_cycle.opened_tick THEN
    RAISE EXCEPTION 'Chief interview assessments must be recorded in the selection-cycle tick';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_cycle.shortlist) x
    WHERE (x->>'personnel_id')::uuid=p_personnel_id
  ) THEN
    RAISE EXCEPTION 'interview candidate is not in the frozen shortlist';
  END IF;

  SELECT * INTO v_existing FROM sw_police.chief_interview_assessment
  WHERE source_ref=p_source_ref OR (selection_cycle_id=p_cycle_id AND personnel_id=p_personnel_id);
  IF FOUND THEN
    IF v_existing.assessment_id<>p_assessment_id
       OR v_existing.selection_cycle_id<>p_cycle_id
       OR v_existing.personnel_id<>p_personnel_id
       OR v_existing.assessor_ref<>p_assessor_ref
       OR v_existing.metrics IS DISTINCT FROM p_metrics THEN
      RAISE EXCEPTION 'Chief interview assessment source or candidate is already bound to different content';
    END IF;
    RETURN v_existing.assessment_id;
  END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='BP05_CHIEF_INTERVIEW_ASSESSED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'personnel',p_source_ref,
    jsonb_build_object('assessment_id',p_assessment_id,'cycle_id',p_cycle_id,
      'personnel_id',p_personnel_id,'assessor_ref',p_assessor_ref,'metrics',p_metrics),
    'SW-BP05:CHIEF-INTERVIEW:'||p_source_ref
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.chief_interview_assessment(
    assessment_id,selection_cycle_id,personnel_id,assessed_tick,
    assessor_ref,metrics,source_ref
  ) VALUES (
    p_assessment_id,p_cycle_id,p_personnel_id,v_runtime.world_tick,
    p_assessor_ref,p_metrics,p_source_ref
  );
  RETURN p_assessment_id;
END
$bp05$;

REVOKE ALL ON FUNCTION sw_police.record_chief_selection_cycle(uuid,uuid,text,integer,jsonb,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_police.record_chief_interview_assessment(uuid,uuid,uuid,text,jsonb,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.record_chief_selection_cycle(uuid,uuid,text,integer,jsonb,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_chief_interview_assessment(uuid,uuid,uuid,text,jsonb,text) TO sw_game_command;
REVOKE ALL ON sw_police.chief_selection_cycle,sw_police.chief_interview_assessment FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.chief_selection_cycle,sw_police.chief_interview_assessment TO sw_game_command;

COMMENT ON TABLE sw_police.chief_selection_cycle IS
  'Append-only BP05 succession cycle tied to an outgoing Chief term. The JSON shortlist is a frozen snapshot of the first eligible service-year cohort and top substantive ranks, verified against BP06/BP07 current records when recorded.';
COMMENT ON FUNCTION sw_police.record_chief_interview_assessment(uuid,uuid,uuid,text,jsonb,text) IS
  'Records a six-dimension interview only for a candidate in the frozen shortlist of a real, current-tick BP05 selection cycle.';

COMMIT;
