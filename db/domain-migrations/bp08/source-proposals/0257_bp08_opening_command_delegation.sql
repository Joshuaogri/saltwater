-- BP08 narrowly scoped tick-zero opening command delegation.
-- This is separate from substantive/acting command and cannot confer rank.
BEGIN;

CREATE TABLE sw_police.bp08_opening_command_delegation (
  delegation_id uuid PRIMARY KEY,
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  delegate_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  chief_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  chief_term_id uuid NOT NULL REFERENCES sw_police.chief_term(term_id),
  authority_code text NOT NULL CHECK(authority_code IN
    ('roster_submit','roster_authorise','roster_publish','geographic_responsibility_assign')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick=0),
  effective_to_tick bigint,
  scope_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(btrim(scope_ref)) BETWEEN 1 AND 200),
  CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  CHECK(length(btrim(source_ref)) BETWEEN 1 AND 240),
  UNIQUE(unit_id,delegate_personnel_id,authority_code)
);

CREATE TABLE sw_police.bp08_opening_command_delegation_event (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  delegation_id uuid NOT NULL REFERENCES sw_police.bp08_opening_command_delegation(delegation_id),
  event_kind text NOT NULL CHECK(event_kind IN ('expired','revoked')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(delegation_id),
  CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  CHECK(length(btrim(reason)) BETWEEN 3 AND 1000),
  CHECK(length(btrim(source_ref)) BETWEEN 1 AND 240)
);

CREATE FUNCTION sw_police.reject_bp08_opening_delegation_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp08$
BEGIN
  RAISE EXCEPTION '% is append-only; use the controlled opening delegation writer/event',TG_TABLE_NAME;
END
$bp08$;
CREATE TRIGGER bp08_opening_delegation_immutable
BEFORE UPDATE OR DELETE ON sw_police.bp08_opening_command_delegation
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp08_opening_delegation_mutation();
CREATE TRIGGER bp08_opening_delegation_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.bp08_opening_command_delegation_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp08_opening_delegation_mutation();

CREATE FUNCTION sw_police.record_bp08_opening_command_delegation(
  p_id uuid,p_unit_id text,p_delegate_personnel_id uuid,p_chief_personnel_id uuid,
  p_authority_code text,p_scope_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_player,sw_people
AS $bp08$
DECLARE
  v_tick bigint;
  v_player_present boolean;
  v_term sw_police.chief_term%ROWTYPE;
  v_person_id integer;
  v_rank_count integer;
  v_existing sw_police.bp08_opening_command_delegation%ROWTYPE;
BEGIN
  IF p_id IS NULL OR p_unit_id IS NULL OR p_delegate_personnel_id IS NULL
     OR p_chief_personnel_id IS NULL
     OR p_authority_code NOT IN ('roster_submit','roster_authorise','roster_publish','geographic_responsibility_assign')
     OR length(btrim(coalesce(p_scope_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 240
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'opening delegation requires exact unit, NPC delegate, Chief, permitted authority and provenance';
  END IF;

  SELECT world_tick,player_present INTO STRICT v_tick,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_tick<>0 OR v_player_present THEN
    RAISE EXCEPTION 'opening delegation may be created only at tick zero before player entry';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u
    WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active') THEN
    RAISE EXCEPTION 'opening delegation requires an active canonical unit';
  END IF;
  IF p_scope_ref<>'unit:'||p_unit_id THEN
    RAISE EXCEPTION 'opening delegation scope must exactly match the named unit';
  END IF;

  SELECT * INTO STRICT v_term
  FROM sw_police.chief_term t
  WHERE t.personnel_id=p_chief_personnel_id
    AND t.starts_at_tick=0 AND t.term_number=1
    AND t.renewal_of_term_id IS NULL
    AND NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event e
      WHERE e.term_id=t.term_id AND e.event_kind IN ('term_ended_retirement','term_ended_terminal'))
  FOR SHARE;
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment cpa
    JOIN sw_police.career_episode ce ON ce.career_id=cpa.career_id
      AND ce.personnel_id=cpa.personnel_id AND ce.player_id IS NULL
      AND ce.career_status='active'
    WHERE cpa.personnel_id=p_chief_personnel_id
      AND cpa.post_id=v_term.post_id
      AND cpa.appointment_type='substantive'
      AND cpa.effective_from_tick=0
      AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=0)
  ) THEN
    RAISE EXCEPTION 'delegator must be the valid NPC holder of the initial Chief appointment';
  END IF;

  SELECT person_id INTO STRICT v_person_id
  FROM sw_police.personnel p
  WHERE p.personnel_id=p_delegate_personnel_id
    AND p.service_status='active'
    AND NOT EXISTS(SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=p.person_id)
    AND EXISTS(SELECT 1 FROM sw_police.career_episode ce
      WHERE ce.personnel_id=p.personnel_id AND ce.player_id IS NULL AND ce.career_status='active');

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel_service_at_tick(p_delegate_personnel_id,0::bigint) s
    WHERE s.personnel_category='sworn_officer' AND s.service_state='active'
  ) THEN
    RAISE EXCEPTION 'delegate must be an active sworn NPC at opening tick';
  END IF;
  SELECT count(*) INTO v_rank_count
  FROM sw_police.career_rank_assignment ra
  JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
  JOIN sw_police.career_episode ce ON ce.career_id=ra.career_id
    AND ce.personnel_id=ra.personnel_id AND ce.career_status='active'
  WHERE ra.personnel_id=p_delegate_personnel_id
    AND ra.assignment_type='substantive' AND rd.rank_order=1
    AND ra.effective_from_tick<=0
    AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0);
  IF v_rank_count<>1 THEN
    RAISE EXCEPTION 'opening delegate must retain exactly one substantive Constable rank';
  END IF;

  SELECT * INTO v_existing FROM sw_police.bp08_opening_command_delegation
  WHERE idempotency_key=p_idempotency_key OR delegation_id=p_id;
  IF FOUND THEN
    IF v_existing.delegation_id<>p_id OR v_existing.unit_id<>p_unit_id
       OR v_existing.delegate_personnel_id<>p_delegate_personnel_id
       OR v_existing.chief_personnel_id<>p_chief_personnel_id
       OR v_existing.authority_code<>p_authority_code
       OR v_existing.scope_ref<>p_scope_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'opening delegation idempotency identity conflicts with existing record';
    END IF;
    RETURN v_existing.delegation_id;
  END IF;

  INSERT INTO sw_police.bp08_opening_command_delegation(
    delegation_id,unit_id,delegate_personnel_id,chief_personnel_id,chief_term_id,
    authority_code,effective_from_tick,scope_ref,reason,source_ref,idempotency_key
  ) VALUES (
    p_id,p_unit_id,p_delegate_personnel_id,p_chief_personnel_id,v_term.term_id,
    p_authority_code,0,p_scope_ref,p_reason,p_source_ref,p_idempotency_key
  );
  RETURN p_id;
