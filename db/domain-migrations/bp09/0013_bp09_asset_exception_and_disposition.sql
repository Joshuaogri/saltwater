-- BP09 controlled loss, theft, damage, recovery, write-off and disposal.
-- Disposal of data-bearing assets is gated by the sanitisation migration added later in this chain.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 exception lifecycle requires the authorized resource writer foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_exception_case (
  exception_case_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  case_kind text NOT NULL CHECK(case_kind IN ('loss','theft','damage','write_off','disposal')),
  case_state text NOT NULL CHECK(case_state IN ('open','recovered','resolved')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  closed_tick bigint,
  closing_actor_ref text,
  closing_decision_id text,
  closing_reason text,
  closing_source_ref text,
  closing_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  CHECK((case_state='open' AND closed_tick IS NULL AND closing_event_id IS NULL)
     OR (case_state<>'open' AND closed_tick IS NOT NULL AND closing_event_id IS NOT NULL
       AND closing_actor_ref IS NOT NULL AND closing_decision_id IS NOT NULL
       AND closing_reason IS NOT NULL AND closing_source_ref IS NOT NULL))
);
CREATE UNIQUE INDEX resource_exception_one_open_case
  ON sw_police.resource_exception_case(asset_id) WHERE case_state='open';

CREATE TABLE sw_police.resource_exception_event (
  exception_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  exception_case_id text NOT NULL REFERENCES sw_police.resource_exception_case(exception_case_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('opened','recovered','resolved','written_off','disposed')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_exception_event_history_idx
  ON sw_police.resource_exception_event(exception_case_id,exception_event_id);

CREATE TABLE sw_police.resource_disposition (
  disposition_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  disposition_kind text NOT NULL CHECK(disposition_kind IN ('write_off','disposal')),
  disposition_tick bigint NOT NULL CHECK(disposition_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  evidence_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT
);
CREATE INDEX resource_disposition_asset_idx ON sw_police.resource_disposition(asset_id,disposition_tick DESC);

CREATE FUNCTION sw_police.guard_resource_exception_case_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 exception changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 exception cases cannot be deleted'; END IF;
  IF (OLD.exception_case_id,OLD.asset_id,OLD.case_kind,OLD.effective_tick,
      OLD.actor_ref,OLD.decision_id,OLD.reason,OLD.source_ref,OLD.source_event_id)
     IS DISTINCT FROM
     (NEW.exception_case_id,NEW.asset_id,NEW.case_kind,NEW.effective_tick,
      NEW.actor_ref,NEW.decision_id,NEW.reason,NEW.source_ref,NEW.source_event_id)
     OR OLD.case_state<>'open' OR NEW.case_state NOT IN ('recovered','resolved') THEN
    RAISE EXCEPTION 'BP09 exception origin is immutable and may close only once';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_exception_case_guard BEFORE UPDATE OR DELETE ON sw_police.resource_exception_case
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_exception_case_change();
CREATE TRIGGER resource_exception_case_no_truncate BEFORE TRUNCATE ON sw_police.resource_exception_case
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_exception_event_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_exception_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_exception_event_no_truncate BEFORE TRUNCATE ON sw_police.resource_exception_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_disposition_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_disposition
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_disposition_no_truncate BEFORE TRUNCATE ON sw_police.resource_disposition
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_EXCEPTION_RECORDED','Police resource loss, theft, damage, recovery, write-off or disposal recorded'),
 ('RESOURCE_ASSET_WRITTEN_OFF','Police resource asset written off'),
 ('RESOURCE_ASSET_DISPOSED','Police resource asset disposed')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_record_resource_exception(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_exception_case_id text,p_asset_id text,p_case_kind text,p_reason text,
  p_evidence_ref text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $resource_exception$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; prior sw_police.resource_exception_case%ROWTYPE;
  event_id bigint; attrs jsonb; event_code text; event_kind text;
  next_lifecycle text; next_serviceability text; disposition_id text;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_exception_case',p_exception_case_id,p_expected_tick);
  IF p_case_kind IS NULL OR p_case_kind NOT IN ('loss','theft','damage','recovery','resolved','write_off','disposal')
     OR p_exception_case_id IS NULL OR length(btrim(p_exception_case_id)) NOT BETWEEN 1 AND 160
     OR p_asset_id IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000
     OR p_evidence_ref IS NULL OR length(btrim(p_evidence_ref)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'BP09 exception requires a supported case kind, asset, reason and evidence reference';
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  attrs:=jsonb_build_object('operation','resource_exception','exception_case_id',p_exception_case_id,
    'asset_id',p_asset_id,'case_kind',p_case_kind,'evidence_ref',p_evidence_ref,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'exception_case_id'=p_exception_case_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'case_kind'=p_case_kind
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'reason'=p_reason AND e.attributes->>'evidence_ref'=p_evidence_ref;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 exception idempotency conflict'; END IF;
    RETURN event_id;
  END IF;

  IF p_case_kind IN ('loss','theft','damage') THEN
    IF EXISTS(SELECT 1 FROM sw_police.resource_exception_case
      WHERE asset_id=p_asset_id AND case_state='open') THEN
      RAISE EXCEPTION 'asset already has an open exception case';
    END IF;
    IF EXISTS(SELECT 1 FROM sw_police.resource_asset_custody WHERE asset_id=p_asset_id AND returned_tick IS NULL)
       OR EXISTS(SELECT 1 FROM sw_police.resource_asset_external_loan WHERE asset_id=p_asset_id AND loan_state='open')
       OR EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation WHERE asset_id=p_asset_id AND reservation_state='reserved')
       OR EXISTS(SELECT 1 FROM sw_police.resource_work_order WHERE asset_id=p_asset_id
         AND work_state IN ('open','in_progress','completed_pending_acceptance')) THEN
      RAISE EXCEPTION 'loss/damage case requires custody, external loan, reservation and work order reconciliation first';
    END IF;
    event_kind:='opened'; event_code:='RESOURCE_EXCEPTION_RECORDED';
  ELSIF p_case_kind IN ('recovery','resolved') THEN
    SELECT * INTO STRICT prior FROM sw_police.resource_exception_case
      WHERE exception_case_id=p_exception_case_id AND asset_id=p_asset_id AND case_state='open'
      FOR UPDATE;
    IF p_case_kind='recovery' AND asset.lifecycle_state<>'lost' THEN
      RAISE EXCEPTION 'only a lost asset can be recorded as recovered';
    END IF;
    event_kind:=CASE WHEN p_case_kind='recovery' THEN 'recovered' ELSE 'resolved' END;
    event_code:='RESOURCE_EXCEPTION_RECORDED';
  ELSE
    SELECT * INTO STRICT prior FROM sw_police.resource_exception_case
      WHERE exception_case_id=p_exception_case_id AND asset_id=p_asset_id
      FOR UPDATE;
    IF EXISTS(SELECT 1 FROM sw_police.resource_allocation WHERE asset_id=p_asset_id AND status='active') THEN
      RAISE EXCEPTION 'BP09 write-off/disposal requires all active allocations to be released';
    END IF;
    IF EXISTS(SELECT 1 FROM sw_police.resource_asset_custody WHERE asset_id=p_asset_id AND returned_tick IS NULL)
       OR EXISTS(SELECT 1 FROM sw_police.resource_asset_external_loan WHERE asset_id=p_asset_id AND loan_state='open')
       OR EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation WHERE asset_id=p_asset_id AND reservation_state='reserved')
       OR EXISTS(SELECT 1 FROM sw_police.resource_work_order WHERE asset_id=p_asset_id
         AND work_state IN ('open','in_progress','completed_pending_acceptance')) THEN
      RAISE EXCEPTION 'BP09 write-off/disposal requires custody, loan, reservation and work order reconciliation';
    END IF;
    IF p_case_kind='write_off' THEN
      IF prior.case_state NOT IN ('open','recovered')
         OR asset.lifecycle_state NOT IN ('lost','maintenance','quarantined') THEN
        RAISE EXCEPTION 'write-off requires a documented unresolved exception and an unserviceable asset';
      END IF;
      event_kind:='written_off'; event_code:='RESOURCE_ASSET_WRITTEN_OFF';
    ELSE
      IF asset.lifecycle_state<>'written_off'
         OR NOT EXISTS(SELECT 1 FROM sw_police.resource_disposition
           WHERE asset_id=p_asset_id AND disposition_kind='write_off') THEN
        RAISE EXCEPTION 'disposal requires a previously approved write-off';
      END IF;
      IF prior.case_state NOT IN ('recovered','resolved') THEN
        RAISE EXCEPTION 'disposal requires a closed exception case';
      END IF;
      event_kind:='disposed'; event_code:='RESOURCE_ASSET_DISPOSED';
    END IF;
  END IF;

  event_id:=sw_police.bp09_emit_event(event_code,p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
  IF p_case_kind IN ('loss','theft','damage') THEN
    INSERT INTO sw_police.resource_exception_case(
      exception_case_id,asset_id,case_kind,case_state,effective_tick,actor_ref,decision_id,
      reason,source_ref,source_event_id
    ) VALUES(p_exception_case_id,p_asset_id,p_case_kind,'open',p_expected_tick,actor,
      p_decision_id,p_reason,p_source_ref,event_id);
  ELSIF p_case_kind IN ('recovery','resolved')
     OR (p_case_kind='write_off' AND prior.case_state='open') THEN
    PERFORM set_config('sw_police.bp09_writer','on',true);
    UPDATE sw_police.resource_exception_case SET case_state=CASE
        WHEN p_case_kind='recovery' THEN 'recovered' ELSE 'resolved' END,
      closed_tick=p_expected_tick,closing_actor_ref=actor,closing_decision_id=p_decision_id,
      closing_reason=p_reason,closing_source_ref=p_source_ref,closing_event_id=event_id
      WHERE exception_case_id=p_exception_case_id;
  END IF;

  PERFORM set_config('sw_police.bp09_writer','on',true);
  IF p_case_kind IN ('loss','theft') THEN
    next_lifecycle:='lost'; next_serviceability:='unserviceable';
  ELSIF p_case_kind='damage' THEN
    next_lifecycle:='quarantined'; next_serviceability:='unserviceable';
  ELSIF p_case_kind='recovery' THEN
    next_lifecycle:='maintenance'; next_serviceability:='unserviceable';
  ELSIF p_case_kind='write_off' THEN
    next_lifecycle:='written_off'; next_serviceability:='unserviceable';
  ELSIF p_case_kind='disposal' THEN
    next_lifecycle:='disposed'; next_serviceability:='unserviceable';
  ELSE
    next_lifecycle:=asset.lifecycle_state; next_serviceability:=asset.serviceability_state;
  END IF;
  IF (asset.lifecycle_state,asset.serviceability_state) IS DISTINCT FROM (next_lifecycle,next_serviceability) THEN
    UPDATE sw_police.resource_asset SET lifecycle_state=next_lifecycle,
      serviceability_state=next_serviceability WHERE asset_id=p_asset_id;
    INSERT INTO sw_police.resource_asset_event(
      asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
      prior_serviceability_state,resulting_serviceability_state,effective_tick,
      source_event_id,actor_ref,reason,source_ref
    ) VALUES(p_asset_id,CASE WHEN p_case_kind IN ('loss','theft') THEN 'lost'
      WHEN p_case_kind='recovery' THEN 'recovered' ELSE 'lifecycle_changed' END,
      asset.lifecycle_state,next_lifecycle,asset.serviceability_state,next_serviceability,
      p_expected_tick,event_id,actor,p_reason,p_source_ref);
  END IF;
  IF p_case_kind IN ('write_off','disposal') THEN
    disposition_id:=p_exception_case_id||':'||p_case_kind;
    INSERT INTO sw_police.resource_disposition(
      disposition_id,asset_id,disposition_kind,disposition_tick,actor_ref,
      decision_id,reason,evidence_ref,source_ref,source_event_id
    ) VALUES(disposition_id,p_asset_id,p_case_kind,p_expected_tick,actor,p_decision_id,
      p_reason,p_evidence_ref,p_source_ref,event_id);
  END IF;
  INSERT INTO sw_police.resource_exception_event(
    exception_case_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_exception_case_id,event_kind,p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$resource_exception$;

CREATE VIEW sw_police.resource_exception_status AS
SELECT exception_case_id,asset_id,case_kind,case_state,effective_tick,
  actor_ref,reason,closed_tick,closing_actor_ref
FROM sw_police.resource_exception_case;

ALTER TABLE sw_police.resource_exception_case OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_exception_event OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_disposition OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_exception_case_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_record_resource_exception(uuid,uuid,text,bigint,text,text,text,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.resource_exception_case,sw_police.resource_exception_event,
  sw_police.resource_disposition,sw_police.resource_exception_status
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_exception_case,sw_police.resource_exception_event,
  sw_police.resource_disposition,sw_police.resource_exception_status
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_exception_case_change(),
  sw_police.bp09_record_resource_exception(uuid,uuid,text,bigint,text,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_record_resource_exception(uuid,uuid,text,bigint,text,text,text,text,text,text,text)
  TO sw_game_command;
