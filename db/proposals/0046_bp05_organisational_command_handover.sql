-- BP05 organisational command handover.
-- This is the permanent organisational command-post continuity record. It is
-- separate from BP12 incident command handover and does not create incidents.
-- Supports substantive-post and acting-command authority transitions.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('ORGANISATIONAL_COMMAND_HANDOVER_RECORDED',
        'Accepted BP05 organisational command handover recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.organisation_command_handover (
  organisation_command_handover_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  handover_ref text NOT NULL UNIQUE,
  command_post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  outgoing_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  incoming_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  outgoing_authority_type text NOT NULL CHECK(outgoing_authority_type IN ('substantive','acting')),
  incoming_authority_type text NOT NULL CHECK(incoming_authority_type IN ('substantive','acting')),
  outgoing_position_appointment_id uuid REFERENCES sw_police.career_post_appointment(position_appointment_id),
  incoming_position_appointment_id uuid REFERENCES sw_police.career_post_appointment(position_appointment_id),
  outgoing_acting_appointment_id text REFERENCES sw_police.acting_command_appointment(acting_command_appointment_id),
  incoming_acting_appointment_id text REFERENCES sw_police.acting_command_appointment(acting_command_appointment_id),
  authoriser_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  authoriser_post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>0),
  prepared_by_ref text NOT NULL,
  authority_ref text NOT NULL,
  source_ref text NOT NULL,
  handover_document jsonb NOT NULL CHECK(jsonb_typeof(handover_document)='object'),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(outgoing_personnel_id<>incoming_personnel_id),
  CHECK(
    (outgoing_authority_type='substantive'
      AND outgoing_position_appointment_id IS NOT NULL
      AND outgoing_acting_appointment_id IS NULL)
    OR
    (outgoing_authority_type='acting'
      AND outgoing_position_appointment_id IS NULL
      AND outgoing_acting_appointment_id IS NOT NULL)
  ),
  CHECK(
    (incoming_authority_type='substantive'
      AND incoming_position_appointment_id IS NOT NULL
      AND incoming_acting_appointment_id IS NULL)
    OR
    (incoming_authority_type='acting'
      AND incoming_position_appointment_id IS NULL
      AND incoming_acting_appointment_id IS NOT NULL)
  ),
  CHECK(length(trim(handover_ref))>0 AND length(trim(prepared_by_ref))>0
    AND length(trim(authority_ref))>0 AND length(trim(source_ref))>0
    AND length(trim(idempotency_key))>0)
);
CREATE INDEX organisation_command_handover_post_history_idx
  ON sw_police.organisation_command_handover(command_post_id,effective_tick DESC,
                                               organisation_command_handover_id DESC);
CREATE INDEX organisation_command_handover_person_history_idx
  ON sw_police.organisation_command_handover(incoming_personnel_id,effective_tick DESC);

CREATE FUNCTION sw_police.reject_organisation_command_handover_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp05$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new organisational command event',TG_TABLE_NAME;
END
$bp05$;
CREATE TRIGGER organisation_command_handover_immutable
BEFORE UPDATE OR DELETE ON sw_police.organisation_command_handover
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_organisation_command_handover_mutation();
CREATE TRIGGER organisation_command_handover_no_truncate
BEFORE TRUNCATE ON sw_police.organisation_command_handover
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_organisation_command_handover_mutation();

CREATE FUNCTION sw_police.organisation_command_outgoing_authority_valid(
  p_command_post_id text,p_personnel_id uuid,p_authority_type text,
  p_position_appointment_id uuid,p_acting_appointment_id text,p_effective_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE
AS $bp05$
  SELECT CASE WHEN p_authority_type='substantive' THEN EXISTS (
    SELECT 1
    FROM sw_police.career_post_appointment cpa
    JOIN sw_police.position_definition pd ON pd.position_id=cpa.position_id
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,p_effective_tick-1) svc
      ON svc.personnel_category='sworn_officer' AND svc.service_state='active'
    JOIN LATERAL (
      SELECT ce.resulting_status
      FROM sw_police.career_event ce
      WHERE ce.career_id=cpa.career_id AND ce.effective_tick<=p_effective_tick-1
        AND ce.resulting_status IS NOT NULL
      ORDER BY ce.effective_tick DESC,ce.career_event_id DESC LIMIT 1
    ) cs ON cs.resulting_status='active'
    JOIN LATERAL (
      SELECT ra.rank_code
      FROM sw_police.career_rank_assignment ra
      WHERE ra.career_id=cpa.career_id AND ra.personnel_id=cpa.personnel_id
        AND ra.assignment_type='substantive'
        AND ra.effective_from_tick<=p_effective_tick-1
        AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_tick-1)
      ORDER BY ra.effective_from_tick DESC,ra.rank_assignment_id DESC LIMIT 1
    ) rr ON true
    JOIN sw_police.rank_definition rd ON rd.rank_code=rr.rank_code
    WHERE cpa.position_appointment_id=p_position_appointment_id
      AND cpa.personnel_id=p_personnel_id
      AND cpa.post_id=p_command_post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick<=p_effective_tick-1
      AND cpa.effective_to_tick=p_effective_tick-1
      AND rd.rank_order BETWEEN pd.minimum_rank_order AND pd.maximum_rank_order
  ) ELSE EXISTS (
    SELECT 1
    FROM sw_police.acting_command_appointment a
    WHERE a.acting_command_appointment_id=p_acting_appointment_id
      AND a.command_post_id=p_command_post_id
      AND a.acting_personnel_id=p_personnel_id
      AND a.effective_from_tick<p_effective_tick
      AND a.expected_end_tick>=p_effective_tick
      AND (a.expected_end_tick=p_effective_tick OR EXISTS (
        SELECT 1 FROM sw_police.acting_command_appointment_event ended
        WHERE ended.acting_command_appointment_id=a.acting_command_appointment_id
          AND ended.event_kind='terminated' AND ended.effective_tick=p_effective_tick
      ))
      AND EXISTS (
        SELECT 1 FROM sw_police.personnel_service_at_tick(p_personnel_id,p_effective_tick-1) svc
        WHERE svc.personnel_category='sworn_officer' AND svc.service_state='active'
      )
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.acting_command_appointment_event e
        WHERE e.acting_command_appointment_id=a.acting_command_appointment_id
          AND e.event_kind='terminated' AND e.effective_tick<p_effective_tick
      )
  ) END
