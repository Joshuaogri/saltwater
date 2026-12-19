# BP06–BP11 Scenario-to-Database Traceability Index

**Version:** 0.1 — source inventory and evidence-link audit, 2026-12-19  
**Status:** FIVE EXISTING TRACEABILITY MATRICES FOUND; BP09 SCENARIO-LEVEL MATRIX GAP OPEN  
**Authority:** Original active BP06–BP11 specifications on GitHub `main`, their current implementation/evidence matrices, runtime adapters and tests.

## 1. Scope and counting

The six active specifications contain 382 numbered scenario IDs. These IDs are retained as scenario/acceptance coverage identifiers; they are not automatically formal criteria.

| BP | Native ID range | Count | Existing scenario evidence matrix | Primary database owner family |
|---|---|---:|---|---|
| BP06 | PERS-001–PERS-030 | 30 | `docs/implementation/BP06-PERS-001-030-traceability-2026-12-04.md` | BP06 personnel dossier, service/appointment and personnel-file history; person identity remains BP03 |
| BP07 | CAREER-001–CAREER-044 | 44 | `docs/implementation/BP07-CAREER-001-044-traceability-2026-12-04.md` | BP07 career episodes/events, eligibility snapshots, rank/appointment transitions |
| BP08 | UNIT-001–UNIT-040 | 40 | `docs/implementation/BP08-UNIT-001-040-traceability-2026-12-08.md` | BP08 unit, establishment/post, membership, roster and deployment records |
| BP09 | RES-001–RES-058 | 58 | No active dedicated scenario-to-evidence matrix located | BP09 resource model, asset/stock identity, custody, inspection, work order, reservation, readiness and external-loan records |
| BP10 | PAT-001–PAT-090 | 90 | `docs/blueprint/divisions/BP10-PAT-TRACEABILITY.md` | BP10 patrol plan/activity, field task, movement, checkpoint, observation and handover records |
| BP11 | COM-001–COM-120 | 120 | `docs/implementation/BP11-COM-001-120-TRACEABILITY-2026-12-06.md` | BP11 contact/call, CAD, dispatch, message/radio and acknowledgement chronology |

**Subtotal: 382 scenario IDs.** This does not include BP12–BP15 source-specific acceptance because those divisions use different acceptance formats.

## 2. Existing mapping and current evidence boundaries

### BP06 — PERS-001–030

The existing matrix has a row for each PERS scenario and records its owner evidence. The original BP06 spec still says whole-spec verification is open: the 30/30 PERS scenario catalogue is verified, but prose-scope coverage and cross-owner interfaces remain to be reconciled. Do not mark BP06 complete from the 30 scenario rows alone. BP03 person identity, BP07 career, BP08 deployment, BP33 attendance/HR and BP42 permissions remain external authoritative owners.

### BP07 — CAREER-001–044

The existing matrix maps all 44 scenarios to named evidence and records a scenario-level disposition. The source itself explicitly warns that the 44 numbered scenarios are not a completion percentage or 44 independently enumerated formal criteria. Career episodes/events and effective-dated rank/position changes are BP07-owned; BP05 owns institutional rank/position catalogues and BP06 owns the personnel dossier/person link.

### BP08 — UNIT-001–040

The existing matrix maps all 40 scenarios to current evidence. The spec records the integrated disposable PostgreSQL acceptance run as successful with 113 successful steps, two conditional skips and zero failures. This is not a production migration or production runtime proof. BP08 owns establishment, unit membership, roster content and deployment; BP33 owns attendance/leave, BP37 time/scheduling, BP09 resource readiness.

### BP09 — RES-001–058

The original specification contains 58 acceptance scenarios, but no active dedicated scenario-to-evidence matrix was found in the current tree. The historical file `docs/implementation/BP09-consolidated-reconciliation-2026-12-01.md` is explicitly superseded: it refers to a former crime-generation BP09 and must not be used for current Police Resources BP09.

