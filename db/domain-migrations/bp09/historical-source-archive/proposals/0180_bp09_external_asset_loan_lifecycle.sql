-- BP09 external asset loans: ownership remains with Saltwater; custody and
-- return obligations are explicit. Proposal only; not applied to Neon or tested.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_EXTERNAL_LOAN_OPENED','Police asset placed under a controlled external loan'),
 ('RESOURCE_EXTERNAL_LOAN_CLOSED','Police asset external loan returned and closed')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_external_loan (
 external_loan_id text PRIMARY KEY,
 asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
 borrower_org_ref text NOT NULL,
 agreement_ref text NOT NULL,
 purpose text NOT NULL,
 scope_description text NOT NULL,
 external_custodian_ref text NOT NULL,
 issued_location_ref text NOT NULL,
 expected_return_location_ref text NOT NULL,
 issued_tick bigint NOT NULL CHECK(issued_tick>=0),
 due_tick bigint NOT NULL CHECK(due_tick>issued_tick),
 issue_actor_ref text NOT NULL,
 issue_decision_id text NOT NULL,
 issue_reason text NOT NULL,
 access_restrictions text NOT NULL,
 condition_at_issue text NOT NULL,
 issue_source_ref text NOT NULL UNIQUE,
 issue_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 loan_state text NOT NULL DEFAULT 'open'
  CHECK(loan_state IN ('open','overdue','returned','closed_exception')),
 returned_tick bigint,
 returned_location_ref text,
 returned_condition text,
 return_actor_ref text,
 return_decision_id text,
 return_reason text,
 return_source_ref text UNIQUE,
 return_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK((loan_state IN ('open','overdue') AND returned_tick IS NULL
  AND returned_location_ref IS NULL AND returned_condition IS NULL
  AND return_actor_ref IS NULL AND return_decision_id IS NULL
  AND return_reason IS NULL AND return_source_ref IS NULL AND return_event_id IS NULL)
 OR (loan_state IN ('returned','closed_exception') AND returned_tick IS NOT NULL
  AND returned_location_ref IS NOT NULL AND returned_condition IS NOT NULL
  AND return_actor_ref IS NOT NULL AND return_decision_id IS NOT NULL
  AND return_reason IS NOT NULL AND return_source_ref IS NOT NULL AND return_event_id IS NOT NULL))
);
CREATE UNIQUE INDEX resource_external_loan_one_open_per_asset
 ON sw_police.resource_external_loan(asset_id)
 WHERE loan_state IN ('open','overdue');
CREATE INDEX resource_external_loan_due_idx
 ON sw_police.resource_external_loan(due_tick,loan_state);

CREATE TABLE sw_police.resource_external_loan_event (
 loan_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 external_loan_id text NOT NULL REFERENCES sw_police.resource_external_loan(external_loan_id),
 event_kind text NOT NULL CHECK(event_kind IN ('opened','returned','overdue')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_external_loan_event_history_idx
 ON sw_police.resource_external_loan_event(external_loan_id,effective_tick,loan_event_id);

CREATE FUNCTION sw_police.reject_external_loan_event_mutation()
RETURNS trigger LANGUAGE plpgsql AS $loan_history$
BEGIN
 RAISE EXCEPTION 'external loan event history is append-only';
END
$loan_history$;
CREATE TRIGGER resource_external_loan_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_external_loan_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_external_loan_event_mutation();

CREATE FUNCTION sw_police.open_resource_external_loan(
 p_loan_id text,p_asset_id text,p_borrower_org_ref text,p_agreement_ref text,
 p_purpose text,p_scope text,p_custodian_ref text,p_issued_location_ref text,
 p_return_location_ref text,p_due_tick bigint,p_access_restrictions text,
 p_condition text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $open_external_loan$
DECLARE
 v_tick bigint; v_asset sw_police.resource_asset%ROWTYPE;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb; v_type smallint; v_event bigint;
BEGIN
 IF length(btrim(coalesce(p_loan_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_borrower_org_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_agreement_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_purpose,''))) NOT BETWEEN 5 AND 500
 OR length(btrim(coalesce(p_scope,''))) NOT BETWEEN 5 AND 1000
 OR length(btrim(coalesce(p_custodian_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_issued_location_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_return_location_ref,''))) NOT BETWEEN 1 AND 200
 OR p_due_tick IS NULL OR p_due_tick<0
 OR length(btrim(coalesce(p_access_restrictions,''))) NOT BETWEEN 3 AND 1000
 OR length(btrim(coalesce(p_condition,''))) NOT BETWEEN 3 AND 1000
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'external loan requires agreement, borrower, scope, custodian, term, condition, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:EXTERNAL_LOAN:OPEN:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 IF p_due_tick<=v_tick THEN RAISE EXCEPTION 'external loan due tick must be after current simulation tick'; END IF;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=p_asset_id FOR UPDATE;
 IF v_asset.lifecycle_state IN ('lost','retired','disposed','quarantined','issued')
 OR v_asset.serviceability_state<>'serviceable' THEN
  RAISE EXCEPTION 'asset must be serviceable, not issued, lost, retired, disposed or quarantined';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_custody
  WHERE asset_id=p_asset_id AND returned_tick IS NULL) THEN
  RAISE EXCEPTION 'asset has open internal personnel custody';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation
  WHERE asset_id=p_asset_id AND reservation_state='active'
   AND expires_tick>v_tick) THEN
  RAISE EXCEPTION 'asset has an active or future reservation; release or fulfil it before external loan';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_external_loan_open','loan_id',p_loan_id,
  'asset_id',p_asset_id,'borrower_org_ref',p_borrower_org_ref,'agreement_ref',p_agreement_ref,
  'purpose',p_purpose,'scope',p_scope,'custodian_ref',p_custodian_ref,
  'issued_location_ref',p_issued_location_ref,'return_location_ref',p_return_location_ref,
  'due_tick',p_due_tick,'access_restrictions',p_access_restrictions,
  'condition',p_condition,'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:EXTERNAL_LOAN:OPEN:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'external loan opening idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_external_loan
  WHERE asset_id=p_asset_id AND loan_state IN ('open','overdue')) THEN
  RAISE EXCEPTION 'asset already has an open external loan';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.external_loan','resource_asset',p_asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit external loan';
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_EXTERNAL_LOAN_OPENED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
  p_asset_id,p_source_ref,v_attrs,'BP09:EXTERNAL_LOAN:OPEN:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 INSERT INTO sw_police.resource_external_loan(external_loan_id,asset_id,
  borrower_org_ref,agreement_ref,purpose,scope_description,external_custodian_ref,
  issued_location_ref,expected_return_location_ref,issued_tick,due_tick,
  issue_actor_ref,issue_decision_id,issue_reason,access_restrictions,
  condition_at_issue,issue_source_ref,issue_event_id)
 VALUES(p_loan_id,p_asset_id,p_borrower_org_ref,p_agreement_ref,p_purpose,p_scope,
  p_custodian_ref,p_issued_location_ref,p_return_location_ref,v_tick,p_due_tick,
  p_actor_ref,p_decision_id,p_reason,p_access_restrictions,p_condition,p_source_ref,v_event);
 INSERT INTO sw_police.resource_external_loan_event(external_loan_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_loan_id,'opened',v_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event);
 -- Mark the asset unavailable to ordinary internal issue/movement while it is
 -- under external custody. The recorded issue location is restored on return.
 UPDATE sw_police.resource_asset
 SET lifecycle_state='issued',location_ref='EXTERNAL-LOAN:'||p_loan_id
 WHERE asset_id=p_asset_id;
 RETURN v_event;