$bp05$;

CREATE FUNCTION sw_police.organisation_command_incoming_authority_valid(
  p_command_post_id text,p_personnel_id uuid,p_authority_type text,
  p_position_appointment_id uuid,p_acting_appointment_id text,p_effective_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE
AS $bp05$
  SELECT CASE WHEN p_authority_type='substantive' THEN EXISTS (
    SELECT 1
    FROM sw_police.career_post_appointment cpa
    JOIN sw_police.position_definition pd ON pd.position_id=cpa.position_id
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,p_effective_tick) svc
      ON svc.personnel_category='sworn_officer' AND svc.service_state='active'
    JOIN LATERAL (
      SELECT ce.resulting_status
      FROM sw_police.career_event ce
      WHERE ce.career_id=cpa.career_id AND ce.effective_tick<=p_effective_tick
        AND ce.resulting_status IS NOT NULL
      ORDER BY ce.effective_tick DESC,ce.career_event_id DESC LIMIT 1
    ) cs ON cs.resulting_status='active'
    JOIN LATERAL (
      SELECT ra.rank_code
      FROM sw_police.career_rank_assignment ra
      WHERE ra.career_id=cpa.career_id AND ra.personnel_id=cpa.personnel_id
        AND ra.assignment_type='substantive'
        AND ra.effective_from_tick<=p_effective_tick
        AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_tick)
      ORDER BY ra.effective_from_tick DESC,ra.rank_assignment_id DESC LIMIT 1
    ) rr ON true
    JOIN sw_police.rank_definition rd ON rd.rank_code=rr.rank_code
    WHERE cpa.position_appointment_id=p_position_appointment_id
      AND cpa.personnel_id=p_personnel_id
      AND cpa.post_id=p_command_post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick=p_effective_tick
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_effective_tick)
      AND rd.rank_order BETWEEN pd.minimum_rank_order AND pd.maximum_rank_order
  ) ELSE EXISTS (
    SELECT 1
    FROM sw_police.acting_command_appointment a
    WHERE a.acting_command_appointment_id=p_acting_appointment_id
      AND a.command_post_id=p_command_post_id
      AND a.acting_personnel_id=p_personnel_id
      AND a.effective_from_tick=p_effective_tick
      AND a.expected_end_tick>p_effective_tick
      AND EXISTS (
        SELECT 1 FROM sw_police.personnel_service_at_tick(p_personnel_id,p_effective_tick) svc
        WHERE svc.personnel_category='sworn_officer' AND svc.service_state='active'
      )
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.acting_command_appointment_event e
        WHERE e.acting_command_appointment_id=a.acting_command_appointment_id
          AND e.event_kind='terminated' AND e.effective_tick<=p_effective_tick
      )
  ) END
$bp05$;

CREATE FUNCTION sw_police.organisation_command_handover_authoriser_valid(
  p_command_post_id text,p_authoriser_personnel_id uuid,
  p_authoriser_post_id text,p_effective_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE
AS $bp05$
  WITH RECURSIVE supervisors(post_id,path) AS (
    SELECT rel.supervisor_post_id,ARRAY[rel.supervisor_post_id]::text[]
    FROM sw_police.position_reporting_relationship rel
    WHERE rel.subordinate_post_id=p_command_post_id
      AND rel.relationship_type='direct_line_management'
      AND rel.effective_from_tick<=p_effective_tick
      AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=p_effective_tick)
    UNION ALL
    SELECT rel.supervisor_post_id,s.path||rel.supervisor_post_id
    FROM supervisors s
    JOIN sw_police.position_reporting_relationship rel
      ON rel.subordinate_post_id=s.post_id
     AND rel.relationship_type='direct_line_management'
     AND rel.effective_from_tick<=p_effective_tick
     AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=p_effective_tick)
    WHERE NOT rel.supervisor_post_id=ANY(s.path)
  )
  SELECT EXISTS (
    SELECT 1 FROM supervisors s
    JOIN sw_police.career_post_appointment cpa
      ON cpa.post_id=s.post_id AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick<=p_effective_tick
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_effective_tick)
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,p_effective_tick) svc
      ON svc.personnel_category='sworn_officer' AND svc.service_state='active'
    JOIN LATERAL (
      SELECT ce.resulting_status FROM sw_police.career_event ce
      WHERE ce.career_id=cpa.career_id AND ce.effective_tick<=p_effective_tick
        AND ce.resulting_status IS NOT NULL
      ORDER BY ce.effective_tick DESC,ce.career_event_id DESC LIMIT 1
    ) cs ON cs.resulting_status='active'
    WHERE s.post_id=p_authoriser_post_id
      AND cpa.personnel_id=p_authoriser_personnel_id
  )