Current implementation evidence does exist:
- `runtime/bp09_resource_service.py` reads canonical `sw_police.unit_resource_readiness`, `unit_resource_requirement`, `resource_model`, `resource_allocation` and `resource_asset`.
- `tests/pkg001/test_bp09_resource_service.py` contains eight focused read/authorization tests.
- `tests/pkg001/bp09_resource_lifecycle_acceptance.sql` exercises resource categories, asset custody, inspections, defects, work orders, calibration, vehicles/readiness, stock/lot/event, facility use, recalls, digital entitlements, reservations, receipts, stock requests, stocktake, external loans, diversion and substitute approval.
- `tests/pkg001/bp09_asset_reservation_acceptance.sql` tests the reservation lifecycle.
- `tests/pkg001/test_bp09_lifecycle_chain_contract.py` contains 15 SQL dependency/chain contract tests.
- `tests/pkg001/test_bp09_stock_substitute_sql_contract.py` contains four substitute approval contract tests.

These files establish substantial implementation/test coverage but do not currently provide a verified row-by-row RES-001–058 mapping. That mapping is the next bounded task. Do not infer that all 58 are passed because a broad lifecycle SQL fixture exists.

### BP10 — PAT-001–090

The active PAT traceability register has one row for each scenario, including owner BP, expected outcome, candidate test paths and disposition. It separates BP10-owned patrol execution from upstream/downstream interfaces. The register is a reconciliation artifact, not a substitute for each test's current execution result.

### BP11 — COM-001–120

The COM traceability register contains all 120 scenarios, named runtime modules, owner boundaries, SQL/test paths and dispositions. Its source records 118 PASS and two intentionally not applicable/safely disabled. The COM-039 concurrency stress harness was skipped because the disposable fixture had no canonical eligible staffed unit; this is not a concurrency pass. The BP11 spec separately notes that whole-blueprint semantic reconciliation is distinct from playable-scope implementation closeout.

## 3. Runtime SQL evidence already located for BP09

The current resource adapter references `sw_police` objects. The broad resource lifecycle acceptance SQL contains 63 unique qualified resource object references in the same schema. This confirms BP09 physical compatibility currently shares the `sw_police` namespace, while BP09 remains the logical owner of resource records. Do not create a second `sw_resource` store or move the existing objects without an explicit compatibility design.

The resource service is a read/authorization adapter. The SQL lifecycle acceptance is broader than the service's five read references; both sides must be reconciled at the object/column/function level before Architecture v2 DDL is specified.

## 4. Exact next actions

1. Build the missing RES-001–058 row-by-row traceability matrix using the original BP09 scenario wording, current runtime/test paths and only evidence that directly exercises the requirement.
2. For every RES row, distinguish: direct pass evidence, indirect/interface evidence, not exercised, not applicable, and blocked. A broad SQL file may support multiple rows only when the assertion actually verifies them.
3. Confirm BP06–BP08/PAT/COM matrices are still on current `main` and preserve their status semantics; do not re-run tests solely to recreate historical proof.
4. Resolve stale `db/proposals/` references in historical evidence matrices against the current repository tree. These files are not present as active migration inputs and must not be restored.
5. Once RES is reconciled, build the cross-BP06–BP11 criterion/scenario → runtime SQL object → logical BP owner → persistence class → test/evidence crosswalk.

No production Neon write, migration, data import, Vercel build/deployment or Render operation was performed.


## 5. BP09 matrix follow-up

A candidate row-level mapping for all 58 RES IDs is now available in [SALTWATER-BP09-RES-001-058-CANDIDATE-DATABASE-TRACEABILITY-V1.md](SALTWATER-BP09-RES-001-058-CANDIDATE-DATABASE-TRACEABILITY-V1.md). It deliberately leaves every row's assertion-level evidence disposition open until exact test assertions and current run evidence are checked.

**This does not reopen BP09's accepted blueprint completion status.** The active dashboard and BP09 §23G record BP09 as COMPLETE at its approved resource-lifecycle implementation and disposable-verification boundary. The new matrix closes a separate database-design traceability gap; it does not retroactively impose 58 separately executed tests or change the BP09 completion denominator.


## 6. BP09 assertion-level follow-up

The candidate RES mapping now includes an assertion-level evidence assessment in [SALTWATER-BP09-RES-001-058-CANDIDATE-DATABASE-TRACEABILITY-V1.md](SALTWATER-BP09-RES-001-058-CANDIDATE-DATABASE-TRACEABILITY-V1.md). Current run 48163029238 directly verifies resource inventory/readiness, BP08 readiness degradation and the BP09 schema-object gate. The reservation SQL has detailed behavioural assertions and a dedicated workflow, but a completed run ID was not independently established in this audit. Substitute approval and lifecycle-chain tests are source-contract checks, not behavioural database runs. No blanket RES-001–058 pass claim is made.