END
$open_external_loan$;

CREATE FUNCTION sw_police.return_resource_external_loan(
 p_loan_id text,p_returned_location_ref text,p_returned_condition text,
 p_actor_ref text,p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $return_external_loan$
DECLARE
 v_tick bigint; v_loan sw_police.resource_external_loan%ROWTYPE;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb; v_type smallint; v_event bigint;
BEGIN
 IF length(btrim(coalesce(p_loan_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_returned_location_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_returned_condition,''))) NOT BETWEEN 3 AND 1000
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'external loan return requires location, condition, authority, reason and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:EXTERNAL_LOAN:RETURN:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_loan FROM sw_police.resource_external_loan
 WHERE external_loan_id=p_loan_id FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_external_loan_return','loan_id',p_loan_id,
  'asset_id',v_loan.asset_id,'location_ref',p_returned_location_ref,
  'condition',p_returned_condition,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:EXTERNAL_LOAN:RETURN:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'external loan return idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 IF v_loan.loan_state NOT IN ('open','overdue') THEN
  RAISE EXCEPTION 'external loan is already closed';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.external_loan_return','resource_asset',v_loan.asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit external loan return';
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_EXTERNAL_LOAN_CLOSED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
  v_loan.asset_id,p_source_ref,v_attrs,'BP09:EXTERNAL_LOAN:RETURN:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 UPDATE sw_police.resource_external_loan SET loan_state='returned',
  returned_tick=v_tick,returned_location_ref=p_returned_location_ref,
  returned_condition=p_returned_condition,return_actor_ref=p_actor_ref,
  return_decision_id=p_decision_id,return_reason=p_reason,
  return_source_ref=p_source_ref,return_event_id=v_event
 WHERE external_loan_id=p_loan_id;
 INSERT INTO sw_police.resource_external_loan_event(external_loan_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_loan_id,'returned',v_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event);
 UPDATE sw_police.resource_asset
 SET lifecycle_state='allocated',location_ref=p_returned_location_ref
 WHERE asset_id=v_loan.asset_id
  AND lifecycle_state='issued' AND location_ref='EXTERNAL-LOAN:'||p_loan_id;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'asset external-custody marker changed; return recorded only if asset state is consistent';
 END IF;
 RETURN v_event;
END
$return_external_loan$;

CREATE VIEW sw_police.resource_external_loan_status AS
SELECT l.external_loan_id,l.asset_id,l.borrower_org_ref,l.agreement_ref,
 l.external_custodian_ref,l.due_tick,s.world_tick,
 CASE WHEN l.loan_state='open' AND s.world_tick>l.due_tick THEN 'overdue'
  ELSE l.loan_state END AS effective_loan_state,
 l.expected_return_location_ref,l.returned_location_ref,l.returned_condition
FROM sw_police.resource_external_loan l CROSS JOIN sw_runtime.state s
WHERE s.singleton=1;

REVOKE ALL ON sw_police.resource_external_loan,sw_police.resource_external_loan_event,
 sw_police.resource_external_loan_status FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_external_loan,sw_police.resource_external_loan_event,
 sw_police.resource_external_loan_status TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.open_resource_external_loan(
 text,text,text,text,text,text,text,text,text,bigint,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.open_resource_external_loan(
 text,text,text,text,text,text,text,text,text,bigint,text,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.return_resource_external_loan(
 text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.return_resource_external_loan(
 text,text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON VIEW sw_police.resource_external_loan_status IS
 'Tick-aware external loan status; overdue is derived from BP37 world tick and never advances while simulation is paused. Loan does not transfer ownership or grant police authority.';

COMMIT;