END
$bp08$;

CREATE FUNCTION sw_police.bp08_opening_command_authority_at_tick(
  p_unit_id text,p_delegate_personnel_id uuid,p_authority_code text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
  SELECT p_tick=0 AND EXISTS(
    SELECT 1 FROM sw_police.bp08_opening_command_delegation d
    WHERE d.unit_id=p_unit_id
      AND d.delegate_personnel_id=p_delegate_personnel_id
      AND d.authority_code=p_authority_code
      AND d.effective_from_tick=0
      AND (d.effective_to_tick IS NULL OR p_tick<d.effective_to_tick)
      AND NOT EXISTS(
        SELECT 1 FROM sw_police.bp08_opening_command_delegation_event e
        WHERE e.delegation_id=d.delegation_id AND e.effective_tick<=p_tick
      )
      AND EXISTS(
        SELECT 1 FROM sw_police.chief_term t
        WHERE t.term_id=d.chief_term_id AND t.personnel_id=d.chief_personnel_id
          AND t.starts_at_tick=0
          AND NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event te
            WHERE te.term_id=t.term_id
              AND te.event_kind IN ('term_ended_retirement','term_ended_terminal')
              AND te.effective_tick<=p_tick)
      )
  )
$bp08$;

REVOKE ALL ON sw_police.bp08_opening_command_delegation,
 sw_police.bp08_opening_command_delegation_event FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_bp08_opening_command_delegation(uuid,text,uuid,uuid,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_opening_command_authority_at_tick(text,uuid,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_bp08_opening_command_delegation(uuid,text,uuid,uuid,text,text,text,text,text)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp08_opening_command_authority_at_tick(text,uuid,text,bigint)
 TO sw_game_command;

COMMIT;
