# Saltwater test-suite consolidation plan

**Date:** 2026-12-05  
**Branch:** `main` only  
**Scope:** BP01–BP44  
**Status:** Approved consolidation approach; implementation proceeds incrementally with coverage preservation.

## Objective

Reduce repeated test code, fixture construction, workflow overhead and routine test time while preserving every unique blueprint acceptance requirement. The routine fast-feedback target is under one minute where practical. This is a target to measure, not a guaranteed runtime for database, recovery, scale or full regression suites.

## Repository baseline inspected

- 82 GitHub Actions workflow files are present. They include build, geography, property, storage, review, release and database workflows; they must not all be counted as test suites or deleted as duplicates.
- `.github/workflows/saltwater-fast-feedback.yml` already runs compilation plus four parallel database-free test groups: crime/hidden truth, naming, personnel/security and runtime orchestration.
- `.github/workflows/python-regression.yml` is a scheduled/manual broader regression suite.
- `.github/workflows/pkg001-disposable-postgres.yml` is a scheduled/manual disposable PostgreSQL integration gate with a long migration and acceptance chain. It is intentionally not a routine push gate.
- The repository contains many separately named SQL acceptance assets under `tests/pkg001`. Their file count is not equivalent to canonical blueprint acceptance-scenario count.
- Existing cross-division reviews dated 2026-12-01 cover BP06–BP14 and BP15–BP44. They found shared-contract opportunities but did not establish safe deletion of complete acceptance tests.

## Protected scope

1. BP01–BP04 completed acceptance evidence is frozen and must not be reopened, weakened, deleted or relabelled by this exercise.
2. BP05 retains its substantial architecture, authority, concurrency, temporal, lifecycle, security and cross-blueprint coverage. Only proven exact duplicates may be consolidated with explicit replacement evidence.
3. BP06–BP44 are rationalised incrementally, but no acceptance requirement or canonical scenario ID is deleted or renumbered.
4. Production Neon is out of scope. No production migration, seed, import, upload or write is authorised by this plan.

## Reduced execution model

| Lane | Purpose | Trigger |
|---|---|---|
| Fast feedback | Compile plus small, high-value, database-free regression groups | Every push to main |
| Focused blueprint acceptance | Only the affected blueprint's unique domain assertions and required shared contracts | After related implementation changes |
| Disposable PostgreSQL integration | Ordered migration chain, SQL acceptance, constraints and cross-domain persistence | Scheduled or after related database changes |
| Full regression and release assurance | Broad regression, security, concurrency, recovery, scale, storage and release checks | Scheduled or before a release |

Do not make the fast lane pass by silently skipping changed-domain checks. A changed database contract must trigger the focused disposable integration lane even if it is not part of the under-one-minute fast lane.

## Consolidation rules

- Reuse deterministic fixture builders for identity/population, simulation clock, actor/session/permission, event idempotency, provenance and disposable database setup.
- Parameterise true variants only when all scenario-specific assertions remain explicit and independently diagnosable.
- Combine repeated setup, not distinct domain outcomes.
- Keep negative, boundary, race/concurrency, replay/idempotency, temporal/pause, security, migration, recovery and scale checks where they verify unique failure modes.
- Keep test entry points independently runnable where they are needed for diagnosis.
- Preserve stable acceptance IDs. Every canonical requirement must map to active executable evidence or be transparently marked not implemented, not run, blocked or not applicable.
- Retire an implementation test only after a passing replacement demonstrates equivalent behaviour, boundary, failure mode, side effects, security property, persistence effect and cross-domain consequences.
- Never treat a commit, static inspection, test definition or skipped job as a runtime pass.

## Implementation sequence

1. Establish this lane model and keep the existing fast workflow as the push gate.
2. Build an executable manifest linking each test asset to its blueprint, canonical acceptance IDs, lane, dependencies and evidence status.
3. Compare repeated fixtures and helpers; extract shared builders only where the affected runner can load them deterministically.
4. Consolidate exact duplicate workflow setup and repeated execution without merging unrelated build/release operations.
5. Migrate one proven overlap group at a time; retain old-to-new test mapping and before/after evidence.
6. Measure fast-lane duration and each integration lane independently. Optimise the slowest avoidable setup first.
7. Reconcile BP43 coverage records and the blueprint dashboards only from actual test evidence.

## First safe targets

- Shared deterministic fixtures for repeated person/population setup in BP06 and adjacent domain tests, while keeping their different recruitment, qualification, leave, rank and service assertions separate.
- Shared paused-clock fixture across career, deployment, resource, patrol and event domains, while retaining each domain's own frozen-state assertions.
- Shared actor/session/permission setup and audit-verification helpers, while retaining resource-specific denial and redaction assertions.
- Shared event replay/idempotency helpers, while retaining each writer's own side-effect and same-key/different-payload conflict assertions.

The BP07 post concurrency/transfer/rank/readiness tests are a coordinated dependency journey, not disposable duplicates. The five inspected BP06 SQL acceptance assets also assert materially different outcomes and must not be collapsed into one opaque script.

## Completion criteria

- All canonical acceptance IDs remain traceable.
- Every retired implementation test has an evidence-backed replacement.
- BP01–BP04 evidence and BP05 protected coverage remain intact.
- Shared setup and repeated workflow overhead measurably decrease.
- The fast lane is measured against the under-one-minute target; slower integration and release gates remain separate.
- Changed-domain focused tests and the required disposable integration suite pass.
- No production Neon write occurs without the separately required size disclosure and explicit approval.
