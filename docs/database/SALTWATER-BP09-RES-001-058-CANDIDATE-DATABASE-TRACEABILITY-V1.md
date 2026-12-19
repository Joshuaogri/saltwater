# BP09 RES-001–RES-058 Candidate Database Traceability Matrix

**Version:** 0.1 — candidate owner mapping, 2026-12-19  
**Status:** ALL 58 SOURCE ROWS MAPPED TO CANDIDATE RECORD FAMILIES; ASSERTION-LEVEL EVIDENCE REVIEW OPEN  
**Authority:** Active `docs/blueprint/divisions/BP-09-POLICE-RESOURCES.md`, section 20. This is the current Police Resources BP09, not the superseded historical crime-generation BP09.

## 1. Status semantics

This matrix maps each original RES scenario to the likely existing logical record family and current test source. **Candidate mapping is not a pass.** A broad acceptance SQL file or an object name does not prove a scenario's exact expected result. Every row remains `ASSERTION REVIEW OPEN` until a specific assertion is identified and its current execution evidence is verified.

The current resource SQL objects are physically in `sw_police`, while BP09 is their logical owner. Do not create a second resource schema or duplicate BP09 tables.

## 2. Scenario-to-record mapping

| ID | Original scenario (short label) | Candidate BP09 record family / owner | Candidate evidence source | Disposition |
|---|---|---|---|---|
| RES-001 | Register catalogue model | Versioned `resource_model` / operating policy | `bp09_resource_lifecycle_acceptance.sql`; lifecycle-chain contract | Assertion review open |
| RES-002 | Register serialized asset | `resource_asset`, `resource_asset_identity` | Resource lifecycle acceptance | Assertion review open |
| RES-003 | Duplicate serial | Unique asset identity/serial constraint | Resource lifecycle acceptance | Assertion review open |
| RES-004 | Receive correct purchase quantity | Asset/stock receipt and procurement reference | Resource lifecycle acceptance | Assertion review open |
| RES-005 | Damaged/substituted receipt | Receipt discrepancy, inspection and quarantine state | Resource lifecycle acceptance | Assertion review open |
| RES-006 | Accept item | Asset/stock identity, custodian and location | Resource lifecycle acceptance | Assertion review open |
| RES-007 | Move asset | Asset custody and append-only custody event | Resource lifecycle acceptance | Assertion review open |
| RES-008 | Conflicting location | Custody current-state uniqueness and reconciliation | Resource lifecycle acceptance | Assertion review open |
| RES-009 | Allocate asset to unit | `resource_allocation`, unit readiness projection | `test_bp09_resource_service.py`; resource lifecycle acceptance | Assertion review open |
| RES-010 | Reserve asset | `resource_asset_reservation`, reservation event/status | `bp09_asset_reservation_acceptance.sql` | Assertion review open |
| RES-011 | Duplicate issue event | Issue/custody event idempotency key | Resource lifecycle acceptance; reservation acceptance | Assertion review open |
| RES-012 | Restricted item to unauthorised user | BP09 issue/custody record plus BP42 grant/denial audit | Resource lifecycle acceptance; BP42 owner tests | Cross-owner assertion review open |
| RES-013 | Return damaged item | Asset defect, inspection, quarantine and follow-up work order | Resource lifecycle acceptance | Assertion review open |
| RES-014 | Transfer custody | Custody event with releasing/receiving acknowledgement | Resource lifecycle acceptance | Assertion review open |
| RES-015 | Inventory count variance | `stocktake_count`, stock event and variance record | Resource lifecycle acceptance | Assertion review open |
| RES-016 | Consume beyond stock | `stock_item`, `stock_lot`, `stock_event`, inventory status | Resource lifecycle acceptance | Assertion review open |
| RES-017 | Expired lot | `stock_lot` validity and quarantine/status projection | Resource lifecycle acceptance | Assertion review open |
| RES-018 | Pending purchase order | Receipt/commitment link; on-hand stock projection excludes pending | Resource lifecycle acceptance | Assertion review open |
| RES-019 | Partial fulfilment | Receipt quantity and outstanding commitment | Resource lifecycle acceptance | Assertion review open |
| RES-020 | Vehicle lacks current inspection | Vehicle profile, inspection and dispatch readiness | Resource lifecycle acceptance; BP08/BP11 vehicle-readiness integration | Assertion review open |
| RES-021 | Safety-critical vehicle defect | Defect and vehicle dispatch-readiness projection | Resource lifecycle acceptance; BP08/BP11 readiness tests | Assertion review open |
| RES-022 | Vehicle lacks eligible crew | BP09 vehicle readiness consumes BP06/BP08/BP32 eligibility | BP08/BP09 resource readiness degradation acceptance | Cross-owner assertion review open |
| RES-023 | Vehicle task incompatibility | Vehicle profile/task compatibility and reservation guard | Resource lifecycle acceptance; BP11 vehicle gate | Assertion review open |
| RES-024 | Insufficient fuel/charge | Vehicle operational state and configured readiness threshold | Resource lifecycle acceptance | Assertion review open |
| RES-025 | Maintenance without acceptance | Work order lifecycle and asset availability | Resource lifecycle acceptance | Assertion review open |
| RES-026 | Expired calibration | Calibration requirement, asset calibration and current status | Resource lifecycle acceptance | Assertion review open |
| RES-027 | Out-of-tolerance calibration | Calibration result, impact interval and notification reference | Resource lifecycle acceptance | Assertion review open |
| RES-028 | Lost device | Asset custody/exception and BP42 access revocation reference | Resource lifecycle acceptance; BP42 security tests | Cross-owner assertion review open |
| RES-029 | Compromised device | Asset quarantine and security incident/log-preservation references | Resource lifecycle acceptance; security incident tests | Cross-owner assertion review open |
| RES-030 | Software entitlement expires | Digital resource catalogue, entitlement/event/status | Resource lifecycle acceptance | Assertion review open |
| RES-031 | Facility closes | Facility use/event/readiness and continuity task reference | Resource lifecycle acceptance | Assertion review open |
| RES-032 | External-owned facility used by police | Facility use agreement/reference; BP04 owns facility | Resource lifecycle acceptance; BP04 interface | Cross-owner assertion review open |
| RES-033 | Asset recall | Recall, recall target, scope snapshot and closure | Resource lifecycle acceptance | Assertion review open |
| RES-034 | Asset disposal | Asset lifecycle disposition, approval and sanitisation record | Resource lifecycle acceptance | Assertion review open |
| RES-035 | Evidence offered as inventory | BP23 evidence/property custody release before BP09 intake | Resource lifecycle acceptance; BP23 owner boundary | Cross-owner assertion review open |
| RES-036 | Unit disbands | Resource allocation release/reassignment and custody history | Resource lifecycle acceptance | Assertion review open |
| RES-037 | Employee separates with issued asset | BP06 service separation reference plus BP09 custody/recovery | Resource lifecycle acceptance; BP06 owner tests | Cross-owner assertion review open |
| RES-038 | Simulation time paused | BP37 authoritative tick; no reservation/maintenance expiry advances | `test_bp09_lifecycle_chain_contract.py`; BP37 pause tests | Cross-owner assertion review open |
| RES-039 | Stale readiness inputs | Unit/vehicle readiness projection reports stale/unknown | Resource service and readiness degradation acceptance | Assertion review open |
| RES-040 | Duplicate stock receipt | Stock receipt identity and idempotent receipt event | Resource lifecycle acceptance | Assertion review open |
| RES-041 | Out-of-order movement | Custody event ordering and deterministic projection rebuild | Resource lifecycle acceptance | Assertion review open |
| RES-042 | Request exceeds stock | Stock request, line, commitment, event and status | Resource lifecycle acceptance | Assertion review open |
| RES-043 | Substitute resource | Substitute approval/history with unit-of-measure and quantity checks | `test_bp09_stock_substitute_sql_contract.py` | Assertion review open |
| RES-044 | Emergency diversion | Unit diversion/event/status and BP30 authoriser reference | Resource lifecycle acceptance | Assertion review open |
| RES-045 | External loan overdue | External loan/event/status, escalation and return assessment | Resource lifecycle acceptance | Assertion review open |
| RES-046 | Model specification update | Versioned resource model and effective operating policy | Resource lifecycle acceptance | Assertion review open |
| RES-047 | Asset assigned to unqualified user | BP32 qualification reference plus BP09 assignment/use guard | Resource lifecycle acceptance; BP32 owner tests | Cross-owner assertion review open |
| RES-048 | Qualified but unauthorised user | BP42 permission decision plus BP09 issue/use guard | Resource lifecycle acceptance; BP42 owner tests | Cross-owner assertion review open |
| RES-049 | Resource shared across units | Custody, reservation, allocation and conflict chronology | Resource lifecycle/reservation acceptance | Assertion review open |
| RES-050 | Rebuild projections | Canonical resource events and deterministic inventory/readiness projections | Resource lifecycle acceptance | Assertion review open |
| RES-051 | Resource record without permission | BP42 field/table authorization and append-only audit | `test_bp09_resource_service.py`; BP42 tests | Cross-owner assertion review open |
| RES-052 | Written-off asset recovered | Asset disposition history; no automatic reactivation | Resource lifecycle acceptance | Assertion review open |
| RES-053 | Cancel work order after consumption | Work order events plus immutable stock-consumption events | Resource lifecycle acceptance | Assertion review open |
| RES-054 | Resource request denied | Request event/status, reason and resubmission history | Resource lifecycle acceptance | Assertion review open |
| RES-055 | Critical facility utility failure | BP04 facility/service condition consumed by BP09 facility readiness | Resource lifecycle acceptance; BP04 interface | Cross-owner assertion review open |
| RES-056 | Historical incident references disposed asset | Typed BP12 incident/source reference to BP09 asset identity | Resource lifecycle acceptance; BP12 typed-source contract | Cross-owner assertion review open |
| RES-057 | Resource process exceeds population cap | BP03 canonical population ceiling; BP09 must not create person identities | BP03 population-cap acceptance; BP09 lifecycle tests | Cross-owner assertion review open |
| RES-058 | Resource process while paused | BP37 authoritative tick/pause boundary | `test_bp09_lifecycle_chain_contract.py`; BP37 pause tests | Cross-owner assertion review open |

