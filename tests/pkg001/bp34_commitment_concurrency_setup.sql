-- Disposable BP34 competing-commitment concurrency fixture.
\set ON_ERROR_STOP on
BEGIN;
CREATE SCHEMA IF NOT EXISTS sw_test;
CREATE TABLE IF NOT EXISTS sw_test.bp34_commitment_concurrency_fixture (
  fixture_id text PRIMARY KEY,
  allocation_ref text NOT NULL,
  decision_ref text NOT NULL,
  actor_ref text NOT NULL,
  expenditure_decision_ref text NOT NULL,
  expenditure_actor_ref text NOT NULL,
  effective_tick bigint NOT NULL
);
DELETE FROM sw_test.bp34_commitment_concurrency_fixture
WHERE fixture_id='BP34-COMMITMENT-CONCURRENCY';

INSERT INTO sw_governance.authority_grant(
  authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
  scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
) VALUES (
  'TEST-BP34-CONC-GRANT','TEST-GOVERNOR','TEST-BP34-CONC-ACTOR',
  'BUDGET_COMMITMENT','CREATE_BUDGET_COMMITMENT',
  'BUDGET_ALLOCATION','TEST-BP34-CONC-ALLOCATION',0,
  'TEST-BP34-CONC-DECISION','test:bp34:concurrency-grant'
);

INSERT INTO sw_governance.governance_decision(
  decision_id,decision_class,decision_status,proposer_ref,approver_ref,
  authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
) VALUES (
  'TEST-BP34-CONC-DECISION','CREATE_BUDGET_COMMITMENT','approved',
  'TEST-BP34-CONC-PROPOSER','TEST-BP34-CONC-ACTOR','TEST-BP34-CONC-GRANT',
  'BUDGET_ALLOCATION','TEST-BP34-CONC-ALLOCATION',0,
  'Disposable concurrent commitment capacity test','test:bp34:concurrency-decision',
  'test:bp34:concurrency-decision'
);

INSERT INTO sw_governance.authority_grant(
  authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
  scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
) VALUES (
  'TEST-BP34-CONC-EXP-GRANT','TEST-GOVERNOR','TEST-BP34-CONC-EXP-ACTOR',
  'BUDGET_EXPENDITURE','RECORD_BUDGET_EXPENDITURE',
  'BUDGET_ALLOCATION','TEST-BP34-CONC-ALLOCATION',0,
  'TEST-BP34-CONC-EXP-DECISION','test:bp34:concurrency-exp-grant'
);

INSERT INTO sw_governance.governance_decision(
  decision_id,decision_class,decision_status,proposer_ref,approver_ref,
  authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
) VALUES (
  'TEST-BP34-CONC-EXP-DECISION','RECORD_BUDGET_EXPENDITURE','approved',
  'TEST-BP34-CONC-EXP-PROPOSER','TEST-BP34-CONC-EXP-ACTOR','TEST-BP34-CONC-EXP-GRANT',
  'BUDGET_ALLOCATION','TEST-BP34-CONC-ALLOCATION',0,
  'Disposable concurrent expenditure capacity test','test:bp34:concurrency-exp-decision',
  'test:bp34:concurrency-exp-decision'
);

INSERT INTO sw_finance.budget_version(
  budget_version_ref,owner_institution_ref,version_no,currency_ref,
  effective_from_tick,approval_decision_ref,source_ref
) VALUES (
  'TEST-BP34-CONC-BUDGET','SWPS-DEP-001',1,'TEST-CURRENCY-REF',
  0,'TEST-BP34-CONC-DECISION','test:bp34:concurrency-budget'
);

INSERT INTO sw_finance.appropriation(
  appropriation_ref,budget_version_ref,purpose_ref,ceiling_minor_units,
  effective_from_tick,authority_decision_ref,source_ref
) VALUES (
  'TEST-BP34-CONC-APPROPRIATION','TEST-BP34-CONC-BUDGET','CONCURRENCY_TEST',
  500000,0,'TEST-BP34-CONC-DECISION','test:bp34:concurrency-appropriation'
);

INSERT INTO sw_finance.allocation(
  allocation_ref,appropriation_ref,cost_centre_ref,allocated_minor_units,
  effective_from_tick,authority_decision_ref,source_ref
) VALUES (
  'TEST-BP34-CONC-ALLOCATION','TEST-BP34-CONC-APPROPRIATION','TEST-CONCURRENCY',
  500000,0,'TEST-BP34-CONC-DECISION','test:bp34:concurrency-allocation'
);

INSERT INTO sw_test.bp34_commitment_concurrency_fixture(
  fixture_id,allocation_ref,decision_ref,actor_ref,expenditure_decision_ref,expenditure_actor_ref,effective_tick
) VALUES (
  'BP34-COMMITMENT-CONCURRENCY','TEST-BP34-CONC-ALLOCATION',
  'TEST-BP34-CONC-DECISION','TEST-BP34-CONC-ACTOR',
  'TEST-BP34-CONC-EXP-DECISION','TEST-BP34-CONC-EXP-ACTOR',0
);
COMMIT;
