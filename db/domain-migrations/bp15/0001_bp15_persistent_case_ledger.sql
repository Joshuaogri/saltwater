-- BP15 durable case identity, ownership and lifecycle ledger for the Saltwater game.
-- BP15 owns these records; BP08 may only validate and reference an active case.
BEGIN;

CREATE TABLE sw_police.case_record (
 case_id text PRIMARY KEY CHECK(case_id ~ '^SW-CASE-[A-Z0-9][A-Z0-9-]{1,39}$'),
 title text NOT NULL CHECK(length(btrim(title)) BETWEEN 3 AND 300),
 case_state text NOT NULL CHECK(case_state IN
  ('REGISTERED','TRIAGE','ALLOCATED','ACTIVE','SUSPENDED','DORMANT','COLD','REVIEW','REFERRED','CLOSED')),
 owner_ref text,
 creation_basis text NOT NULL CHECK(length(btrim(creation_basis)) BETWEEN 1 AND 500),
 incident_refs text[] NOT NULL DEFAULT '{}'::text[],
 classification_decision_ref text,
 created_by text NOT NULL CHECK(length(btrim(created_by)) BETWEEN 1 AND 200),
 created_tick bigint NOT NULL CHECK(created_tick>=0),
 last_event_tick bigint NOT NULL CHECK(last_event_tick>=created_tick),
 source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_police.bp08_case_support_case_is_valid(p_case_id text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08_case_gate$
 SELECT EXISTS(
  SELECT 1 FROM sw_police.case_record c
  WHERE c.case_id=p_case_id
    AND c.case_state IN ('ALLOCATED','ACTIVE')
    AND c.owner_ref IS NOT NULL
 )
$bp08_case_gate$;

COMMENT ON FUNCTION sw_police.bp08_case_support_case_is_valid(text) IS
 'BP08 controlled tasking eligibility gate: a case must be allocated/active and have a current owner.';

CREATE TABLE sw_police.case_event (
 case_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 case_id text NOT NULL REFERENCES sw_police.case_record(case_id),
 event_kind text NOT NULL CHECK(event_kind IN ('CASE_REGISTERED','CASE_OWNER_ASSIGNED','CASE_STATE_CHANGED')),
 prior_state text,
 resulting_state text,
 prior_owner_ref text,
 resulting_owner_ref text,
 actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
 source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX case_event_case_tick_idx ON sw_police.case_event(case_id,effective_tick,case_event_id);

CREATE FUNCTION sw_police.reject_case_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP15 case history is append-only'; END
$guard$;
CREATE TRIGGER case_event_append_only BEFORE UPDATE OR DELETE ON sw_police.case_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_case_history_mutation();

CREATE FUNCTION sw_police.register_case_record(
 p_case_id text,p_title text,p_creation_basis text,p_owner_ref text,
 p_incident_refs text[],p_classification_decision_ref text,p_actor_ref text,
 p_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(case_id text,case_state text,owner_ref text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp15$
DECLARE v_case sw_police.case_record%ROWTYPE;
BEGIN
 IF p_case_id IS NULL OR p_case_id !~ '^SW-CASE-[A-Z0-9][A-Z0-9-]{1,39}$'
 OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 3 AND 300
 OR p_creation_basis IS NULL OR length(btrim(p_creation_basis)) NOT BETWEEN 1 AND 500
 OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 200
 OR p_tick IS NULL OR p_tick<0 OR p_source_ref IS NULL
 OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR (p_owner_ref IS NOT NULL AND length(btrim(p_owner_ref)) NOT BETWEEN 1 AND 200)
 OR (p_incident_refs IS NOT NULL AND cardinality(p_incident_refs)<>cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_incident_refs) x)))
 THEN RAISE EXCEPTION 'invalid BP15 case registration'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP15:CASE:'||p_case_id,0));
 SELECT * INTO v_case FROM sw_police.case_record WHERE case_record.idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_case.case_id<>p_case_id OR v_case.title<>p_title OR v_case.creation_basis<>p_creation_basis
   OR v_case.owner_ref IS DISTINCT FROM p_owner_ref OR v_case.incident_refs<>coalesce(p_incident_refs,'{}'::text[])
   OR v_case.classification_decision_ref IS DISTINCT FROM p_classification_decision_ref
   OR v_case.created_by<>p_actor_ref OR v_case.created_tick<>p_tick OR v_case.source_ref<>p_source_ref
  THEN RAISE EXCEPTION 'BP15 case registration idempotency conflict'; END IF;
  RETURN QUERY SELECT v_case.case_id,v_case.case_state,v_case.owner_ref,true; RETURN;
 END IF;
 INSERT INTO sw_police.case_record(case_id,title,case_state,owner_ref,creation_basis,incident_refs,
  classification_decision_ref,created_by,created_tick,last_event_tick,source_ref,idempotency_key)
 VALUES(p_case_id,p_title,'REGISTERED',p_owner_ref,p_creation_basis,coalesce(p_incident_refs,'{}'::text[]),
  p_classification_decision_ref,p_actor_ref,p_tick,p_tick,p_source_ref,p_idempotency_key)
 RETURNING * INTO v_case;
 INSERT INTO sw_police.case_event(case_id,event_kind,resulting_state,resulting_owner_ref,actor_ref,
  effective_tick,reason,source_ref,idempotency_key)
 VALUES(p_case_id,'CASE_REGISTERED','REGISTERED',p_owner_ref,p_actor_ref,p_tick,
  p_creation_basis,p_source_ref,p_idempotency_key||':event');
 RETURN QUERY SELECT v_case.case_id,v_case.case_state,v_case.owner_ref,false;
END
$bp15$;

CREATE FUNCTION sw_police.change_case_state(
 p_case_id text,p_expected_state text,p_new_state text,p_actor_ref text,
 p_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(case_id text,case_state text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp15$
DECLARE v_case sw_police.case_record%ROWTYPE; v_prior sw_police.case_event%ROWTYPE;
BEGIN
 IF p_case_id IS NULL OR p_expected_state IS NULL OR p_new_state IS NULL
 OR p_actor_ref IS NULL OR p_tick IS NULL OR p_tick<0 OR p_reason IS NULL
 OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500 OR p_source_ref IS NULL OR p_idempotency_key IS NULL
 THEN RAISE EXCEPTION 'invalid BP15 case state command'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP15:CASE:'||p_case_id,0));
 SELECT * INTO v_case FROM sw_police.case_record WHERE case_record.case_id=p_case_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP15 case not found'; END IF;
 SELECT * INTO v_prior FROM sw_police.case_event WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.case_id<>p_case_id OR v_prior.prior_state<>p_expected_state
   OR v_prior.resulting_state<>p_new_state OR v_prior.actor_ref<>p_actor_ref
   OR v_prior.effective_tick<>p_tick OR v_prior.reason<>p_reason OR v_prior.source_ref<>p_source_ref
  THEN RAISE EXCEPTION 'BP15 case transition idempotency conflict'; END IF;
  RETURN QUERY SELECT p_case_id,p_new_state,true; RETURN;
 END IF;
 IF v_case.case_state<>p_expected_state THEN RAISE EXCEPTION 'BP15 case state conflict'; END IF;
 IF p_tick<v_case.last_event_tick THEN RAISE EXCEPTION 'BP15 case event tick must be monotonic'; END IF;
 IF NOT (
  (p_expected_state='REGISTERED' AND p_new_state IN ('TRIAGE','ALLOCATED','ACTIVE','CLOSED')) OR
  (p_expected_state='TRIAGE' AND p_new_state IN ('ALLOCATED','ACTIVE','SUSPENDED','CLOSED')) OR
  (p_expected_state='ALLOCATED' AND p_new_state IN ('ACTIVE','SUSPENDED','CLOSED')) OR
  (p_expected_state='ACTIVE' AND p_new_state IN ('SUSPENDED','DORMANT','COLD','REVIEW','REFERRED','CLOSED')) OR
  (p_expected_state='SUSPENDED' AND p_new_state IN ('ACTIVE','DORMANT','COLD','REVIEW','CLOSED')) OR
  (p_expected_state='DORMANT' AND p_new_state IN ('ACTIVE','COLD','REVIEW','CLOSED')) OR
  (p_expected_state='COLD' AND p_new_state IN ('ACTIVE','REVIEW','CLOSED')) OR
  (p_expected_state='REVIEW' AND p_new_state IN ('ACTIVE','SUSPENDED','DORMANT','COLD','REFERRED','CLOSED')) OR
  (p_expected_state='REFERRED' AND p_new_state IN ('ACTIVE','CLOSED')) OR
  (p_expected_state='CLOSED' AND p_new_state='ACTIVE')
 ) THEN RAISE EXCEPTION 'invalid BP15 case state transition'; END IF;
 UPDATE sw_police.case_record SET case_state=p_new_state,last_event_tick=p_tick WHERE case_record.case_id=p_case_id;
 INSERT INTO sw_police.case_event(case_id,event_kind,prior_state,resulting_state,actor_ref,
  effective_tick,reason,source_ref,idempotency_key)
 VALUES(p_case_id,'CASE_STATE_CHANGED',p_expected_state,p_new_state,p_actor_ref,p_tick,
  p_reason,p_source_ref,p_idempotency_key);
 RETURN QUERY SELECT p_case_id,p_new_state,false;
END
$bp15$;

CREATE FUNCTION sw_police.assign_case_owner(
 p_case_id text,p_expected_owner_ref text,p_new_owner_ref text,p_actor_ref text,
 p_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(case_id text,owner_ref text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp15$
DECLARE v_case sw_police.case_record%ROWTYPE; v_prior sw_police.case_event%ROWTYPE;
BEGIN
 IF p_case_id IS NULL OR p_new_owner_ref IS NULL OR length(btrim(p_new_owner_ref)) NOT BETWEEN 1 AND 200
 OR p_actor_ref IS NULL OR p_tick IS NULL OR p_tick<0 OR p_reason IS NULL
 OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500 OR p_source_ref IS NULL OR p_idempotency_key IS NULL
 THEN RAISE EXCEPTION 'invalid BP15 case owner command'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP15:CASE:'||p_case_id,0));
 SELECT * INTO v_case FROM sw_police.case_record WHERE case_record.case_id=p_case_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP15 case not found'; END IF;
 SELECT * INTO v_prior FROM sw_police.case_event WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.case_id<>p_case_id OR v_prior.prior_owner_ref IS DISTINCT FROM p_expected_owner_ref
   OR v_prior.resulting_owner_ref<>p_new_owner_ref OR v_prior.actor_ref<>p_actor_ref
   OR v_prior.effective_tick<>p_tick OR v_prior.reason<>p_reason OR v_prior.source_ref<>p_source_ref
  THEN RAISE EXCEPTION 'BP15 case owner idempotency conflict'; END IF;
  RETURN QUERY SELECT p_case_id,p_new_owner_ref,true; RETURN;
 END IF;
 IF v_case.owner_ref IS DISTINCT FROM p_expected_owner_ref THEN RAISE EXCEPTION 'BP15 case owner conflict'; END IF;
 IF p_tick<v_case.last_event_tick THEN RAISE EXCEPTION 'BP15 case event tick must be monotonic'; END IF;
 UPDATE sw_police.case_record SET owner_ref=p_new_owner_ref,last_event_tick=p_tick WHERE case_record.case_id=p_case_id;
 INSERT INTO sw_police.case_event(case_id,event_kind,prior_owner_ref,resulting_owner_ref,actor_ref,
  effective_tick,reason,source_ref,idempotency_key)
 VALUES(p_case_id,'CASE_OWNER_ASSIGNED',p_expected_owner_ref,p_new_owner_ref,p_actor_ref,p_tick,
  p_reason,p_source_ref,p_idempotency_key);
 RETURN QUERY SELECT p_case_id,p_new_owner_ref,false;
END
$bp15$;

REVOKE ALL ON sw_police.case_record,sw_police.case_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.case_record,sw_police.case_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_case_support_case_is_valid(text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp08_case_support_case_is_valid(text)
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_case_record(text,text,text,text,text[],text,text,bigint,text,text),
 sw_police.change_case_state(text,text,text,text,bigint,text,text,text),
 sw_police.assign_case_owner(text,text,text,text,bigint,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_case_record(text,text,text,text,text[],text,text,bigint,text,text),
 sw_police.change_case_state(text,text,text,text,bigint,text,text,text),
 sw_police.assign_case_owner(text,text,text,text,bigint,text,text,text)
 TO sw_game_command;
COMMIT;