## 3. Current source/evidence inventory

- Runtime reader: `runtime/bp09_resource_service.py`, reading `sw_police.unit_resource_readiness`, `unit_resource_requirement`, `resource_model`, `resource_allocation`, `resource_asset`.
- Focused resource reader tests: eight functions in `tests/pkg001/test_bp09_resource_service.py`.
- Lifecycle-chain contract tests: 15 functions in `tests/pkg001/test_bp09_lifecycle_chain_contract.py`.
- Substitute SQL contract tests: four functions in `tests/pkg001/test_bp09_stock_substitute_sql_contract.py`.
- Broad lifecycle SQL acceptance: `tests/pkg001/bp09_resource_lifecycle_acceptance.sql`, with 63 unique qualified `sw_police` resource-object references.
- Reservation SQL acceptance: `tests/pkg001/bp09_asset_reservation_acceptance.sql`.
- Additional cross-owner evidence candidate: `tests/pkg001/bp08_bp09_resource_readiness_degradation_acceptance.sql`.

The above file/function counts describe source contents only. They are not a claim that each test ran in the current commit or that each RES row passed.

## 4. Required evidence reconciliation before status changes

For every RES row:
1. Identify the exact SQL assertion or Python test assertion that verifies the required result.
2. Verify the test is included in an existing disposable workflow and inspect its latest completed result/log, not merely file presence.
3. Record the exact commit, run ID, step/test name and outcome.
4. If a row is covered only indirectly, mark it PARTIAL/INTERFACE rather than PASS.
5. If a scenario is not implemented, keep it BLOCKED/NOT EVIDENCED; do not infer a new feature.
6. Preserve cross-owner authority: BP03 person cap, BP04 facility, BP06 employment, BP23 evidence, BP30 authorisation, BP32 qualification, BP37 time and BP42 access.

