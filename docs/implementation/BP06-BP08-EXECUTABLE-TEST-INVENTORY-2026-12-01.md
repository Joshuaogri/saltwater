# BP06–BP08 executable test inventory and consolidation decision

**Date:** 2026-12-01  
**Branch:** `main`  
**Scope:** current repository test assets only; no production database changes.

## BP06 — Police Personnel

The current repository contains these BP06-labelled disposable PostgreSQL acceptance assets:

- `tests/pkg001/bp06_npc_personnel_career_acceptance.sql`
- `tests/pkg001/bp06_npc_recruit_progression_acceptance.sql`
- `tests/pkg001/bp06_qualification_eligibility_acceptance.sql`
- `tests/pkg001/bp06_service_career_continuity_acceptance.sql`
- `tests/pkg001/bp06_temporal_personnel_reporting_acceptance.sql`

The first four create overlapping foundational fixtures: person creation, population-state event, population-state row, personnel appointment, and in several cases a career episode and initial rank. However, their asserted outcomes are materially different:
- initial substantive rank and authorised-post appointment, including rejection of an invalid initial rank;
- NPC recruitment, recruit supervision and progression through probation to established service;
- leave/availability and qualification eligibility, including unverified/expired qualification rejection;
- service continuity, leave/return, post transfer, replay and historical career/post consistency;
- effective-time personnel reporting and supervision projections derived from BP05/BP07 source ledgers.

**Decision:** do not merge these five tests into one opaque acceptance script. The common fixture creation is a possible helper extraction, but the domain assertions are not duplicates. A helper extraction would reduce setup duplication, not the acceptance test count, and should be considered only if the disposable runner can load it consistently and failures remain independently diagnosable.

**Traceability warning:** two BP06 files both use the legacy consolidated identifier `BP06-AT01`. These are not unique IDs in the restored original BP06 acceptance catalogue, whose canonical personnel scenarios use the PERS identifiers. The legacy labels must be treated as historical implementation test labels until a formal mapping to PERS-001–PERS-030 is proven. They must not be counted as two canonical acceptance IDs or used to mark original criteria passed without an explicit assertion mapping.

## BP07 — Career System / restored division mapping must be checked

The current test assets include:
- `tests/pkg001/bp07_npc_post_concurrency_acceptance.sh`
- `tests/pkg001/bp07_npc_post_concurrency_setup.sql`
- `tests/pkg001/bp07_npc_post_transfer_acceptance.sql`
- `tests/pkg001/bp07_npc_post_vacate_acceptance.sql`
- `tests/pkg001/bp07_npc_rank_transition_acceptance.sql`
- `tests/pkg001/bp07_effective_unit_supervisory_readiness_acceptance.sql`
- `tests/pkg001/bp07_retirement_contract_acceptance.sql`
- `tests/pkg001/bp07_retirement_positive_path_acceptance.sql`

Several of these are deliberately sequential: post transfer and rank transition consume the shared `sw_test.bp07_npc_post_concurrency_fixture`, and the readiness test explicitly checks the state left by the preceding transfer/vacating workflow. The retirement positive-path test is a larger end-to-end exercise. These are not duplicate test executions simply because they use the same fixture.

**Decision:** retain the concurrency setup and dependent assertions as one coordinated test journey. Do not run dependent tests in arbitrary parallel order or merge away the distinct race, transfer, rank and readiness checks.

## BP08 — Units and Deployment

The repository has `bp07_effective_unit_supervisory_readiness_acceptance.sql` as a cross-domain readiness assertion. It checks unit readiness against effective appointments, current post ownership and substantive rank supervision. It is not a substitute for BP08's complete original UNIT-001–UNIT-040 catalogue.

## Safe reduction found in this inventory

No complete acceptance test can be retired from these inspected assets. The safe candidate is shared fixture construction for BP06, while BP07's shared fixture is already a deliberate dependency contract rather than accidental duplication.

## Required next step

Before modifying any SQL file:
1. Map each legacy BP06/BP07-labelled test's actual assertions to original PERS/CAREER/UNIT acceptance IDs.
2. Mark unmapped assertions as supporting implementation evidence, not canonical acceptance coverage.
3. If fixture extraction is justified, create one disposable-only helper and update the test runner to load it explicitly.
4. Run the complete affected disposable PostgreSQL workflow and compare before/after assertions and outcomes.
5. Preserve the independent test entry points and evidence records.

No acceptance test or criterion is deleted or renumbered by this inventory.
