-- BP05 command succession and temporary acting command authority.
-- Depends on BP05 architecture (0023/0041), BP06 service records (0024),
-- and BP07 career/post history (0025). Chief succession remains governed
-- exclusively by the dedicated BP05 service-year selection procedure.
BEGIN;

CREATE TABLE sw_police.acting_command_appointment (
  acting_command_appointment_id text PRIMARY KEY,
  command_post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  acting_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  substantive_post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  source_career_appointment_id uuid NOT NULL
    REFERENCES sw_police.career_post_appointment(position_appointment_id),
  authoriser_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  authoriser_post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  expected_end_tick bigint NOT NULL CHECK(expected_end_tick>effective_from_tick),
  scope_ref text NOT NULL,
  delegated_authorities text[] NOT NULL CHECK(cardinality(delegated_authorities)>0),
  limitations text[] NOT NULL CHECK(cardinality(limitations)>0),
  handover_ref text NOT NULL,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(command_post_id<>substantive_post_id),
  CHECK(length(trim(scope_ref))>0 AND length(trim(handover_ref))>0
    AND length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);
CREATE INDEX acting_command_appointment_post_history_idx
  ON sw_police.acting_command_appointment(command_post_id,effective_from_tick DESC);
CREATE INDEX acting_command_appointment_person_history_idx
  ON sw_police.acting_command_appointment(acting_personnel_id,effective_from_tick DESC);

CREATE TABLE sw_police.acting_command_appointment_event (
  acting_command_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  acting_command_appointment_id text NOT NULL
    REFERENCES sw_police.acting_command_appointment(acting_command_appointment_id),
  event_kind text NOT NULL CHECK(event_kind IN ('terminated')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(acting_command_appointment_id,event_kind),
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);
CREATE INDEX acting_command_event_history_idx
  ON sw_police.acting_command_appointment_event(acting_command_appointment_id,effective_tick);

CREATE FUNCTION sw_police.reject_acting_command_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp05$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new command event',TG_TABLE_NAME;
END
$bp05$;
CREATE TRIGGER acting_command_appointment_immutable
BEFORE UPDATE OR DELETE ON sw_police.acting_command_appointment
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_acting_command_history_mutation();
CREATE TRIGGER acting_command_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.acting_command_appointment_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_acting_command_history_mutation();
CREATE TRIGGER acting_command_appointment_no_truncate
BEFORE TRUNCATE ON sw_police.acting_command_appointment
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_acting_command_history_mutation();
CREATE TRIGGER acting_command_event_no_truncate
BEFORE TRUNCATE ON sw_police.acting_command_appointment_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_acting_command_history_mutation();

-- Ordinary command succession is drawn from occupied direct-report posts.
-- Highest eligible substantive rank wins; service-start tick breaks rank ties,
-- then stable personnel UUID. Chief selection is expressly excluded.
CREATE FUNCTION sw_police.command_succession_candidates(p_command_post_id text,p_tick bigint)
RETURNS TABLE (
  candidate_personnel_id uuid,
  candidate_source_post_id text,
  source_career_appointment_id uuid,
  substantive_rank_code text,
  substantive_rank_order smallint,
  service_start_tick bigint
)
LANGUAGE plpgsql STABLE
AS $bp05$
DECLARE
  v_position_code text;
BEGIN
  IF p_tick<0 THEN
    RAISE EXCEPTION 'succession query tick must be non-negative';
  END IF;
  SELECT d.position_code INTO v_position_code
  FROM sw_police.authorised_post p
  JOIN sw_police.position_definition d USING(position_id)
  WHERE p.post_id=p_command_post_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown command post %',p_command_post_id;
  END IF;
  IF v_position_code='CHIEF_OF_POLICE' THEN
    RETURN;
  END IF;

  RETURN QUERY
  WITH eligible AS (
    SELECT DISTINCT ON (cpa.personnel_id)
      cpa.personnel_id,cpa.post_id,cpa.position_appointment_id,
      r.rank_code,r.rank_order,se.effective_from_tick
    FROM sw_police.position_reporting_relationship rel
    JOIN sw_police.career_post_appointment cpa
      ON cpa.post_id=rel.subordinate_post_id
     AND cpa.appointment_type='substantive'
     AND cpa.effective_from_tick<=p_tick
     AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_tick)
    JOIN sw_police.personnel_service_current se
      ON se.personnel_id=cpa.personnel_id
     AND se.personnel_category='sworn_officer'
     AND se.service_state='active'
     AND se.life_status=1 AND se.scope_status=1
    JOIN sw_police.career_current_rank cr
      ON cr.personnel_id=cpa.personnel_id
     AND cr.assignment_type='substantive'
     AND cr.effective_from_tick<=p_tick
    JOIN sw_police.rank_definition r ON r.rank_code=cr.rank_code
    JOIN sw_police.authorised_post target_post ON target_post.post_id=p_command_post_id
    JOIN sw_police.position_definition target_position
      ON target_position.position_id=target_post.position_id
    WHERE rel.supervisor_post_id=p_command_post_id
      AND rel.relationship_type='direct_line_management'
      AND rel.effective_from_tick<=p_tick
      AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=p_tick)
      AND r.rank_order BETWEEN target_position.minimum_rank_order AND target_position.maximum_rank_order
    ORDER BY cpa.personnel_id,cpa.effective_from_tick DESC,cpa.position_appointment_id DESC
  )
  SELECT e.personnel_id,e.post_id,e.position_appointment_id,
         e.rank_code,e.rank_order,e.effective_from_tick
  FROM eligible e
  ORDER BY e.rank_order DESC,e.effective_from_tick ASC,e.personnel_id;