No new runtime feature, DDL, migration or test was created by this candidate mapping. No production Neon write or import was performed.


## 5. Blueprint completion boundary

The project dashboard and active BP09 specification §23G record BP09 as **COMPLETE** at the accepted BP09-owned resource lifecycle implementation and disposable PostgreSQL verification boundary. This candidate database matrix is a supplemental Architecture v2 traceability exercise. It does not reopen BP09, change its approved completion status, or impose a new requirement to execute 58 separate tests. The open status here applies only to the new row-by-row database assertion mapping.


## 6. Assertion-level evidence review — 2026-12-19

The following is based on direct inspection of the active SQL/test sources and the recorded GitHub Actions run steps. It distinguishes executable behavioural assertions from schema-presence checks and source-contract tests.

### 6.1 Verified current run evidence

**Integrated disposable PostgreSQL run 48163029238** completed successfully. Its job step list explicitly includes:
- `Verify BP09 resource inventory and dispatch readiness` — success.
- `Verify BP08 dispatch readiness degrades when required BP09 resources become unserviceable` — success.
- `Verify BP09 consolidated resource lifecycle schema` — success.

The run's consolidated lifecycle SQL is explicitly a schema-object gate. It verifies presence of 63 named objects and 49 named functions, typed event-subject column/index, at least 20 active resource categories, model-category FK, vehicle readiness output column and the data-disposal trigger. It does **not** invoke all 49 functions or test every RES scenario.

