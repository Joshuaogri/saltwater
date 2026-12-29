# Saltwater Canon Decision Record — Uncapped Population Policy

**Decision ID:** SW-CANON-003  
**Date:** 2026-12-17  
**Authority:** Explicit user approval to discontinue the fixed 10,000-person population cap  
**Status:** ADOPTED — supersedes the 10,000-person ceiling in SW-CANON-001 and the opening-phase/bootstrap ceiling in SW-CANON-002  
**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main` only

## 1. Decision

Saltwater has **no fixed 10,000-person population ceiling**. This approval removes the former 10,000 limit entirely, including the temporary opening-phase/bootstrap admission limit. The opening count is not a maximum.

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
- No fixed constant of 10,000 may reject a valid birth, arrival, resident admission or police appointment.

## 3. Capacity and growth

The former fixed ceiling is removed. Future operational capacity or infrastructure-based growth constraints may be implemented only through explicit, approved BP03/BP04/BP09/BP33/BP34 inputs. Such controls must not recreate a hidden fixed 10,000-person ceiling. Until a dynamic capacity model is implemented, the population ledger must accurately count and reconcile valid people above 10,000 without the former hard-coded rejection.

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
