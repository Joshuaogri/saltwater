# Saltwater Canon Decision Record — Uncapped Population Policy

**Decision ID:** SW-CANON-003  
**Date:** 2026-12-17  
**Authority:** Explicit user approval to remove all citywide population admission ceilings, including the former 10,000-person cap  
**Status:** ADOPTED — no fixed or dynamic citywide population admission ceiling; supersedes all former 10,000-person ceilings  
**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main` only

## 1. Decision

Saltwater has **no population admission cap of any kind**. There is no fixed, temporary, configurable, infrastructure-derived or dynamic citywide population ceiling. The opening count is not a maximum.

The exact opening target remains:
- 9,000 civilian usual residents;
- 500 active Saltwater Police Service personnel;
- 9,500 distinct living people in total.

The 500 difference between 9,500 and the former 10,000 ceiling is not a reserved capacity, cap headroom or maximum. Population may grow above 10,000.

## 2. Counting invariants that remain binding

- Count distinct canonical living `person_id` values in the union of usual residents, people physically present and active Saltwater Police Service members.
- A person satisfying multiple qualifying conditions counts once.
- Police personnel remain included in the same distinct-person population count; no separate police population is added.
- Preserve canonical identity, idempotency, qualification history, atomic counter updates, append-only history and reconciliation.
- The population counter must remain nonnegative.
- No fixed, configurable or dynamic population threshold may reject a valid birth, arrival, resident admission, police appointment or other valid person-creation event.

## 3. Capacity and growth

There is no population admission ceiling, including a dynamic or infrastructure-derived ceiling. Housing availability, utilities, transport, health, education, emergency services and other capacity indicators remain operational planning/allocation information. They may affect a specific dwelling assignment, service availability or realistic gameplay outcome, but must never impose a citywide population limit or reject a valid person's admission solely because of total population. The population ledger must continue to count and reconcile every valid living person.

## 4. Implementation ownership

- BP03 owns canonical person identity, population membership and the population counter.
- BP06 owns police personnel appointment and service records; an active police appointment contributes one canonical person to the BP03 population count.
- BP43 owns cross-blueprint test traceability and acceptance evidence; it does not own the BP03 or BP06 domain implementation.

The legacy fresh-schema migration 0009 contains a 10,000 check constraint and trigger. BP03 migration `0028_bp03_uncapped_population.sql` removes those legacy restrictions while preserving nonnegative accounting. The migration must be verified on disposable PostgreSQL before any production installation is considered.

## 5. Production restriction

This decision changes policy and authorizes implementation and disposable testing. **It does not authorize a production Neon migration, import, seed, upload or write.** Any production installation requires separate explicit approval and the normal migration-baseline/preflight controls.

## 6. Acceptance

- BP03 disposable PostgreSQL test stages 9,999 people, establishes a reconciled 10,000 baseline, admits additional residents above 10,000, verifies exact identity/counter/summary reconciliation and verifies rollback restores the baseline.
- BP06 disposable PostgreSQL test verifies an active police appointment can raise the distinct living-person count to 10,001 while principal/role creation does not create duplicate people.
- Both tests must use the current fresh schema and the BP03 uncapped migration. Historical tests that enforced the 10,000 ceiling are superseded.

## 7. Repository-wide compliance audit and production state (2026-12-29)

The repository-wide policy audit passed on `main` in [run 52548060888](https://github.com/Joshuaogri/saltwater/actions/runs/52548060888): 2,246 tracked text files scanned; zero active code-enforcement findings across application/runtime/database/test/workflow sources; zero unqualified document claims; and all legacy migration-retirement checks passed. The immutable legacy bootstrap migration 0009 remains as historical migration history; migration 0028 removes its former counter ceiling and trigger.

Disposable PostgreSQL verification passed in [run 52546270697](https://github.com/Joshuaogri/saltwater/actions/runs/52546270697): BP03 resident admissions above 10,000, BP06 police appointment and identity checks, police population accounting at 10,001, rollback reconciliation, and two concurrent valid resident admissions above 10,000 both committed.

**Live production caveat:** Read-only inspection of the canonical production Neon branch on 2026-12-29 found the old `living_included <= 10000` check and `population_cap_guard` trigger still present; global migration ledger version 28 is not recorded. Source and disposable acceptance are uncapped, but production remains capped until the separate production migration is explicitly authorised and installed. See [Live Neon Status — Uncapped Population Policy](../../production/POPULATION-POLICY-LIVE-NEON-STATUS-2026-12-29.md).