**Disposable PostgreSQL run 47589673737** also completed successfully and its job step list includes BP09 resource inventory/readiness and consolidated lifecycle schema acceptance. It is an older proof and is not substituted for the later integrated run.

**Fast-feedback run 47589673755** completed successfully, including the `fast-police-resources` job. Its steps show a focused database-free regression group; this is source-level regression evidence, not SQL behavioural execution.

### 6.2 Direct assertions and scenario links

| RES IDs | Actual assertion/source | Evidence classification |
|---|---|---|
| RES-002, RES-006, RES-009 | `resource_readiness_acceptance.sql`: baseline contains 527 registered assets, 500 allocations, 27 available assets; allocation/lifecycle states reconcile; no serialized asset has multiple active allocations; 39 requirements and seven ready unit projections reconcile | Baseline inventory/readiness assertions; partial scenario coverage, not full registration/receipt/allocation lifecycle |
| RES-009, RES-020–RES-024 (interface only) | Run 48163029238: BP09 resource inventory/readiness and BP08 resource degradation steps passed; `bp08_bp09_resource_readiness_degradation_acceptance.sql` proves making an allocated required resource unserviceable degrades BP09 and BP08 readiness | Direct resource-readiness integration proof; does not individually prove vehicle inspection, crew eligibility, task compatibility or fuel/charge scenarios |
| RES-010 | `bp09_asset_reservation_acceptance.sql`: reserve, idempotent replay, overlap rejection, active-reservation location guard, release, release replay, rollback after release, reservation rollback after writer failure, fulfilment projection, expiry rejection and append-only history | Direct disposable SQL behavioural assertions exist. The dedicated workflow is configured in `.github/workflows/bp09-asset-reservation-disposable.yml`; a completed run ID/current execution was not located in the inspected evidence, so execution is **not independently verified here** |
| RES-043 | `test_bp09_stock_substitute_sql_contract.py`: matching UOM, protected original item/quantities, authorised append-only approval and replay ordering | Source-contract assertions only; no current behavioural SQL run evidence inspected |
| RES-001–058 (selected architecture controls) | `test_bp09_lifecycle_chain_contract.py`: 15 source-contract tests for migration ordering, one-time chain inclusion, event subject typing, vehicle integration, trusted tick, category catalogue, closure controls and readiness workflow wiring | Source-contract assertions; these tests inspect source/workflow text and are not database behaviour tests |

### 6.3 Current evidence classification

- **Run-verified:** BP09 baseline inventory/readiness, BP08 readiness degradation from BP09 resource serviceability, consolidated lifecycle schema-object gate.
- **Behavioural test source exists, run not independently evidenced in this audit:** reservation lifecycle (RES-010).
- **Source-contract only in inspected evidence:** substitute approval (RES-043) and lifecycle-chain/order/guard contracts.
- **Not individually proven by these broad gates:** the remaining scenario-specific exception, security, custody, stock, calibration, vehicle, facility, recall, loan, disposal, population-cap and pause behaviours.

No 58-row PASS count is claimed. BP09 remains COMPLETE at its already accepted §23G implementation boundary. This supplemental audit does not reopen or alter that completion decision.



### 6.4 Job-log confirmation

The raw log for job `147820379382` (run `48163029238`) was inspected. It shows:
- `resource_readiness_acceptance.sql` returned the explicit success row at 2026-12-08 21:15:49 UTC.
- `bp08_bp09_resource_readiness_degradation_acceptance.sql` completed `BEGIN / DO / ROLLBACK` and returned its explicit success row at 21:15:49 UTC.
- `bp09_resource_lifecycle_acceptance.sql` emitted `NOTICE: BP09 consolidated lifecycle schema acceptance passed` at 21:15:49 UTC.

This confirms those three assertions actually executed successfully against the run's disposable PostgreSQL service; the job summary alone was not used as the evidence.
