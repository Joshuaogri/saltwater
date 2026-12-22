# Test rationalisation and coverage-preservation register

**Date:** 2026-12-01  
**Canonical scope:** BP01–BP44  
**Branch:** `main` only  
**Status:** Audit baseline established; semantic deduplication is being performed before any test is retired.

## User direction and scope

The user approved reducing redundant tests across the restored 44-division blueprint and clarified the current completion position:

- **BP01–BP04:** already completed. Their acceptance evidence and coverage are frozen; this rationalisation must not reopen, weaken, delete or relabel their completed tests.
- **BP05:** substantially complete. Preserve its architecture, authority, concurrency, temporal, lifecycle, security and cross-blueprint acceptance depth. Only exact duplicates may be consolidated, and no BP05 test is retired without an explicit equivalent replacement and evidence link.
- **BP06–BP44:** primary rationalisation scope. Preserve every unique division requirement and acceptance outcome while removing genuinely duplicated test execution and repeated fixtures.

The former BP01–BP15 consolidated 33-test suite remains historical evidence only. It is not the basis for reducing the original BP01–BP44 acceptance catalogues.

## Reduction principle

Reduce duplicate **test implementations and repeated executions**, not blueprint coverage. An acceptance scenario may be retired only where a replacement test proves the same behaviour, boundary, failure mode, persistence effect, security property and relevant cross-domain consequences.

The following are not valid reasons to remove a test:
- the owning division is not yet implemented;
- a test currently fails or is difficult to run;
- a similar test exists in another division but does not assert the same domain outcome;
- the scenario is a negative, boundary, concurrency, replay, temporal, recovery, security or scale case;
- the scenario is only documented and has not yet been implemented.

## Rationalisation rules

1. **Freeze BP01–BP04.** Keep their completed evidence and acceptance status unchanged.
2. **Protect BP05.** Treat BP05's substantial architecture suite as protected; merge only proven duplicate checks.
3. **Keep canonical acceptance IDs.** Do not delete or renumber source IDs. Retired test implementations must map to a surviving replacement test ID and remain discoverable in the ledger.
4. **Group shared invariants.** Where multiple divisions test the same cross-domain invariant, use one shared integration fixture/test with explicit assertions for every owning division. Keep domain-specific tests where outcomes differ.
5. **Parameterise true variants.** Convert repeated setup/teardown or same assertion logic into table-driven cases without dropping any scenario vector.
6. **Consolidate fixtures and workflow duplication.** Prefer shared fixtures and a small number of purposeful workflow entry points over repeated setup pipelines. Preserve independent security, migration, recovery and production-safety gates.
7. **Keep risk-based separation.** Never combine tests if doing so obscures a failure, weakens isolation, makes a destructive test unsafe, or prevents clear ownership of a failed assertion.
8. **Retain traceability.** Every canonical requirement and acceptance ID must point to one or more active tests or be explicitly marked not implemented/not run. A shared test can satisfy multiple IDs only when its assertions demonstrate each one.
9. **Do not change production data.** This is a repository test-structure exercise; it does not authorise Neon migrations, seeds or writes.
10. **Validate the reduction.** Before retiring any test, compare before/after requirement coverage, run the affected suite, and record the exact replacement and run evidence.

## Initial evidence and known baseline

The restored completion dashboard currently has explicit criterion denominators for five divisions (232 criteria total): BP02 37/37 and BP04 48/48 are recorded complete; BP05 is 38/49 passed, 3 partial and 8 unverified/blocked; BP01 and BP03 still require criterion-by-criterion evidence reconciliation. This register does not change those statuses.

The original division specifications contain distinct acceptance catalogues. Examples:
- BP06: 30 PERS scenarios.
- BP07: 44 CAREER scenarios.
- BP08: 40 UNIT scenarios.
- BP10: 90 PAT scenarios.
- BP11: 120 COM scenarios.
- BP12: 100 IM scenarios.
- BP13: 100 CA scenarios.
- BP14: 140 CG scenarios.
- BP15: 119 CM scenarios plus 114 event-contract items, which must first be classified correctly.
- Later divisions contain further catalogues, including many 100+ scenario suites.

These catalogue counts are scenario inventories, not counts of implemented automated test functions. They must not be added to Python test counts or SQL acceptance files as though they were the same measure.

## First candidate areas for semantic overlap review

These are candidates for comparison, not approved deletions:

- Population/person-cap invariants repeated by personnel, career and deployment domains (for example PERS-021/PERS-022/PERS-028 and CAREER-035). A shared cross-domain test may replace repeated fixture setup only if it still asserts each domain's distinct result.
- Effective-time and paused-clock invariants repeated across career, personnel, unit deployment, scheduling and temporal services. Shared temporal fixtures may be appropriate; distinct lifecycle outcomes must remain independently asserted.
- Rebuild/replay/idempotency invariants repeated across domain event writers and projections. Shared contract helpers may reduce duplicated code, but each writer still needs its own domain contract test.
- Access-denial/audit and redaction checks repeated across confidential personnel, case, evidence, records and interface domains. Shared security harnesses may be used, while each protected resource's policy assertion remains explicit.
- Concurrency and unique-resource reservation patterns repeated across appointments, posts, vehicles, custody and evidence. Reusable race-test harnesses are candidates; each domain's actual uniqueness constraint and conflict outcome remains tested.

## Required ledger fields before any retirement

| Field | Required content |
|---|---|
| Canonical requirement IDs | Every BP requirement/criterion affected |
| Original acceptance IDs | All existing scenario IDs |
| Original test assets | Test files, SQL fixtures, workflow names |
| Duplicate rationale | Exact equivalent assertion and why it is redundant |
| Replacement test | Surviving test ID and source path |
| Preserved dimensions | Positive, negative, boundary, race, replay, temporal, security, recovery, scale |
| Evidence | Passing run URL/SHA and date |
| Status | Candidate, mapped, validated, retired, or retained |

## Completion gate

The rationalisation is complete only when:
- BP01–BP04 evidence remains unchanged;
- BP05 retains its substantial acceptance coverage;
- every original BP01–BP44 acceptance ID is mapped to an active test or transparently marked not implemented/not run;
- every retired test has a validated replacement;
- duplicated setup and workflow work is reduced without reducing unique assertions;
- the test register, division dashboard, crosswalk and README agree; and
- affected automated suites pass on `main`.

**No tests are retired by this baseline document.** The next work item is the evidence-backed cross-division duplicate map, beginning with BP06–BP14 and then extending through BP44.
