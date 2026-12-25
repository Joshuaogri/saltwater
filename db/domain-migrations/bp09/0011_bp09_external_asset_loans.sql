-- BP09 controlled external asset loans and inspected return.
-- A loan return does not bypass inspection, recall, defect or serviceability controls.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
     OR to_regclass('sw_police.resource_asset_inspection') IS NULL THEN
    RAISE EXCEPTION 'BP09 external loans require authorized resource and inspection interfaces';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_asset_external_loan (
  loan_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  borrower_ref text NOT NULL,
  borrower_contact_ref text,
  loaned_tick bigint NOT NULL CHECK(loaned_tick>=0),
  due_tick bigint NOT NULL CHECK(due_tick>loaned_tick),
  return_location_ref text NOT NULL,
  loan_state text NOT NULL CHECK(loan_state IN ('open','returned')),
  loaned_by_ref text NOT NULL,
  loan_decision_id text NOT NULL,
  loan_reason text NOT NULL,
  loan_source_ref text NOT NULL UNIQUE,
  loan_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  returned_tick bigint,
  returned_by_ref text,
  return_decision_id text,
  return_reason text,
  return_source_ref text,
  return_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  return_inspection_id text REFERENCES sw_police.resource_asset_inspection(inspection_id) ON DELETE RESTRICT,
  CHECK(
    (loan_state='open' AND returned_tick IS NULL AND returned_by_ref IS NULL
      AND return_decision_id IS NULL AND return_reason IS NULL
      AND return_source_ref IS NULL AND return_event_id IS NULL AND return_inspection_id IS NULL)
    OR
    (loan_state='returned' AND returned_tick IS NOT NULL AND returned_by_ref IS NOT NULL
      AND return_decision_id IS NOT NULL AND return_reason IS NOT NULL
      AND return_source_ref IS NOT NULL AND return_event_id IS NOT NULL
      AND return_inspection_id IS NOT NULL AND returned_tick>=loaned_tick)
  )
);
CREATE UNIQUE INDEX resource_asset_one_open_external_loan
  ON sw_police.resource_asset_external_loan(asset_id) WHERE loan_state='open';