$bp05$;

CREATE FUNCTION sw_police.record_organisation_command_handover(
  p_command_post_id text,
  p_handover_ref text,
  p_outgoing_personnel_id uuid,
  p_incoming_personnel_id uuid,
  p_outgoing_authority_type text,
  p_incoming_authority_type text,
  p_outgoing_position_appointment_id uuid,
  p_incoming_position_appointment_id uuid,
  p_outgoing_acting_appointment_id text,
  p_incoming_acting_appointment_id text,
  p_authoriser_personnel_id uuid,
  p_authoriser_post_id text,
  p_prepared_by_ref text,
  p_authority_ref text,
  p_source_ref text,
  p_effective_tick bigint,
  p_handover_document jsonb,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql AS $bp05$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_prior sw_police.organisation_command_handover%ROWTYPE;
  v_event_type_id smallint;
  v_event_id bigint;
  v_handover_id bigint;
  v_position_code text;
  v_command_post_ok boolean:=false;
  v_outgoing_ok boolean:=false;
  v_incoming_ok boolean:=false;
  v_authoriser_ok boolean:=false;
  v_outgoing_post text;
  v_incoming_post text;
  v_outgoing_position text;
  v_incoming_position text;
BEGIN
  IF p_command_post_id IS NULL OR length(trim(p_command_post_id))=0
     OR p_handover_ref IS NULL OR p_handover_ref !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_outgoing_personnel_id IS NULL OR p_incoming_personnel_id IS NULL
     OR p_outgoing_personnel_id=p_incoming_personnel_id
     OR p_outgoing_authority_type NOT IN ('substantive','acting')
     OR p_incoming_authority_type NOT IN ('substantive','acting')
     OR p_authoriser_personnel_id IS NULL OR p_authoriser_post_id IS NULL
     OR p_prepared_by_ref IS NULL OR length(trim(p_prepared_by_ref))=0
     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0
     OR p_effective_tick IS NULL OR p_effective_tick<1
     OR p_handover_document IS NULL OR jsonb_typeof(p_handover_document)<>'object'
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid organisational command handover identity or provenance';
  END IF;

  IF (p_outgoing_authority_type='substantive'
        AND (p_outgoing_position_appointment_id IS NULL OR p_outgoing_acting_appointment_id IS NOT NULL))
     OR (p_outgoing_authority_type='acting'
        AND (p_outgoing_position_appointment_id IS NOT NULL OR p_outgoing_acting_appointment_id IS NULL))
     OR (p_incoming_authority_type='substantive'
        AND (p_incoming_position_appointment_id IS NULL OR p_incoming_acting_appointment_id IS NOT NULL))
     OR (p_incoming_authority_type='acting'
        AND (p_incoming_position_appointment_id IS NOT NULL OR p_incoming_acting_appointment_id IS NULL)) THEN
    RAISE EXCEPTION 'authority type must match exactly one appointment reference';
  END IF;

  IF p_handover_document->>'handover_ref' IS DISTINCT FROM p_handover_ref
     OR p_handover_document->>'command_post_id' IS DISTINCT FROM p_command_post_id
     OR p_handover_document->>'outgoing_personnel_id' IS DISTINCT FROM p_outgoing_personnel_id::text
     OR p_handover_document->>'incoming_personnel_id' IS DISTINCT FROM p_incoming_personnel_id::text
     OR p_handover_document->>'prepared_by_ref' IS DISTINCT FROM p_prepared_by_ref
     OR p_handover_document->>'authority_ref' IS DISTINCT FROM p_authority_ref
     OR p_handover_document->>'source_ref' IS DISTINCT FROM p_source_ref
     OR (p_handover_document->>'effective_tick')::bigint IS DISTINCT FROM p_effective_tick
     OR p_handover_document->>'record_status' IS DISTINCT FROM 'PROJECTED_NOT_PERSISTED'
     OR p_handover_document->'read_only' IS DISTINCT FROM 'true'::jsonb
     OR coalesce((p_handover_document->>'handover_ready')::boolean,false) IS NOT TRUE
     OR jsonb_typeof(p_handover_document->'commander_decisions') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_handover_document->'outstanding_actions') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_handover_document->'responsibility_transfers') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_handover_document->'acknowledgements') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'organisational handover document identity or register shape does not reconcile';
  END IF;

  IF NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_handover_document->'responsibility_transfers') t
       WHERE t->>'from_ref'=p_outgoing_personnel_id::text
         AND t->>'to_ref'=p_incoming_personnel_id::text
         AND t->>'command_post_id'=p_command_post_id
     )
     OR NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_handover_document->'acknowledgements') a
       WHERE a->>'recipient_ref'=p_outgoing_personnel_id::text
         AND a->>'acknowledgement'='RELEASED'
         AND a->>'handover_ref'=p_handover_ref
     )
     OR NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_handover_document->'acknowledgements') a
       WHERE a->>'recipient_ref'=p_incoming_personnel_id::text
         AND a->>'acknowledgement'='ACCEPTED'
         AND a->>'handover_ref'=p_handover_ref
     )
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_handover_document->'acknowledgements') a
       WHERE a->>'acknowledgement'='DECLINED'
     ) THEN
    RAISE EXCEPTION 'organisational command handover lacks release, acceptance or responsibility transfer';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_idempotency_key,0));
  SELECT * INTO v_prior FROM sw_police.organisation_command_handover
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.command_post_id<>p_command_post_id
       OR v_prior.handover_ref<>p_handover_ref
       OR v_prior.outgoing_personnel_id<>p_outgoing_personnel_id
       OR v_prior.incoming_personnel_id<>p_incoming_personnel_id
       OR v_prior.outgoing_authority_type<>p_outgoing_authority_type
       OR v_prior.incoming_authority_type<>p_incoming_authority_type
       OR v_prior.outgoing_position_appointment_id IS DISTINCT FROM p_outgoing_position_appointment_id
       OR v_prior.incoming_position_appointment_id IS DISTINCT FROM p_incoming_position_appointment_id
       OR v_prior.outgoing_acting_appointment_id IS DISTINCT FROM p_outgoing_acting_appointment_id
       OR v_prior.incoming_acting_appointment_id IS DISTINCT FROM p_incoming_acting_appointment_id
       OR v_prior.authoriser_personnel_id<>p_authoriser_personnel_id
       OR v_prior.authoriser_post_id<>p_authoriser_post_id
       OR v_prior.effective_tick<>p_effective_tick
       OR v_prior.prepared_by_ref<>p_prepared_by_ref
       OR v_prior.authority_ref<>p_authority_ref
       OR v_prior.source_ref<>p_source_ref
       OR v_prior.handover_document<>jsonb_set(p_handover_document,'{record_status}','"PERSISTED"'::jsonb,true) THEN
      RAISE EXCEPTION 'organisational handover idempotency key conflicts with prior record';
    END IF;
    RETURN v_prior.organisation_command_handover_id;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'organisational command handover requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'organisational command handover cannot be effective before the current simulation tick';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM sw_police.authorised_post p
    JOIN sw_police.position_definition d USING(position_id)
    WHERE p.post_id=p_command_post_id
      AND d.position_code IN
        ('DEPUTY_CHIEF','ASSISTANT_CHIEF','COMMANDER',
         'DIVISION_DIRECTOR','BRANCH_HEAD','UNIT_SUPERVISOR')
  ) INTO v_command_post_ok;
  IF v_command_post_ok IS NOT TRUE THEN
    RAISE EXCEPTION 'organisational handover target must be a canonical non-Chief command post; Chief selection is handled by the dedicated BP05 procedure';
  END IF;

  SELECT sw_police.organisation_command_outgoing_authority_valid(
    p_command_post_id,p_outgoing_personnel_id,p_outgoing_authority_type,
    p_outgoing_position_appointment_id,p_outgoing_acting_appointment_id,p_effective_tick
  ) INTO v_outgoing_ok;
  IF NOT v_outgoing_ok THEN
    RAISE EXCEPTION 'outgoing commander must hold the command post immediately before the handover tick';
  END IF;

  SELECT sw_police.organisation_command_incoming_authority_valid(
    p_command_post_id,p_incoming_personnel_id,p_incoming_authority_type,
    p_incoming_position_appointment_id,p_incoming_acting_appointment_id,p_effective_tick
  ) INTO v_incoming_ok;
  IF NOT v_incoming_ok THEN
    RAISE EXCEPTION 'incoming commander must hold the command post from the handover tick';
  END IF;

  -- Authoriser must be an active substantive holder in the target's superior chain.
  SELECT sw_police.organisation_command_handover_authoriser_valid(
    p_command_post_id,p_authoriser_personnel_id,p_authoriser_post_id,p_effective_tick
  ) INTO v_authoriser_ok;
  IF NOT v_authoriser_ok THEN
    RAISE EXCEPTION 'handover authoriser must hold an active substantive superior post at the effective tick';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type_id
  FROM sw_core.event_type WHERE event_code='ORGANISATIONAL_COMMAND_HANDOVER_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type_id,clock_timestamp(),v_runtime.world_tick,'police_command_post',NULL,
    p_source_ref,jsonb_build_object(
      'handover_ref',p_handover_ref,'command_post_id',p_command_post_id,
      'outgoing_personnel_id',p_outgoing_personnel_id,
      'incoming_personnel_id',p_incoming_personnel_id,
      'effective_tick',p_effective_tick,'authority_ref',p_authority_ref,
      'idempotency_key',p_idempotency_key
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.organisation_command_handover(
    handover_ref,command_post_id,outgoing_personnel_id,incoming_personnel_id,
    outgoing_authority_type,incoming_authority_type,
    outgoing_position_appointment_id,incoming_position_appointment_id,
    outgoing_acting_appointment_id,incoming_acting_appointment_id,
    authoriser_personnel_id,authoriser_post_id,effective_tick,
    prepared_by_ref,authority_ref,source_ref,handover_document,source_event_id,idempotency_key
  ) VALUES (
    p_handover_ref,p_command_post_id,p_outgoing_personnel_id,p_incoming_personnel_id,
    p_outgoing_authority_type,p_incoming_authority_type,
    p_outgoing_position_appointment_id,p_incoming_position_appointment_id,
    p_outgoing_acting_appointment_id,p_incoming_acting_appointment_id,
    p_authoriser_personnel_id,p_authoriser_post_id,p_effective_tick,
    p_prepared_by_ref,p_authority_ref,p_source_ref,
    jsonb_set(p_handover_document,'{record_status}','"PERSISTED"'::jsonb,true),
    v_event_id,p_idempotency_key
  ) RETURNING organisation_command_handover_id INTO v_handover_id;
  RETURN v_handover_id;
END
$bp05$;

CREATE FUNCTION sw_police.organisation_command_handover_history(p_command_post_id text)
RETURNS TABLE(
  organisation_command_handover_id bigint,
  handover_ref text,
  command_post_id text,
  outgoing_personnel_id uuid,
  incoming_personnel_id uuid,
  outgoing_authority_type text,
  incoming_authority_type text,
  effective_tick bigint,
  handover_document jsonb,
  source_event_id bigint,
  recorded_world_tick bigint,
  recorded_at timestamptz
)
LANGUAGE sql STABLE
AS $bp05$
  SELECT h.organisation_command_handover_id,h.handover_ref,h.command_post_id,
    h.outgoing_personnel_id,h.incoming_personnel_id,h.outgoing_authority_type,
    h.incoming_authority_type,h.effective_tick,h.handover_document,
    h.source_event_id,e.world_tick,e.occurred_at
  FROM sw_police.organisation_command_handover h
  JOIN sw_core.simulation_event e ON e.event_id=h.source_event_id
  WHERE p_command_post_id IS NULL OR h.command_post_id=p_command_post_id
  ORDER BY h.effective_tick,h.organisation_command_handover_id
$bp05$;

CREATE FUNCTION sw_police.organisation_command_handover_at_tick(
  p_command_post_id text,p_tick bigint
)
RETURNS SETOF sw_police.organisation_command_handover
LANGUAGE sql STABLE
AS $bp05$
  SELECT h.*
  FROM sw_police.organisation_command_handover h
  WHERE h.command_post_id=p_command_post_id
    AND h.effective_tick<=p_tick
  ORDER BY h.effective_tick DESC,h.organisation_command_handover_id DESC
  LIMIT 1
$bp05$;

COMMIT;

     OR p_outgoing_personnel_id IS NULL OR p_incoming_personnel_id IS NULL
     OR p_outgoing_personnel_id=p_incoming_personnel_id
     OR p_outgoing_authority_type NOT IN ('substantive','acting')
     OR p_incoming_authority_type NOT IN ('substantive','acting')
     OR p_authoriser_personnel_id IS NULL OR p_authoriser_post_id IS NULL
     OR p_prepared_by_ref IS NULL OR length(trim(p_prepared_by_ref))=0
     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0
     OR p_effective_tick IS NULL OR p_effective_tick<1
     OR p_handover_document IS NULL OR jsonb_typeof(p_handover_document)<>'object'
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
    RAISE EXCEPTION 'invalid organisational command handover identity or provenance';
  END IF;

  IF (p_outgoing_authority_type='substantive'
        AND (p_outgoing_position_appointment_id IS NULL OR p_outgoing_acting_appointment_id IS NOT NULL))
     OR (p_outgoing_authority_type='acting'
        AND (p_outgoing_position_appointment_id IS NOT NULL OR p_outgoing_acting_appointment_id IS NULL))
     OR (p_incoming_authority_type='substantive'
        AND (p_incoming_position_appointment_id IS NULL OR p_incoming_acting_appointment_id IS NOT NULL))
     OR (p_incoming_authority_type='acting'
        AND (p_incoming_position_appointment_id IS NOT NULL OR p_incoming_acting_appointment_id IS NULL)) THEN
    RAISE EXCEPTION 'authority type must match exactly one appointment reference';
  END IF;

  IF p_handover_document->>'handover_ref' IS DISTINCT FROM p_handover_ref
     OR p_handover_document->>'command_post_id' IS DISTINCT FROM p_command_post_id
     OR p_handover_document->>'outgoing_personnel_id' IS DISTINCT FROM p_outgoing_personnel_id::text
     OR p_handover_document->>'incoming_personnel_id' IS DISTINCT FROM p_incoming_personnel_id::text
     OR p_handover_document->>'prepared_by_ref' IS DISTINCT FROM p_prepared_by_ref
     OR p_handover_document->>'authority_ref' IS DISTINCT FROM p_authority_ref
     OR p_handover_document->>'source_ref' IS DISTINCT FROM p_source_ref
     OR (p_handover_document->>'effective_tick')::bigint IS DISTINCT FROM p_effective_tick
     OR p_handover_document->>'record_status' IS DISTINCT FROM 'PROJECTED_NOT_PERSISTED'
     OR p_handover_document->'read_only' IS DISTINCT FROM 'true'::jsonb
     OR coalesce((p_handover_document->>'handover_ready')::boolean,false) IS NOT TRUE
     OR jsonb_typeof(p_handover_document->'commander_decisions') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_handover_document->'outstanding_actions') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_handover_document->'responsibility_transfers') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_handover_document->'acknowledgements') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'organisational handover document identity or register shape does not reconcile';
  END IF;

  IF NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_handover_document->'responsibility_transfers') t
       WHERE t->>'from_ref'=p_outgoing_personnel_id::text
         AND t->>'to_ref'=p_incoming_personnel_id::text
         AND t->>'command_post_id'=p_command_post_id
     )
     OR NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_handover_document->'acknowledgements') a
       WHERE a->>'recipient_ref'=p_outgoing_personnel_id::text
         AND a->>'acknowledgement'='RELEASED'
         AND a->>'handover_ref'=p_handover_ref
     )
     OR NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_handover_document->'acknowledgements') a
       WHERE a->>'recipient_ref'=p_incoming_personnel_id::text
         AND a->>'acknowledgement'='ACCEPTED'
         AND a->>'handover_ref'=p_handover_ref
     )
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_handover_document->'acknowledgements') a
       WHERE a->>'acknowledgement'='DECLINED'
     ) THEN
    RAISE EXCEPTION 'organisational command handover lacks release, acceptance or responsibility transfer';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_idempotency_key,0));
  SELECT * INTO v_prior FROM sw_police.organisation_command_handover
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.command_post_id<>p_command_post_id
       OR v_prior.handover_ref<>p_handover_ref
       OR v_prior.outgoing_personnel_id<>p_outgoing_personnel_id
       OR v_prior.incoming_personnel_id<>p_incoming_personnel_id
       OR v_prior.effective_tick<>p_effective_tick
       OR v_prior.source_ref<>p_source_ref
       OR v_prior.handover_document<>jsonb_set(p_handover_document,'{record_status}','"PERSISTED"'::jsonb,true) THEN
      RAISE EXCEPTION 'organisational handover idempotency key conflicts with prior record';
    END IF;
    RETURN v_prior.organisation_command_handover_id;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'organisational command handover requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'organisational command handover cannot be effective before the current simulation tick';
  END IF;

  SELECT d.position_code INTO v_position_code
  FROM sw_police.authorised_post p
  JOIN sw_police.position_definition d USING(position_id)
  WHERE p.post_id=p_command_post_id;
  IF NOT FOUND OR v_position_code NOT IN
    ('DEPUTY_CHIEF','ASSISTANT_CHIEF','COMMANDER',
     'DIVISION_DIRECTOR','BRANCH_HEAD','UNIT_SUPERVISOR') THEN
    RAISE EXCEPTION 'organisational handover target must be a canonical non-Chief command post; Chief selection is handled by the dedicated BP05 procedure';
  END IF;

  -- Outgoing authority must remain valid through the tick immediately before transfer.
  IF p_outgoing_authority_type='substantive' THEN
    SELECT cpa.post_id,cpa.position_id INTO v_outgoing_post,v_outgoing_position
    FROM sw_police.career_post_appointment cpa
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,p_effective_tick-1) s
      ON s.personnel_category='sworn_officer' AND s.service_state='active'
    JOIN LATERAL (
      SELECT ce.resulting_status FROM sw_police.career_event ce
      WHERE ce.career_id=cpa.career_id AND ce.effective_tick<=p_effective_tick-1
        AND ce.resulting_status IS NOT NULL
      ORDER BY ce.effective_tick DESC,ce.career_event_id DESC LIMIT 1
    ) cs ON cs.resulting_status='active'
    JOIN LATERAL (
      SELECT ra.rank_code FROM sw_police.career_rank_assignment ra
      WHERE ra.career_id=cpa.career_id AND ra.personnel_id=cpa.personnel_id
        AND ra.assignment_type='substantive' AND ra.effective_from_tick<=p_effective_tick-1
        AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_tick-1)
      ORDER BY ra.effective_from_tick DESC,ra.rank_assignment_id DESC LIMIT 1
    ) rr ON true
    JOIN sw_police.rank_definition rd ON rd.rank_code=rr.rank_code
    JOIN sw_police.position_definition pd ON pd.position_id=cpa.position_id
    WHERE cpa.position_appointment_id=p_outgoing_position_appointment_id
      AND cpa.personnel_id=p_outgoing_personnel_id
      AND cpa.post_id=p_command_post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick<=p_effective_tick-1
      AND cpa.effective_to_tick=p_effective_tick-1
      AND rd.rank_order BETWEEN pd.minimum_rank_order AND pd.maximum_rank_order;
    v_outgoing_ok:=FOUND;
  ELSE
    SELECT a.command_post_id INTO v_outgoing_post
    FROM sw_police.acting_command_appointment a
    WHERE a.acting_command_appointment_id=p_outgoing_acting_appointment_id
      AND a.command_post_id=p_command_post_id
      AND a.acting_personnel_id=p_outgoing_personnel_id
      AND a.effective_from_tick<p_effective_tick
      AND a.expected_end_tick>=p_effective_tick
      AND (a.expected_end_tick=p_effective_tick OR EXISTS (
        SELECT 1 FROM sw_police.acting_command_appointment_event ended
        WHERE ended.acting_command_appointment_id=a.acting_command_appointment_id
          AND ended.event_kind='terminated' AND ended.effective_tick=p_effective_tick
      ))
      AND EXISTS (
        SELECT 1 FROM sw_police.personnel_service_at_tick(p_outgoing_personnel_id,p_effective_tick-1) s
        WHERE s.personnel_category='sworn_officer' AND s.service_state='active'
      )
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.acting_command_appointment_event e
        WHERE e.acting_command_appointment_id=a.acting_command_appointment_id
          AND e.event_kind='terminated' AND e.effective_tick<p_effective_tick
      );
    v_outgoing_ok:=FOUND;
  END IF;
  IF NOT v_outgoing_ok THEN
    RAISE EXCEPTION 'outgoing commander must hold the command post immediately before the handover tick';
  END IF;

  -- Incoming authority must be valid from the transfer tick.
  IF p_incoming_authority_type='substantive' THEN
    SELECT cpa.post_id,cpa.position_id INTO v_incoming_post,v_incoming_position
    FROM sw_police.career_post_appointment cpa
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,p_effective_tick) s
      ON s.personnel_category='sworn_officer' AND s.service_state='active'
    JOIN LATERAL (
      SELECT ce.resulting_status FROM sw_police.career_event ce
      WHERE ce.career_id=cpa.career_id AND ce.effective_tick<=p_effective_tick
        AND ce.resulting_status IS NOT NULL
      ORDER BY ce.effective_tick DESC,ce.career_event_id DESC LIMIT 1
    ) cs ON cs.resulting_status='active'
    JOIN LATERAL (
      SELECT ra.rank_code FROM sw_police.career_rank_assignment ra
      WHERE ra.career_id=cpa.career_id AND ra.personnel_id=cpa.personnel_id
        AND ra.assignment_type='substantive' AND ra.effective_from_tick<=p_effective_tick
        AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_tick)
      ORDER BY ra.effective_from_tick DESC,ra.rank_assignment_id DESC LIMIT 1
    ) rr ON true
    JOIN sw_police.rank_definition rd ON rd.rank_code=rr.rank_code
    JOIN sw_police.position_definition pd ON pd.position_id=cpa.position_id
    WHERE cpa.position_appointment_id=p_incoming_position_appointment_id
      AND cpa.personnel_id=p_incoming_personnel_id
      AND cpa.post_id=p_command_post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick=p_effective_tick
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_effective_tick)
      AND rd.rank_order BETWEEN pd.minimum_rank_order AND pd.maximum_rank_order;
    v_incoming_ok:=FOUND;
  ELSE
    SELECT a.command_post_id INTO v_incoming_post
    FROM sw_police.acting_command_appointment a
    WHERE a.acting_command_appointment_id=p_incoming_acting_appointment_id
      AND a.command_post_id=p_command_post_id
      AND a.acting_personnel_id=p_incoming_personnel_id
      AND a.effective_from_tick=p_effective_tick
      AND a.expected_end_tick>p_effective_tick
      AND EXISTS (
        SELECT 1 FROM sw_police.personnel_service_at_tick(p_incoming_personnel_id,p_effective_tick) s
        WHERE s.personnel_category='sworn_officer' AND s.service_state='active'
      )
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.acting_command_appointment_event e
        WHERE e.acting_command_appointment_id=a.acting_command_appointment_id
          AND e.event_kind='terminated' AND e.effective_tick<=p_effective_tick
      );
    v_incoming_ok:=FOUND;
  END IF;
  IF NOT v_incoming_ok THEN
    RAISE EXCEPTION 'incoming commander must hold the command post from the handover tick';
  END IF;

  -- Authoriser must be an active substantive holder in the target's superior chain.
  WITH RECURSIVE supervisors(post_id,path) AS (
    SELECT rel.supervisor_post_id,ARRAY[rel.supervisor_post_id]::text[]
    FROM sw_police.position_reporting_relationship rel
    WHERE rel.subordinate_post_id=p_command_post_id
      AND rel.relationship_type='direct_line_management'
      AND rel.effective_from_tick<=p_effective_tick
      AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=p_effective_tick)
    UNION ALL
    SELECT rel.supervisor_post_id,s.path||rel.supervisor_post_id
    FROM supervisors s
    JOIN sw_police.position_reporting_relationship rel
      ON rel.subordinate_post_id=s.post_id
     AND rel.relationship_type='direct_line_management'
     AND rel.effective_from_tick<=p_effective_tick
     AND (rel.effective_to_tick IS NULL OR rel.effective_to_tick>=p_effective_tick)
    WHERE NOT rel.supervisor_post_id=ANY(s.path)
  )
  SELECT EXISTS (
    SELECT 1 FROM supervisors s
    JOIN sw_police.career_post_appointment cpa
      ON cpa.post_id=s.post_id AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick<=p_effective_tick
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=p_effective_tick)
    JOIN LATERAL sw_police.personnel_service_at_tick(cpa.personnel_id,p_effective_tick) svc
      ON svc.personnel_category='sworn_officer' AND svc.service_state='active'
    JOIN LATERAL (
      SELECT ce.resulting_status FROM sw_police.career_event ce
      WHERE ce.career_id=cpa.career_id AND ce.effective_tick<=p_effective_tick
        AND ce.resulting_status IS NOT NULL
      ORDER BY ce.effective_tick DESC,ce.career_event_id DESC LIMIT 1
    ) cs ON cs.resulting_status='active'
    WHERE s.post_id=p_authoriser_post_id
      AND cpa.personnel_id=p_authoriser_personnel_id
  ) INTO v_authoriser_ok;
  IF NOT v_authoriser_ok THEN
    RAISE EXCEPTION 'handover authoriser must hold an active substantive superior post at the effective tick';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type_id
  FROM sw_core.event_type WHERE event_code='ORGANISATIONAL_COMMAND_HANDOVER_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type_id,clock_timestamp(),v_runtime.world_tick,'police_command_post',NULL,
    p_source_ref,jsonb_build_object(
      'handover_ref',p_handover_ref,'command_post_id',p_command_post_id,
      'outgoing_personnel_id',p_outgoing_personnel_id,
      'incoming_personnel_id',p_incoming_personnel_id,
      'effective_tick',p_effective_tick,'authority_ref',p_authority_ref,
      'idempotency_key',p_idempotency_key
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.organisation_command_handover(
    handover_ref,command_post_id,outgoing_personnel_id,incoming_personnel_id,
    outgoing_authority_type,incoming_authority_type,
    outgoing_position_appointment_id,incoming_position_appointment_id,
    outgoing_acting_appointment_id,incoming_acting_appointment_id,
    authoriser_personnel_id,authoriser_post_id,effective_tick,
    prepared_by_ref,authority_ref,source_ref,handover_document,source_event_id,idempotency_key
  ) VALUES (
    p_handover_ref,p_command_post_id,p_outgoing_personnel_id,p_incoming_personnel_id,
    p_outgoing_authority_type,p_incoming_authority_type,
    p_outgoing_position_appointment_id,p_incoming_position_appointment_id,
    p_outgoing_acting_appointment_id,p_incoming_acting_appointment_id,
    p_authoriser_personnel_id,p_authoriser_post_id,p_effective_tick,
    p_prepared_by_ref,p_authority_ref,p_source_ref,
    jsonb_set(p_handover_document,'{record_status}','"PERSISTED"'::jsonb,true),
    v_event_id,p_idempotency_key
  ) RETURNING organisation_command_handover_id INTO v_handover_id;
  RETURN v_handover_id;
END
$bp05$;

CREATE FUNCTION sw_police.organisation_command_handover_history(p_command_post_id text)
RETURNS TABLE(
  organisation_command_handover_id bigint,
  handover_ref text,
  command_post_id text,
  outgoing_personnel_id uuid,
  incoming_personnel_id uuid,
  outgoing_authority_type text,
  incoming_authority_type text,
  effective_tick bigint,
  handover_document jsonb,
  source_event_id bigint,
  recorded_world_tick bigint,
  recorded_at timestamptz
)
LANGUAGE sql STABLE
AS $bp05$
  SELECT h.organisation_command_handover_id,h.handover_ref,h.command_post_id,
    h.outgoing_personnel_id,h.incoming_personnel_id,h.outgoing_authority_type,
    h.incoming_authority_type,h.effective_tick,h.handover_document,
    h.source_event_id,e.world_tick,e.occurred_at
  FROM sw_police.organisation_command_handover h
  JOIN sw_core.simulation_event e ON e.event_id=h.source_event_id
  WHERE p_command_post_id IS NULL OR h.command_post_id=p_command_post_id
  ORDER BY h.effective_tick,h.organisation_command_handover_id
$bp05$;

CREATE FUNCTION sw_police.organisation_command_handover_at_tick(
  p_command_post_id text,p_tick bigint
)
RETURNS SETOF sw_police.organisation_command_handover
LANGUAGE sql STABLE
AS $bp05$
  SELECT h.*
  FROM sw_police.organisation_command_handover h
  WHERE h.command_post_id=p_command_post_id
    AND h.effective_tick<=p_tick
  ORDER BY h.effective_tick DESC,h.organisation_command_handover_id DESC
  LIMIT 1
$bp05$;

COMMIT;
