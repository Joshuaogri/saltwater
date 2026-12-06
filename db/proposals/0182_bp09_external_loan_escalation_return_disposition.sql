-- BP09 external-loan overdue escalation and returned-condition disposition.
-- Proposal only: depends on proposals 0157 and 0180; not applied to Neon or tested.
BEGIN;

CREATE TABLE sw_police.resource_external_loan_escalation (
  escalation_id text PRIMARY KEY,
  external_loan_id text NOT NULL REFERENCES sw_police.resource_external_loan(external_loan_id),
  escalation_level text NOT NULL CHECK (escalation_level IN ('due_notice','overdue_notice','senior_review')),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  action_ref text NOT NULL,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE (external_loan_id, escalation_level)
);
CREATE INDEX resource_external_loan_escalation_history_idx
 ON sw_police.resource_external_loan_escalation(external_loan_id,effective_tick);

CREATE TABLE sw_police.resource_external_loan_return_assessment (
  assessment_id text PRIMARY KEY,
  external_loan_id text NOT NULL UNIQUE REFERENCES sw_police.resource_external_loan(external_loan_id),
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  inspection_id text NOT NULL UNIQUE REFERENCES sw_police.resource_asset_inspection(inspection_id),
  disposition text NOT NULL CHECK(disposition IN
    ('accepted_for_review','restricted_pending_action','quarantined_pending_action')),
  recorded_tick bigint NOT NULL CHECK(recorded_tick >= 0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_police.guard_external_loan_followup_immutable()
RETURNS trigger LANGUAGE plpgsql AS $followup$
BEGIN
 RAISE EXCEPTION 'external-loan follow-up records are append-only';
END
$followup$;
CREATE TRIGGER resource_external_loan_escalation_immutable
 BEFORE UPDATE OR DELETE ON sw_police.resource_external_loan_escalation
 FOR EACH ROW EXECUTE FUNCTION sw_police.guard_external_loan_followup_immutable();
CREATE TRIGGER resource_external_loan_return_assessment_immutable
 BEFORE UPDATE OR DELETE ON sw_police.resource_external_loan_return_assessment
 FOR EACH ROW EXECUTE FUNCTION sw_police.guard_external_loan_followup_immutable();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_EXTERNAL_LOAN_ESCALATED','Authorised overdue external-loan escalation recorded'),
 ('RESOURCE_EXTERNAL_LOAN_RETURN_ASSESSED','Returned external-loan asset condition routed to inspection')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_external_loan_escalation(
 p_loan_id text,p_level text,p_actor_ref text,p_decision_id text,
 p_reason text,p_action_ref text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $loan_escalation$
DECLARE
 v_tick bigint; v_loan sw_police.resource_external_loan%ROWTYPE;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb; v_type smallint;
 v_event bigint; v_id text;
BEGIN
 IF p_level NOT IN ('due_notice','overdue_notice','senior_review')
 OR length(btrim(coalesce(p_loan_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_action_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'valid loan, escalation level, authority, action and provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:LOAN_ESCALATE:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_loan FROM sw_police.resource_external_loan
 WHERE external_loan_id=p_loan_id FOR UPDATE;
 IF v_loan.loan_state NOT IN ('open','overdue') THEN
  RAISE EXCEPTION 'closed external loans cannot be escalated';
 END IF;
 IF (p_level='due_notice' AND v_tick<v_loan.due_tick)
 OR (p_level IN ('overdue_notice','senior_review') AND v_tick<=v_loan.due_tick) THEN
  RAISE EXCEPTION 'escalation level is not yet eligible at the current world tick';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_external_loan_escalation',
  'loan_id',p_loan_id,'level',p_level,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason,'action_ref',p_action_ref);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:LOAN_ESCALATE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'external-loan escalation idempotency conflict';
  END IF;
  RETURN 'SWPS-LOAN-ESC-'||md5('BP09:LOAN_ESCALATE:'||p_idempotency_key);
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_external_loan_escalation
  WHERE external_loan_id=p_loan_id AND escalation_level=p_level) THEN
  RAISE EXCEPTION 'this escalation level has already been recorded for the loan';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.external_loan_escalate','resource_external_loan',p_loan_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit external-loan escalation';
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_EXTERNAL_LOAN_ESCALATED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_external_loan',NULL,p_loan_id,
  p_source_ref,v_attrs,'BP09:LOAN_ESCALATE:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 v_id:='SWPS-LOAN-ESC-'||md5('BP09:LOAN_ESCALATE:'||p_idempotency_key);
 INSERT INTO sw_police.resource_external_loan_escalation(
  escalation_id,external_loan_id,escalation_level,effective_tick,actor_ref,
  decision_id,reason,action_ref,source_event_id)
 VALUES(v_id,p_loan_id,p_level,v_tick,p_actor_ref,p_decision_id,p_reason,p_action_ref,v_event);
 RETURN v_id;
END
$loan_escalation$;

CREATE FUNCTION sw_police.assess_returned_external_loan_asset(
 p_loan_id text,p_outcome text,p_checklist_version text,p_findings text,
 p_actor_ref text,p_decision_id text,p_reason text,p_source_ref text,
 p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $loan_return_assessment$
DECLARE
 v_tick bigint; v_loan sw_police.resource_external_loan%ROWTYPE;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb; v_type smallint;
 v_event bigint; v_inspection_id text; v_disposition text; v_assessment_id text;
BEGIN
 IF p_outcome NOT IN ('passed','failed','restricted','quarantined')
 OR length(btrim(coalesce(p_loan_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_checklist_version,''))) NOT BETWEEN 1 AND 120
 OR length(btrim(coalesce(p_findings,''))) NOT BETWEEN 1 AND 4000
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'returned-asset assessment requires a valid inspection outcome and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:LOAN_RETURN_ASSESS:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_loan FROM sw_police.resource_external_loan
 WHERE external_loan_id=p_loan_id FOR UPDATE;
 IF v_loan.loan_state NOT IN ('returned','closed_exception') THEN
  RAISE EXCEPTION 'asset condition can only be assessed after recorded loan return';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_external_loan_return_assessment',
  'loan_id',p_loan_id,'asset_id',v_loan.asset_id,'outcome',p_outcome,
  'checklist_version',p_checklist_version,'findings',p_findings,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:LOAN_RETURN_ASSESS:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'returned-asset assessment idempotency conflict';
  END IF;
  RETURN 'SWPS-LOAN-ASSESS-'||md5('BP09:LOAN_RETURN_ASSESS:'||p_idempotency_key);
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_external_loan_return_assessment
  WHERE external_loan_id=p_loan_id) THEN
  RAISE EXCEPTION 'returned external-loan asset already has a disposition assessment';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.inspect','resource_asset',v_loan.asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit returned-asset inspection';
 END IF;
 -- Reuse BP09's canonical inspection writer; do not create a second inspection system.
 v_inspection_id:=sw_police.record_resource_asset_inspection(
  v_loan.asset_id,'post_incident',p_outcome,p_checklist_version,p_findings,
  NULL,p_actor_ref,p_decision_id,p_reason,
  p_source_ref||':inspection',p_idempotency_key||':inspection');
 v_disposition:=CASE p_outcome
  WHEN 'passed' THEN 'accepted_for_review'
  WHEN 'restricted' THEN 'restricted_pending_action'
  ELSE 'quarantined_pending_action' END;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_EXTERNAL_LOAN_RETURN_ASSESSED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'resource_external_loan',NULL,p_loan_id,
  p_source_ref,v_attrs,'BP09:LOAN_RETURN_ASSESS:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 v_assessment_id:='SWPS-LOAN-ASSESS-'||md5('BP09:LOAN_RETURN_ASSESS:'||p_idempotency_key);
 INSERT INTO sw_police.resource_external_loan_return_assessment(
  assessment_id,external_loan_id,asset_id,inspection_id,disposition,recorded_tick,
  actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(v_assessment_id,p_loan_id,v_loan.asset_id,v_inspection_id,v_disposition,
  v_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event);
 RETURN v_assessment_id;
END
$loan_return_assessment$;

REVOKE ALL ON sw_police.resource_external_loan_escalation,
 sw_police.resource_external_loan_return_assessment FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_external_loan_escalation,
 sw_police.resource_external_loan_return_assessment TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_external_loan_escalation(text,text,text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_external_loan_escalation(text,text,text,text,text,text,text,text)
 TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.assess_returned_external_loan_asset(text,text,text,text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.assess_returned_external_loan_asset(text,text,text,text,text,text,text,text,text)
 TO sw_game_command;

COMMENT ON TABLE sw_police.resource_external_loan_escalation IS
 'Append-only, BP30-authorised overdue escalation; records actions without changing loan facts or sending external communications.';
COMMENT ON TABLE sw_police.resource_external_loan_return_assessment IS
 'Links a returned loan asset to the canonical BP09 inspection writer; passing inspection is evidence only and does not itself release quarantine or certify availability.';

COMMIT;