CREATE TABLE sw_police.resource_asset_external_loan_event (
  loan_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  loan_id text NOT NULL REFERENCES sw_police.resource_asset_external_loan(loan_id) ON DELETE RESTRICT,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('loaned','returned')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_external_loan_event_history_idx
  ON sw_police.resource_asset_external_loan_event(asset_id,loan_event_id);

CREATE FUNCTION sw_police.guard_resource_external_loan_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 external loan changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 external loan records cannot be deleted'; END IF;
  IF (OLD.loan_id,OLD.asset_id,OLD.borrower_ref,OLD.borrower_contact_ref,OLD.loaned_tick,
      OLD.due_tick,OLD.return_location_ref,OLD.loaned_by_ref,OLD.loan_decision_id,
      OLD.loan_reason,OLD.loan_source_ref,OLD.loan_event_id)
     IS DISTINCT FROM
     (NEW.loan_id,NEW.asset_id,NEW.borrower_ref,NEW.borrower_contact_ref,NEW.loaned_tick,
      NEW.due_tick,NEW.return_location_ref,NEW.loaned_by_ref,NEW.loan_decision_id,
      NEW.loan_reason,NEW.loan_source_ref,NEW.loan_event_id)
     OR OLD.loan_state<>'open' OR NEW.loan_state<>'returned' THEN
    RAISE EXCEPTION 'BP09 external loan origin is immutable and may return only once';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_asset_external_loan_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_external_loan
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_external_loan_change();
CREATE TRIGGER resource_asset_external_loan_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_external_loan
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_external_loan_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_external_loan_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_external_loan_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_external_loan_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_LOANED_EXTERNALLY','Police asset issued under an approved external loan'),
 ('RESOURCE_ASSET_EXTERNAL_LOAN_RETURNED','Externally loaned police asset returned and inspected')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_issue_external_loan(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_loan_id text,p_asset_id text,p_borrower_ref text,p_borrower_contact_ref text,
  p_due_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_issue_external_loan$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset_external_loan',p_loan_id,p_expected_tick);
  IF p_loan_id IS NULL OR length(btrim(p_loan_id)) NOT BETWEEN 1 AND 160
     OR p_asset_id IS NULL
     OR p_borrower_ref IS NULL OR length(btrim(p_borrower_ref)) NOT BETWEEN 1 AND 200
     OR (p_borrower_contact_ref IS NOT NULL AND length(btrim(p_borrower_contact_ref)) NOT BETWEEN 1 AND 200)
     OR p_due_tick IS NULL OR p_due_tick<=p_expected_tick
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 external loan requires borrower, future due tick, identifier and reason';
  END IF;
  attrs:=jsonb_build_object('operation','external_loan_issue','loan_id',p_loan_id,
    'asset_id',p_asset_id,'borrower_ref',p_borrower_ref,
    'borrower_contact_ref',p_borrower_contact_ref,'due_tick',p_due_tick,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'loan_id'=p_loan_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'borrower_ref'=p_borrower_ref
        AND e.attributes->>'borrower_contact_ref' IS NOT DISTINCT FROM p_borrower_contact_ref
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'due_tick'=p_due_tick::text AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 external loan idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  IF asset.lifecycle_state NOT IN ('allocated','available') OR asset.serviceability_state<>'serviceable' THEN
    RAISE EXCEPTION 'only available serviceable assets can be loaned externally';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.resource_asset_recall_status WHERE asset_id=p_asset_id)
     OR EXISTS(SELECT 1 FROM sw_police.resource_asset_defect_status ds
       JOIN sw_police.resource_asset_defect d ON d.defect_id=ds.defect_id
       WHERE d.asset_id=p_asset_id AND ds.defect_state IN ('open','work_ordered'))
     OR EXISTS(SELECT 1 FROM sw_police.resource_asset_custody cu
       WHERE cu.asset_id=p_asset_id AND cu.returned_tick IS NULL)
     OR EXISTS(SELECT 1 FROM sw_police.resource_work_order wo
       WHERE wo.asset_id=p_asset_id AND wo.work_state IN ('open','in_progress','completed_pending_acceptance'))
     OR EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation r
       WHERE r.asset_id=p_asset_id AND r.reservation_state='reserved') THEN
    RAISE EXCEPTION 'recalled, defective, issued, reserved or maintenance-held assets cannot be loaned';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_LOANED_EXTERNALLY',p_expected_tick,actor,
    p_source_ref,p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_asset_external_loan(
    loan_id,asset_id,borrower_ref,borrower_contact_ref,loaned_tick,due_tick,
    return_location_ref,loan_state,loaned_by_ref,loan_decision_id,loan_reason,
    loan_source_ref,loan_event_id
  ) VALUES(p_loan_id,p_asset_id,p_borrower_ref,p_borrower_contact_ref,p_expected_tick,p_due_tick,
    asset.location_ref,'open',actor,p_decision_id,p_reason,p_source_ref,event_id);
  INSERT INTO sw_police.resource_asset_external_loan_event(
    loan_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_loan_id,p_asset_id,'loaned',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_asset SET lifecycle_state='issued',
    location_ref='EXTERNAL-LOAN:'||p_loan_id WHERE asset_id=p_asset_id;
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'lifecycle_changed',asset.lifecycle_state,'issued',
    asset.serviceability_state,asset.serviceability_state,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN event_id;
END
$bp09_issue_external_loan$;

CREATE FUNCTION sw_police.bp09_return_external_loan(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_loan_id text,p_inspection_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_return_external_loan$
DECLARE actor text; loan sw_police.resource_asset_external_loan%ROWTYPE;
  inspection sw_police.resource_asset_inspection%ROWTYPE; asset sw_police.resource_asset%ROWTYPE;
  event_id bigint; next_lifecycle text; next_serviceability text; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset_external_loan',p_loan_id,p_expected_tick);
  SELECT * INTO STRICT loan FROM sw_police.resource_asset_external_loan WHERE loan_id=p_loan_id FOR UPDATE;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=loan.asset_id FOR UPDATE;
  IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 external loan return requires a reason';
  END IF;
  attrs:=jsonb_build_object('operation','external_loan_return','loan_id',p_loan_id,
    'asset_id',loan.asset_id,'inspection_id',p_inspection_id,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'loan_id'=p_loan_id
        AND e.attributes->>'inspection_id'=p_inspection_id AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 external loan return idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF loan.loan_state<>'open' OR asset.lifecycle_state<>'issued' THEN
    RAISE EXCEPTION 'only an open external loan with an issued asset can be returned';
  END IF;
  SELECT * INTO STRICT inspection FROM sw_police.resource_asset_inspection
    WHERE inspection_id=p_inspection_id AND asset_id=loan.asset_id;
  IF inspection.inspection_kind<>'post_incident'
     OR inspection.outcome NOT IN ('passed','failed','restricted','quarantined') THEN
    RAISE EXCEPTION 'external loan return requires a recorded post-incident inspection';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_EXTERNAL_LOAN_RETURNED',p_expected_tick,actor,
    p_source_ref,p_idempotency_key,attrs);
  next_lifecycle:=CASE WHEN inspection.outcome='quarantined' THEN 'quarantined'
    WHEN inspection.outcome='passed' AND NOT EXISTS(
      SELECT 1 FROM sw_police.resource_asset_recall_status WHERE asset_id=loan.asset_id
    ) AND NOT EXISTS(
      SELECT 1 FROM sw_police.resource_asset_defect_status ds
      JOIN sw_police.resource_asset_defect d ON d.defect_id=ds.defect_id
      WHERE d.asset_id=loan.asset_id AND ds.defect_state IN ('open','work_ordered')
    ) THEN CASE WHEN EXISTS(
      SELECT 1 FROM sw_police.resource_allocation a WHERE a.asset_id=loan.asset_id
        AND a.status='active' AND a.effective_to_tick IS NULL
    ) THEN 'allocated' ELSE 'available' END
    ELSE 'maintenance' END;
  next_serviceability:=CASE WHEN next_lifecycle IN ('allocated','available') THEN 'serviceable' ELSE 'unserviceable' END;
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_asset_external_loan SET loan_state='returned',
    returned_tick=p_expected_tick,returned_by_ref=actor,return_decision_id=p_decision_id,
    return_reason=p_reason,return_source_ref=p_source_ref,return_event_id=event_id,
    return_inspection_id=p_inspection_id WHERE loan_id=p_loan_id;
  UPDATE sw_police.resource_asset SET lifecycle_state=next_lifecycle,
    serviceability_state=next_serviceability,location_ref=loan.return_location_ref
    WHERE asset_id=loan.asset_id;
  INSERT INTO sw_police.resource_asset_external_loan_event(
    loan_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_loan_id,loan.asset_id,'returned',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(loan.asset_id,'lifecycle_changed',asset.lifecycle_state,next_lifecycle,
    asset.serviceability_state,next_serviceability,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN event_id;
END
$bp09_return_external_loan$;

CREATE VIEW sw_police.resource_asset_external_loan_status AS
SELECT l.loan_id,l.asset_id,l.borrower_ref,l.loaned_tick,l.due_tick,l.loan_state,
  (l.loan_state='open' AND l.due_tick<=s.world_tick) AS overdue
FROM sw_police.resource_asset_external_loan l
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1;

REVOKE ALL ON sw_police.resource_asset_external_loan,sw_police.resource_asset_external_loan_event,
  sw_police.resource_asset_external_loan_status FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_asset_external_loan,sw_police.resource_asset_external_loan_event,
  sw_police.resource_asset_external_loan_status TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_external_loan_change() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_issue_external_loan(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text),
  sw_police.bp09_return_external_loan(uuid,uuid,text,bigint,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_issue_external_loan(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text),
  sw_police.bp09_return_external_loan(uuid,uuid,text,bigint,text,text,text,text,text)
  TO sw_game_command;