END
$bp05$;

CREATE FUNCTION sw_police.validate_acting_command_appointment()
RETURNS trigger LANGUAGE plpgsql AS $bp05$
DECLARE
  v_position_code text;
  v_best_personnel_id uuid;
  v_supervisor_post_id text;
  v_source_ok boolean;
  v_authoriser_ok boolean;
BEGIN
  SELECT d.position_code INTO v_position_code
  FROM sw_police.authorised_post p
  JOIN sw_police.position_definition d USING(position_id)
  WHERE p.post_id=NEW.command_post_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown command post %',NEW.command_post_id;
  END IF;
  IF v_position_code='CHIEF_OF_POLICE' THEN
    RAISE EXCEPTION 'Police Chief succession must use the dedicated BP05 Chief selection procedure';
  END IF;

  SELECT c.candidate_personnel_id INTO v_best_personnel_id
  FROM sw_police.command_succession_candidates(NEW.command_post_id,NEW.effective_from_tick) c
  ORDER BY c.substantive_rank_order DESC,c.service_start_tick ASC,c.candidate_personnel_id ASC
  LIMIT 1;
  IF v_best_personnel_id IS NULL OR v_best_personnel_id<>NEW.acting_personnel_id THEN
    RAISE EXCEPTION 'acting appointee must be the highest-ranked eligible direct-report candidate at the appointment tick';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment cpa
    JOIN sw_police.personnel_service_current se
      ON se.personnel_id=cpa.personnel_id
     AND se.personnel_category='sworn_officer'
     AND se.service_state='active'
     AND se.life_status=1 AND se.scope_status=1
    WHERE cpa.position_appointment_id=NEW.source_career_appointment_id
      AND cpa.personnel_id=NEW.acting_personnel_id
      AND cpa.post_id=NEW.substantive_post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick<=NEW.effective_from_tick
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=NEW.effective_from_tick)
  ) INTO v_source_ok;
  IF NOT v_source_ok THEN
    RAISE EXCEPTION 'acting command appointment must preserve a current substantive career post';
  END IF;

  WITH RECURSIVE supervisors(post_id,path) AS (
    SELECT rel.supervisor_post_id,ARRAY[rel.supervisor_post_id]::text[]
    FROM sw_police.position_reporting_relationship rel
    WHERE rel.subordinate_post_id=NEW.command_post_id
      AND rel.relationship_type='direct_line_management'
      AND rel.effective_from_tick<=NEW.effective_from_tick
      AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=NEW.effective_from_tick)
    UNION ALL
    SELECT rel.supervisor_post_id,s.path||rel.supervisor_post_id
    FROM supervisors s
    JOIN sw_police.position_reporting_relationship rel
      ON rel.subordinate_post_id=s.post_id
     AND rel.relationship_type='direct_line_management'
     AND rel.effective_from_tick<=NEW.effective_from_tick
     AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=NEW.effective_from_tick)
    WHERE NOT rel.supervisor_post_id=ANY(s.path)
  )
  SELECT EXISTS (
    SELECT 1
    FROM supervisors s
    JOIN sw_police.career_post_appointment cpa
      ON cpa.post_id=s.post_id
     AND cpa.appointment_type='substantive'
     AND cpa.effective_from_tick<=NEW.effective_from_tick
     AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=NEW.effective_from_tick)
    JOIN sw_police.personnel_service_current se
      ON se.personnel_id=cpa.personnel_id
     AND se.personnel_category='sworn_officer'
     AND se.service_state='active'
     AND se.life_status=1 AND se.scope_status=1
    WHERE s.post_id=NEW.authoriser_post_id
      AND cpa.personnel_id=NEW.authoriser_personnel_id
  ) INTO v_authoriser_ok;
  IF NOT v_authoriser_ok THEN
    RAISE EXCEPTION 'acting command authoriser must be an active substantive holder of a superior post in the command chain';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.acting_command_appointment a
    WHERE (a.command_post_id=NEW.command_post_id OR a.acting_personnel_id=NEW.acting_personnel_id)
      AND a.effective_from_tick<NEW.expected_end_tick
      AND a.expected_end_tick>NEW.effective_from_tick
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.acting_command_appointment_event e
        WHERE e.acting_command_appointment_id=a.acting_command_appointment_id
          AND e.event_kind='terminated'
          AND e.effective_tick<=NEW.effective_from_tick
      )
  ) THEN
    RAISE EXCEPTION 'acting command appointment overlaps an existing command assignment';
  END IF;
  RETURN NEW;
