# Cross-division test overlap audit — BP15–BP44

**Date:** 2026-12-01  
**Branch:** `main`  
**Canonical scope:** original BP01–BP44  
**Purpose:** identify where duplicate test implementation can safely be reduced without reducing acceptance coverage.

## Scope and method

Reviewed the restored BP15–BP44 division specifications, their declared implementation/test status, the repository test/workflow inventory, and the existing implementation evidence references. This audit distinguishes:
- acceptance criteria written in a specification;
- executable test files and workflow jobs;
- a bounded implementation/test slice;
- division-wide test execution and verification.

These are not interchangeable. The presence of a long acceptance catalogue is not proof that those tests exist or have run. Likewise, a passing bounded slice is not division-wide completion.

## Findings by division group

| Divisions | Repository/specification finding | Rationalisation consequence |
|---|---|---|
| BP15–BP16 | Specifications explicitly report test execution NOT_STARTED. | No test suite exists to reduce at division level. Preserve all acceptance criteria; implementation and executable tests must be built first. |
| BP17–BP19 | Specifications explicitly say criteria are specified, not executed; BP-43 evidence is required before pass. | Do not count catalogue entries as automated tests. No acceptance IDs are retired. |
| BP20–BP21 | Specifications explicitly report implementation, test execution and verification NOT_STARTED. | No safe test deletion or consolidation target yet. |
| BP22–BP24 | Specifications explicitly report implementation, test execution and verification NOT_STARTED. | Preserve all criteria; future tests can use shared evidence/security/time fixtures without erasing domain assertions. |
| BP25–BP29 | Specifications report designed-draft/not-started status and describe acceptance criteria as specifications, not execution results. | No executable division suite to reduce at present. |
| BP30–BP34 | The division specifications report implementation/test/verification NOT_STARTED (with isolated references in BP30 to BP05 evidence, which do not establish BP30 implementation). | No division test retirement. BP05 evidence remains owned by BP05. |
| BP35 | Bounded BP35-01 event-intake/dispatch slice implemented and verified; the full division's 230 acceptance tests have not all been executed. | Preserve the bounded passing suite. Reuse common harnesses only after identifying exact duplicate assertions; do not shrink the full acceptance catalogue. |
| BP36 | Specification reports implementation, test execution and verification NOT_STARTED. | No executable suite to reduce. |
| BP37 | BP37-01 scheduling and BP37-02 calendar/timezone foundation have bounded tests; full 130-criterion division suite is not complete. | Keep the bounded Python/disposable PostgreSQL and temporal tests intact. Reusable clock fixtures are a future code-level optimisation, not a reason to remove pause, recurrence, timezone or effective-time assertions. |
| BP38 | Bounded SW-NAM-001 registry persistence/PostgreSQL adapter tests passed; overall BP38 remains incomplete. | Keep SQL/concurrency/restore evidence intact. Do not treat unrelated storage tests as duplicates merely because they share PostgreSQL setup. |
| BP39 | Bounded persistence/recovery workflow evidence exists; full BP39 is explicitly NOT_COMPLETE. | Preserve backup/restore and migration validation as separate gates. No broad consolidation justified. |
| BP40–BP41 | BP40 has a bounded interface implementation slice; BP41 remains NOT_STARTED. | Preserve the bounded interface evidence; no division-wide notification/report suite exists to reduce. |
| BP42 | Specification approved; actor/session/grant schema, runtime authorisation, PostgreSQL session verification and audit sink are partial; full 142-criterion suite not executed. | Security tests are protected. Shared principal/audit helpers may reduce setup, but resource-specific authorisation and denial assertions must remain. |
| BP43 | Bounded SW-NAM-001 QA/naming suite implemented and passed; wider QA programme incomplete. | Preserve evidence gates and independent release checks. Avoid consolidating distinct design, implementation, execution, verification and release gates. |
| BP44 | Bounded naming/versioning slice exists; wider change-control programme incomplete. | Keep migration isolation, approval, rollback and provenance checks distinct. No test retirement justified. |

## Cross-division shared harness candidates

These are future implementation-level reuse opportunities. They are not currently approved deletions.

1. **Canonical identity and population cap:** common BP03 fixtures can be reused by personnel, career, unit, resource, participant, offender and event-generation tests. Every consumer must still assert its own correct behaviour, including rejection/hold, canonical reuse, and no duplicate population count.
2. **Simulation clock and pause:** a single controllable clock fixture can drive career, deployment, asset reservation, patrol, case deadlines, interview scheduling, event queues and notifications. Each owner must retain assertions for its own state transitions and freeze semantics.
3. **Principal/session/permission harness:** common authenticated principals, grants and audit assertions can be shared. BP15–BP44 must still test their own confidential object types, scopes, redaction, export and denial behaviour.
4. **Event delivery/idempotency harness:** shared duplicate/replay/out-of-order delivery helpers can be used by writers. Domain-specific side effects and conflict outcomes remain separate.
5. **Provenance/audit envelope:** reusable event metadata and audit assertions can reduce repeated setup. Source identity, actor, authority, effective/recorded time, reason, correction and retention rules remain domain-specific.
6. **Recovery harness:** common disposable database setup and restore orchestration can be shared. BP38 schema/data validation, BP39 recovery objectives, and each domain's post-restore reconciliation remain separate.
7. **Player visibility/hidden-truth harness:** common player/NPC/privileged actor contexts and leak probes can be reused. Distinct output channels (text, interface, reports, exports, errors, logs and analytics) remain individually covered.

## What can safely be reduced now?

This review found no basis for deleting BP15–BP44 acceptance criteria. Most of these divisions have no division-wide executable suite yet. Existing bounded suites are deliberately narrow and their passing evidence is valuable; deleting or merging them now would reduce rather than improve assurance.

The safe reduction sequence is therefore:
- keep the original acceptance catalogues and stable IDs intact;
- reduce repeated fixture/setup code when a common helper can be shown equivalent;
- keep independent tests for each unique domain outcome;
- only merge test functions when the replacement retains the full assertion set and preserves diagnostic isolation;
- run before/after suites and retain run evidence;
- do not merge migration, backup/restore, security, concurrency or release-gate checks simply because they use similar infrastructure.

## Decision

**No BP15–BP44 test IDs retired. No acceptance coverage reduced.** The main opportunity is shared test infrastructure and reduced repeated setup, not deleting the large specification catalogues. Existing BP35/BP37/BP38/BP39/BP40/BP42/BP43/BP44 bounded evidence remains protected.

This audit supplements, and does not override, the BP06–BP14 overlap audit or the overarching test rationalisation register.
