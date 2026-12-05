# Saltwater implementation-first delivery strategy

**Date:** 2026-12-05  
**Branch:** `main` only  
**Scope:** BP01–BP44  
**Status:** Adopted strategy; implementation phase precedes blueprint acceptance testing.

## Decision

Complete implementation across all blueprints before beginning the full blueprint-by-blueprint acceptance-testing campaign. Do not interrupt implementation to run full acceptance suites after every small change.

This changes the delivery order, not the quality standard: acceptance requirements, canonical IDs and test evidence remain preserved. Nothing is marked passed until it has actually been tested.

## Delivery phases

### Phase 1 — Implement all blueprints

1. Work through the remaining blueprint implementation in dependency order.
2. Complete required schemas, migrations/proposals, controlled writers, readers, workflows, NPC behaviours, interfaces and documentation.
3. Resolve shared contracts and cross-blueprint dependencies as they arise. Reuse existing interfaces instead of creating duplicate systems.
4. Keep a concise implementation ledger for every blueprint: implemented components, dependencies, outstanding items, relevant files/commits and known blockers.
5. Do not create invented NPC appointments, assignments, staffing or operational records merely to make a blueprint appear complete.
6. Keep all development on `main`. Do not apply production Neon migrations, seeds or imports during this implementation phase without the separately required size disclosure and explicit approval.

### Phase 2 — Blueprint-by-blueprint acceptance testing

After the implementation phase is declared complete:

1. Test each blueprint against its existing canonical acceptance requirements.
2. Run the blueprint's focused tests and record pass, fail, blocked, not implemented or not applicable for each requirement.
3. Fix failures before closing that blueprint's acceptance record.
4. Preserve independent tests for distinct outcomes, boundaries, denial paths, concurrency, replay/idempotency, temporal behaviour, persistence and cross-domain effects.
5. Do not delete or renumber canonical acceptance IDs. Consolidate repeated setup and only retire a test when an equivalent passing replacement is evidenced.

### Phase 3 — Cross-blueprint and full-system verification

1. Run the ordered disposable PostgreSQL migration/integration suite.
2. Test connected blueprint journeys and shared contracts.
3. Run security, concurrency, recovery, scale, storage and full regression checks.
4. Resolve failures and repeat the affected tests.
5. Produce a final evidence-based completion report. No blueprint or system is declared complete solely from code presence or documentation.

## Testing during Phase 1

- Keep the existing fast-feedback workflow as a lightweight compile/build and smoke-safety check where practical. It is not the blueprint acceptance campaign and must not be used to claim blueprint completion.
- Avoid repeatedly running long acceptance, disposable-database or full-regression suites after every implementation increment.
- Run a narrow diagnostic check only when needed to validate a risky change, resolve a concrete implementation blocker or prevent a known breakage.
- The desired fast-feedback target remains under one minute where practical; it is a measured target, not a promise for database or full-system tests.
- Record any check actually run and its result. Never describe an unrun test as passed.

## Protected requirements and evidence

- Preserve BP01–BP04 completed acceptance evidence; do not reopen, weaken, delete or relabel it as part of this strategy.
- Preserve BP05 substantive architecture, authority, concurrency, temporal, lifecycle, security and cross-blueprint coverage.
- Preserve every canonical acceptance requirement and scenario ID across BP06–BP44.
- The 295-file Python/SQL asset inventory is an inventory of executable assets, not a count of unique acceptance scenarios or proof of completion. Its filename-based blueprint mapping remains provisional until semantic reconciliation.
- Reuse shared deterministic fixtures where beneficial, but combine setup rather than distinct domain assertions.
- The BP07 post concurrency/transfer/rank/readiness checks remain distinct parts of a coordinated dependency journey, not duplicates.
- The five inspected BP06 SQL acceptance assets assert materially different outcomes and must not be collapsed into one opaque script.

## Implementation ledger format

For each blueprint, record only:
- Implementation status: not started / in progress / implemented / blocked.
- Implemented components and authoritative file/commit references.
- Required upstream/downstream dependencies.
- Outstanding implementation items and blockers.
- Acceptance status: deferred until Phase 2 (unless already historically verified and protected).

## Completion rules

- Phase 1 ends only when every in-scope blueprint has been reviewed and its implementation ledger is reconciled; unresolved items remain explicitly blocked or outstanding.
- Phase 2 tests each blueprint against its canonical acceptance requirements and records actual evidence.
- Phase 3 verifies migrations, cross-blueprint behaviour and the whole system.
- No production Neon write occurs without the required upload/import size in MB and explicit user approval.
- No test is deleted, weakened or counted as passed merely to make the process faster.
