-- BP07 durable owner handover outbox for career closure and re-entry.
-- Reuses BP06 career events and BP30 authority; no duplicate career ledger.
BEGIN;

CREATE TABLE sw_police.career_owner_handover (
  handover_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  career_id uuid NOT NULL REFERENCES sw_police.career_episode(career_id),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  owner_code text NOT NULL CHECK(owner_code IN ('BP05','BP06','BP08','BP09','BP32','BP42','BP44')),
  handover_kind text NOT NULL CHECK(handover_kind IN ('career_closure','career_reentry','promotion_review')),
  created_tick bigint NOT NULL CHECK(created_tick>=0),
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_police.career_owner_handover_attempt (
  attempt_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  handover_id uuid NOT NULL REFERENCES sw_police.career_owner_handover(handover_id),
  attempt_no integer NOT NULL CHECK(attempt_no>0),
  outcome text NOT NULL CHECK(outcome IN ('delivered','failed','unknown')),
  receipt_ref text,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  created_tick bigint NOT NULL CHECK(created_tick>=0),
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  CHECK((outcome='delivered' AND length(btrim(coalesce(receipt_ref,'')))>0)
     OR (outcome<>'delivered' AND receipt_ref IS NULL)),
  UNIQUE(handover_id,attempt_no)
);

CREATE TABLE sw_police.career_owner_handover_reconciliation (
  reconciliation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  handover_id uuid NOT NULL REFERENCES sw_police.career_owner_handover(handover_id),
  attempt_no integer NOT NULL,
  outcome text NOT NULL CHECK(outcome IN ('delivered','not_delivered')),
  receipt_ref text,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  created_tick bigint NOT NULL CHECK(created_tick>=0),
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  CHECK((outcome='delivered' AND length(btrim(coalesce(receipt_ref,'')))>0)
     OR (outcome='not_delivered' AND receipt_ref IS NULL)),
  UNIQUE(handover_id,attempt_no)
);

CREATE TABLE sw_police.career_owner_handover_acknowledgement (
  acknowledgement_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  handover_id uuid NOT NULL REFERENCES sw_police.career_owner_handover(handover_id),
  owner_code text NOT NULL CHECK(owner_code IN ('BP05','BP06','BP08','BP09','BP32','BP42','BP44')),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  acknowledged_tick bigint NOT NULL CHECK(acknowledged_tick>=0),
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  UNIQUE(handover_id,owner_code)
);

CREATE FUNCTION sw_police.reject_bp07_handover_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog
AS $handover$
BEGIN
  RAISE EXCEPTION '% is append-only; add a linked handover event',TG_TABLE_NAME;
END
$handover$;

CREATE TRIGGER career_owner_handover_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_owner_handover
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp07_handover_mutation();
CREATE TRIGGER career_owner_handover_attempt_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_owner_handover_attempt
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp07_handover_mutation();
CREATE TRIGGER career_owner_handover_reconciliation_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_owner_handover_reconciliation
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp07_handover_mutation();
CREATE TRIGGER career_owner_handover_ack_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_owner_handover_acknowledgement
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_bp07_handover_mutation();

CREATE VIEW sw_police.career_owner_handover_status AS
SELECT h.handover_id,h.career_id,h.personnel_id,h.source_event_id,
       h.owner_code,h.handover_kind,h.created_tick,
       coalesce(
         CASE WHEN r.outcome='delivered' THEN 'delivered'
              WHEN r.outcome='not_delivered' THEN 'retryable'
              ELSE a.outcome END,
         'queued'
       ) AS delivery_state,
       coalesce(a.attempt_no,0) AS last_attempt_no,
       coalesce(r.receipt_ref,a.receipt_ref) AS delivery_receipt_ref,
       ack.acknowledged_tick IS NOT NULL AS acknowledged,
       ack.acknowledged_tick
FROM sw_police.career_owner_handover h
LEFT JOIN LATERAL (
  SELECT x.* FROM sw_police.career_owner_handover_attempt x
  WHERE x.handover_id=h.handover_id
  ORDER BY x.attempt_no DESC LIMIT 1
) a ON true
LEFT JOIN sw_police.career_owner_handover_reconciliation r
  ON r.handover_id=h.handover_id AND r.attempt_no=a.attempt_no
LEFT JOIN sw_police.career_owner_handover_acknowledgement ack
  ON ack.handover_id=h.handover_id AND ack.owner_code=h.owner_code;

CREATE FUNCTION sw_police.create_bp07_career_owner_handovers()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $handover$
DECLARE
  v_kind text;
  v_owner text;
  v_tick bigint;
BEGIN
  IF NEW.event_kind='career_ended' THEN
    v_kind:='career_closure';
  ELSIF NEW.event_kind='career_opened'
        AND EXISTS(
          SELECT 1 FROM sw_core.simulation_event e
          WHERE e.event_id=NEW.event_id
            AND e.source_ref LIKE 'SW-BP07:CAREER-REENTRY:%'
        ) THEN
    v_kind:='career_reentry';
  ELSE
    RETURN NEW;
  END IF;
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1;
  FOREACH v_owner IN ARRAY ARRAY['BP05','BP06','BP08','BP09','BP32','BP42'] LOOP
    INSERT INTO sw_police.career_owner_handover(
      career_id,personnel_id,source_event_id,owner_code,handover_kind,
      created_tick,source_ref,idempotency_key
    ) VALUES (
      NEW.career_id,NEW.personnel_id,NEW.event_id,v_owner,v_kind,v_tick,
      NEW.source_ref||':owner-handover:'||v_owner,
      'BP07:'||v_kind||':'||NEW.event_id::text||':'||v_owner
    ) ON CONFLICT(idempotency_key) DO NOTHING;
  END LOOP;
  RETURN NEW;
END
$handover$;

CREATE TRIGGER career_event_bp07_owner_handover
AFTER INSERT ON sw_police.career_event
FOR EACH ROW EXECUTE FUNCTION sw_police.create_bp07_career_owner_handovers();


CREATE FUNCTION sw_police.create_bp07_promotion_review_owner_handovers()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $handover$
DECLARE
  v_decision sw_police.career_promotion_decision%ROWTYPE;
  v_owner text;
  v_tick bigint;
BEGIN
  IF NEW.record_type<>'promotion_review_event'
     OR NEW.record_content->>'event_kind'<>'determined' THEN
    RETURN NEW;
  END IF;
  SELECT * INTO STRICT v_decision
  FROM sw_police.career_promotion_decision
  WHERE promotion_decision_id=(NEW.record_content->>'promotion_decision_id')::uuid;
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1;
  FOR v_owner IN
    SELECT jsonb_array_elements_text(NEW.record_content->'required_handover_owners')
  LOOP
    IF v_owner NOT IN ('BP05','BP06','BP08','BP32','BP42','BP44') THEN
      RAISE EXCEPTION 'unsupported BP07 promotion-review handover owner %',v_owner;
    END IF;
    INSERT INTO sw_police.career_owner_handover(
      career_id,personnel_id,source_event_id,owner_code,handover_kind,
      created_tick,source_ref,idempotency_key
    ) VALUES(
      v_decision.career_id,v_decision.personnel_id,NEW.source_event_id,
      v_owner,'promotion_review',v_tick,
      NEW.source_ref||':owner-handover:'||v_owner,
      'BP07:promotion_review:'||NEW.source_event_id::text||':'||v_owner
    ) ON CONFLICT(idempotency_key) DO NOTHING;
  END LOOP;
  RETURN NEW;
END
$handover$;

CREATE TRIGGER promotion_review_bp07_owner_handover
AFTER INSERT ON sw_police.career_promotion_panel_record
FOR EACH ROW EXECUTE FUNCTION sw_police.create_bp07_promotion_review_owner_handovers();

CREATE FUNCTION sw_police.record_bp07_career_handover_attempt(
  p_handover_id uuid,p_attempt_no integer,p_outcome text,p_receipt_ref text,
  p_actor_ref text,p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance
AS $handover$
DECLARE
  v_h sw_police.career_owner_handover%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_status sw_police.career_owner_handover_status%ROWTYPE;
  v_existing sw_police.career_owner_handover_attempt%ROWTYPE;
  v_id bigint;
BEGIN
  IF p_handover_id IS NULL OR p_attempt_no IS NULL OR p_attempt_no<1
     OR p_outcome NOT IN ('delivered','failed','unknown')
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200
     OR (p_outcome='delivered' AND length(btrim(coalesce(p_receipt_ref,'')))=0)
     OR (p_outcome<>'delivered' AND p_receipt_ref IS NOT NULL) THEN
    RAISE EXCEPTION 'BP07 handover attempt requires a valid outcome and complete provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp07:handover:'||p_handover_id::text,0));
  SELECT * INTO STRICT v_h FROM sw_police.career_owner_handover
  WHERE handover_id=p_handover_id FOR UPDATE;
  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  SELECT * INTO STRICT v_status FROM sw_police.career_owner_handover_status
  WHERE handover_id=p_handover_id;
  SELECT * INTO v_existing FROM sw_police.career_owner_handover_attempt
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.handover_id<>p_handover_id OR v_existing.attempt_no<>p_attempt_no
       OR v_existing.outcome<>p_outcome OR v_existing.receipt_ref IS DISTINCT FROM p_receipt_ref
       OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP07 handover attempt replay conflicts with its original content';
    END IF;
    RETURN v_existing.attempt_id;
  END IF;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'BP07 handover delivery requires a running player-present simulation';
  END IF;
  IF p_attempt_no<>v_status.last_attempt_no+1
     OR v_status.delivery_state NOT IN ('queued','failed','retryable') THEN
    RAISE EXCEPTION 'BP07 handover retry is blocked until the prior outcome is resolved';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_authority_ref,p_actor_ref,'BP07_CAREER_HANDOVER_DELIVER',
    'career_handover',p_handover_id::text,v_runtime.world_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this BP07 handover delivery';
  END IF;
  INSERT INTO sw_police.career_owner_handover_attempt(
    handover_id,attempt_no,outcome,receipt_ref,actor_ref,authority_ref,
    reason,created_tick,source_ref,idempotency_key
  ) VALUES(
    p_handover_id,p_attempt_no,p_outcome,p_receipt_ref,p_actor_ref,p_authority_ref,
    p_reason,v_runtime.world_tick,p_source_ref,p_idempotency_key
  ) RETURNING attempt_id INTO v_id;
  RETURN v_id;