END
$bp05$;
CREATE TRIGGER acting_command_appointment_validate
BEFORE INSERT ON sw_police.acting_command_appointment
FOR EACH ROW EXECUTE FUNCTION sw_police.validate_acting_command_appointment();

-- Keep the existing BP05 delegation ledger in sync with the richer acting
-- command appointment. The officer's substantive rank and career post do not change.
CREATE FUNCTION sw_police.record_acting_command_delegation()
RETURNS trigger LANGUAGE plpgsql AS $bp05$
BEGIN
  INSERT INTO sw_police.command_delegation(
    delegation_id,delegator_personnel_id,delegate_personnel_id,authority_code,
    scope_ref,effective_from_tick,effective_to_tick,source_ref
  ) VALUES (
    'SWPS-CMD-ACT-'||NEW.acting_command_appointment_id,
    NEW.authoriser_personnel_id,NEW.acting_personnel_id,'ACTING_COMMAND',
    NEW.scope_ref,NEW.effective_from_tick,NEW.expected_end_tick,NEW.source_ref
  );
  RETURN NEW;
END
$bp05$;
CREATE TRIGGER acting_command_delegation_record
AFTER INSERT ON sw_police.acting_command_appointment
FOR EACH ROW EXECUTE FUNCTION sw_police.record_acting_command_delegation();

CREATE TABLE sw_police.command_delegation_termination (
  delegation_termination_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  delegation_id text NOT NULL REFERENCES sw_police.command_delegation(delegation_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(delegation_id),
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);
CREATE FUNCTION sw_police.command_delegation_at_tick(p_tick bigint)
RETURNS SETOF sw_police.command_delegation
LANGUAGE sql STABLE
AS $bp05$
  SELECT d.*
  FROM sw_police.command_delegation d
  WHERE p_tick>=d.effective_from_tick
    AND (d.effective_to_tick IS NULL OR p_tick<d.effective_to_tick)
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.command_delegation_termination t
      WHERE t.delegation_id=d.delegation_id AND t.effective_tick<=p_tick
    )
  ORDER BY d.delegation_id
