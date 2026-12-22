# BP03 owner-migration dependency audit — 2026-12-19

**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main`  
**Inspected HEAD:** `6b7eacec5640118118d5bc691cdaac384e853a00`  
**Production target inspected read-only:** Neon project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Outcome:** BP03 owner schema is genuinely missing. A correct BP03 migration must be sequenced behind shared owner dependencies; it must not create BP30, BP35 or BP38 structures under BP03 ownership.

## 1. Live production facts

The read-only catalogue check returned:

| Object | Production result |
|---|---|
| Database size | 12,713,984 bytes (12.714 MB decimal) |
| Applied migration rows | 4 |
| Latest applied version | 4 |
| `sw_geo.bp02_address` | Present |
| `sw_people.person` | Absent |
| `sw_people.population_counter` | Absent |
| `sw_core.canonical_record` | Absent |
| `sw_core.canonical_record_event` | Absent |
| `sw_core.simulation_event` | Absent |
| `sw_runtime.state` | Absent |
| `sw_governance.authority_grant` | Absent |

The live `sw_*` relation inventory remains: `sw_core` has 2 base tables; `sw_geo` has 21; `sw_names` has 6 base tables and 1 view. This is consistent with the four current migrations, not with older legacy-baseline documents.

No production schema, data, role, grant or migration-ledger change was made.

## 2. BP03 contracts inspected

The BP03 specification assigns canonical person identity, population qualification/counting, lifecycle, person-linked claims, simulation tier/promotion, person knowledge, routines and movement to BP03. It explicitly leaves physical schema conventions and shared persistence architecture to BP38.

The current BP03 SQL acceptance files require, at minimum, the following BP03-owned objects and behaviours:

- Canonical `sw_people.person` identity and stable `person_id`.
- Population state and qualifications, including the union of usual residence, physical presence and active police service without double-counting.
- Population counter, summary and reconciliation projections.
- Append-only qualification/lifecycle history and idempotent person creation.
- Residence history linked to BP02 address source IDs.
- Household and membership records linked to BP04 property/unit identities.
- Attribute claims preserving source, confidence, status, conflicts and immutable history.
- Knowledge items with source person/event and confidence.
- Simulation detail tier, promotion history and permanent promotion.
- Routines and movement records, with no roster attendance authority in BP03.
- Historical population-state lookup.

The tests also exercise cross-owner dependencies. BP03 must reference these owners rather than recreate them.

## 3. Missing shared-owner dependencies

The current repository contains an in-memory BP38 reference store and a PostgreSQL adapter, but the production database has no `sw_core.canonical_record` or `sw_core.canonical_record_event` tables. The current migration directory contains only versions 0001–0004. BP38's stated compact durable-store implementation therefore does not yet have a matching production migration in this fresh migration lineage.

The BP03 acceptance suite also references:

- **BP35 runtime/event authority:** `sw_runtime.state`, `sw_core.event_type`, and `sw_core.simulation_event`.
- **BP30 governance/civil registry authority:** `sw_governance.authority_grant`, `sw_governance.governance_decision`, and `sw_governance.record_civil_registration`.
- **BP04 property authority:** property, building, premises and unit identities used by household fixtures.
- **BP02 geography authority:** `sw_geo.bp02_address` and its parcel linkage, which are already present.

These objects are absent from the current production baseline. BP03 must not create them in `sw_people`; doing so would violate the 44-blueprint ownership model.

## 4. Repository consistency issue

`tests/pkg001/test_bp03_owner_boundary_contracts.py` reads proposal files under `db/proposals/` (including BP03 residence, household, routines and attribute-claim proposals). The current `main` tree has no `db/proposals/` directory. Those references therefore do not establish an executable migration source and the test cannot be treated as passing against the current tree.

The old proposal paths and historical migration numbers must not be copied into the new 0001–0004 lineage without a fresh contract review.

## 5. Correct implementation sequence

1. **BP38 shared durable record store:** author its missing current-lineage migration and manifest from the current PostgreSQL adapter/tests. Keep all tables in the BP38-owned `sw_core` namespace.
2. **BP35 runtime/event foundation:** author its own migration for runtime state and canonical simulation event/type records. Do not make BP03 own the world clock or generic event stream.
3. **BP03 core identity/population:** author the first BP03 migration for `sw_people` person identity, lifecycle/qualification state, atomic population reconciliation and BP03-owned history. Reuse BP38/BP35 shared structures.
4. **BP04 property owner:** add property/building/premises/unit structures under BP04 before BP03 household records require unit references.
5. **BP03 dependent families:** add BP03 residence, household, claims, knowledge, simulation tier, routines and movement in dependency-aware BP03 migrations. BP03 references BP02/BP04/BP30/BP35/BP36/BP37/BP42 owners and never duplicates them.
6. **BP30 civil registration integration:** retain only BP30-issued registration references in BP03; the registry and authority grant remain BP30-owned.

This sequence preserves the four already-applied migrations and adds only genuinely missing structures under their correct owners.

## 6. Production approval gate

This document and any GitHub migration draft are not production approval. Before each Neon migration, provide the exact SQL and manifest, SHA-256 checksums, dependencies, preflight/postflight, measured baseline, incremental storage estimate in bytes and MB, projected total and uncertainty. Wait for approval of that exact artifact and target before applying it. No population seed/import is authorised by this schema work.

## 7. Tooling constraints observed

No Vercel build, deployment, redeployment or paid operation was performed. No Render operation was performed. No Neon branch or disposable database was created. All Neon inspection in this audit was read-only.