END
$handover$;

CREATE FUNCTION sw_police.reconcile_bp07_career_handover_attempt(
  p_handover_id uuid,p_attempt_no integer,p_outcome text,p_receipt_ref text,
  p_actor_ref text,p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance
AS $handover$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_attempt sw_police.career_owner_handover_attempt%ROWTYPE;
  v_existing sw_police.career_owner_handover_reconciliation%ROWTYPE;
  v_id bigint;
BEGIN
  IF p_handover_id IS NULL OR p_attempt_no IS NULL OR p_attempt_no<1
     OR p_outcome NOT IN ('delivered','not_delivered')
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200
     OR (p_outcome='delivered' AND length(btrim(coalesce(p_receipt_ref,'')))=0)
     OR (p_outcome='not_delivered' AND p_receipt_ref IS NOT NULL) THEN
    RAISE EXCEPTION 'BP07 handover reconciliation requires a resolved outcome and complete provenance';
  END IF;
  SELECT * INTO v_existing FROM sw_police.career_owner_handover_reconciliation
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.handover_id<>p_handover_id OR v_existing.attempt_no<>p_attempt_no
       OR v_existing.outcome<>p_outcome OR v_existing.receipt_ref IS DISTINCT FROM p_receipt_ref
       OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP07 handover reconciliation replay conflicts with its original content';
    END IF;
    RETURN v_existing.reconciliation_id;
  END IF;
  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  SELECT * INTO STRICT v_attempt FROM sw_police.career_owner_handover_attempt
  WHERE handover_id=p_handover_id AND attempt_no=p_attempt_no FOR SHARE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_attempt.outcome<>'unknown'
     OR EXISTS(SELECT 1 FROM sw_police.career_owner_handover_reconciliation
               WHERE handover_id=p_handover_id AND attempt_no=p_attempt_no) THEN
    RAISE EXCEPTION 'only an unresolved unknown BP07 handover outcome may be reconciled';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_authority_ref,p_actor_ref,'BP07_CAREER_HANDOVER_RECONCILE',
    'career_handover',p_handover_id::text,v_runtime.world_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this BP07 handover reconciliation';
  END IF;
  INSERT INTO sw_police.career_owner_handover_reconciliation(
    handover_id,attempt_no,outcome,receipt_ref,actor_ref,authority_ref,
    reason,created_tick,source_ref,idempotency_key
  ) VALUES(
    p_handover_id,p_attempt_no,p_outcome,p_receipt_ref,p_actor_ref,p_authority_ref,
    p_reason,v_runtime.world_tick,p_source_ref,p_idempotency_key
  ) RETURNING reconciliation_id INTO v_id;
  RETURN v_id;
END
$handover$;

CREATE FUNCTION sw_police.acknowledge_bp07_career_handover(
  p_handover_id uuid,p_owner_code text,p_actor_ref text,p_authority_ref text,
  p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance
AS $handover$
DECLARE
  v_h sw_police.career_owner_handover%ROWTYPE;
  v_status sw_police.career_owner_handover_status%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_owner_handover_acknowledgement%ROWTYPE;
  v_id bigint;
BEGIN
  IF p_handover_id IS NULL OR p_owner_code NOT IN ('BP05','BP06','BP08','BP09','BP32','BP42','BP44')
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'BP07 handover acknowledgement requires owner identity and complete provenance';
  END IF;
  SELECT * INTO STRICT v_h FROM sw_police.career_owner_handover
  WHERE handover_id=p_handover_id FOR UPDATE;
  SELECT * INTO v_existing FROM sw_police.career_owner_handover_acknowledgement
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.handover_id<>p_handover_id OR v_existing.owner_code<>p_owner_code
       OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'BP07 handover acknowledgement replay conflicts with its original content';
    END IF;
    RETURN v_existing.acknowledgement_id;
  END IF;
  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  SELECT * INTO STRICT v_status FROM sw_police.career_owner_handover_status
  WHERE handover_id=p_handover_id;
  IF v_h.owner_code<>p_owner_code OR v_status.delivery_state<>'delivered'
     OR v_status.acknowledged OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'BP07 handover acknowledgement requires the assigned owner and confirmed delivery';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_authority_ref,p_actor_ref,'BP07_CAREER_HANDOVER_ACKNOWLEDGE',
    'career_handover',p_handover_id::text,v_runtime.world_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this BP07 handover acknowledgement';
  END IF;
  INSERT INTO sw_police.career_owner_handover_acknowledgement(
    handover_id,owner_code,actor_ref,authority_ref,reason,
    acknowledged_tick,source_ref,idempotency_key
  ) VALUES(
    p_handover_id,p_owner_code,p_actor_ref,p_authority_ref,p_reason,
    v_runtime.world_tick,p_source_ref,p_idempotency_key
  ) RETURNING acknowledgement_id INTO v_id;
  RETURN v_id;
END
$handover$;

REVOKE ALL ON sw_police.career_owner_handover,
  sw_police.career_owner_handover_attempt,
  sw_police.career_owner_handover_reconciliation,
  sw_police.career_owner_handover_acknowledgement
FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.create_bp07_career_owner_handovers(),
  sw_police.reject_bp07_handover_mutation(),
  sw_police.create_bp07_promotion_review_owner_handovers(),
  sw_police.record_bp07_career_handover_attempt(uuid,integer,text,text,text,text,text,text,text),
  sw_police.reconcile_bp07_career_handover_attempt(uuid,integer,text,text,text,text,text,text,text),
  sw_police.acknowledge_bp07_career_handover(uuid,text,text,text,text,text,text)
FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION
  sw_police.record_bp07_career_handover_attempt(uuid,integer,text,text,text,text,text,text,text),
  sw_police.reconcile_bp07_career_handover_attempt(uuid,integer,text,text,text,text,text,text,text),
  sw_police.acknowledge_bp07_career_handover(uuid,text,text,text,text,text,text)
TO sw_game_command;
GRANT SELECT ON sw_police.career_owner_handover_status TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.career_owner_handover IS
  'Durable BP07 closure/re-entry owner referrals; each downstream owner receives an idempotent source-linked handover.';
COMMENT ON VIEW sw_police.career_owner_handover_status IS
  'Derived delivery/reconciliation/acknowledgement state; unknown outcomes must be reconciled before retry.';
COMMIT;