$bp05$;
CREATE TRIGGER command_delegation_termination_immutable
BEFORE UPDATE OR DELETE ON sw_police.command_delegation_termination
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_acting_command_history_mutation();
CREATE TRIGGER command_delegation_termination_no_truncate
BEFORE TRUNCATE ON sw_police.command_delegation_termination
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_acting_command_history_mutation();

CREATE FUNCTION sw_police.end_acting_command_appointment(
  p_appointment_id text,p_effective_tick bigint,p_actor_ref text,
  p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
AS $bp05$
DECLARE
  v_appointment sw_police.acting_command_appointment%ROWTYPE;
  v_event_id bigint;
  v_delegation_id text;
  v_existing sw_police.acting_command_appointment_event%ROWTYPE;
BEGIN
  SELECT * INTO v_existing
  FROM sw_police.acting_command_appointment_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.acting_command_appointment_id<>p_appointment_id
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'acting command termination idempotency key conflicts with prior request';
    END IF;
    RETURN v_existing.acting_command_event_id;
  END IF;
  IF length(trim(coalesce(p_actor_ref,'')))=0 OR length(trim(coalesce(p_authority_ref,'')))=0
     OR length(trim(coalesce(p_reason,'')))=0 OR length(trim(coalesce(p_source_ref,'')))=0
     OR length(trim(coalesce(p_idempotency_key,'')))=0 THEN
    RAISE EXCEPTION 'termination provenance and idempotency key are required';
  END IF;
  SELECT * INTO v_appointment
  FROM sw_police.acting_command_appointment
  WHERE acting_command_appointment_id=p_appointment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown acting command appointment %',p_appointment_id;
  END IF;
  IF p_effective_tick<=v_appointment.effective_from_tick
     OR p_effective_tick>=v_appointment.expected_end_tick THEN
    RAISE EXCEPTION 'early termination tick must fall strictly within the appointment interval';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.acting_command_appointment_event
    WHERE acting_command_appointment_id=p_appointment_id AND event_kind='terminated'
  ) THEN
    RAISE EXCEPTION 'acting command appointment has already been terminated';
  END IF;
  INSERT INTO sw_police.acting_command_appointment_event(
    acting_command_appointment_id,event_kind,effective_tick,actor_ref,
    authority_ref,reason,source_ref,idempotency_key
  ) VALUES (
    p_appointment_id,'terminated',p_effective_tick,p_actor_ref,
    p_authority_ref,p_reason,p_source_ref,p_idempotency_key
  ) RETURNING acting_command_event_id INTO v_event_id;
  v_delegation_id:='SWPS-CMD-ACT-'||v_appointment.acting_command_appointment_id;
  INSERT INTO sw_police.command_delegation_termination(
    delegation_id,effective_tick,actor_ref,authority_ref,reason,source_ref,idempotency_key
  ) VALUES (
    v_delegation_id,p_effective_tick,p_actor_ref,p_authority_ref,p_reason,
    p_source_ref,p_idempotency_key||':delegation'
  );
  RETURN v_event_id;
END
$bp05$;

CREATE FUNCTION sw_police.acting_command_authority_at_tick(p_tick bigint)
RETURNS SETOF sw_police.acting_command_appointment
LANGUAGE sql STABLE
AS $bp05$
  SELECT a.*
  FROM sw_police.acting_command_appointment a
  WHERE p_tick>=a.effective_from_tick
    AND p_tick<a.expected_end_tick
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.acting_command_appointment_event e
      WHERE e.acting_command_appointment_id=a.acting_command_appointment_id
        AND e.event_kind='terminated'
        AND e.effective_tick<=p_tick
    )
  ORDER BY a.command_post_id,a.effective_from_tick DESC
$bp05$;

COMMIT;
