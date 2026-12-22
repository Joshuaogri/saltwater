# Saltwater PostgreSQL Schema Namespace Reconciliation

**Version:** 0.1 — evidence-based reconciliation, 2026-12-19  
**Status:** DECISION REGISTER — OPEN ITEMS; NOT APPROVED DDL  
**Sources:** Architecture V1, BP01–BP44 ownership/persistence matrix, runtime PostgreSQL dependency inventory, live Neon production catalogue.

## 1. Why this reconciliation is required

Architecture V1 proposed 15 logical schemas, but the inspected runtime SQL currently references 13 differently named schemas. Several domain boundaries and object locations conflict. A schema map cannot be accepted merely because its names look tidy: it must preserve the existing working runtime contracts or document a justified, bounded compatibility change under the feature freeze.

The live production database has only `public`; none of the application schemas in either design is deployed. This is a design/source compatibility reconciliation, not a live migration.

## 2. Namespace comparison

| Architecture V1 namespace | Runtime namespace(s) actually referenced | Evidence-based issue | V2 disposition |
|---|---|---|---|
| `sw_core` | `sw_core` | Runtime uses `canonical_record`, `canonical_record_event`, `simulation_event`, `event_type`. V1 instead places canonical record envelopes in `sw_records`. | Keep `sw_core` as the current shared contract unless a complete compatibility decision proves a move is necessary. Do not create duplicate canonical record stores. |
| `sw_geo` | No direct qualified `sw_geo.*` references found in the 27 named persistence modules; runtime uses `sw_runtime.resolve_bp02_location`. | BP02 spatial schema/object ownership must be reconciled with the resolver and BP02 test SQL. Absence from this selected runtime set does not mean geography is unused. | Retain BP02 ownership; exact namespace/table design remains open pending BP02 SQL/runtime review. |
| `sw_world` | `sw_property` | Existing runtime references business, organisation and daily schedules in `sw_property`; V1 renames them to `sw_world`. | Prefer `sw_property` to preserve current runtime interfaces unless the complete tree review identifies a required migration/refactor with measurable benefit. |
| `sw_people` | `sw_people` | Canonical person/population references are aligned. | Keep; BP03 remains sole person owner. |
| `sw_police` | `sw_police` | Runtime references personnel, career, units, resources, dispatch, cases, investigations and specialist owner records. V1 maps BP13–BP25 under `sw_crime`, BP26–29 under `sw_justice`, and BP15/16 under those domains, but current case/investigation APIs are in `sw_police`. | Preserve current object contracts initially; explicitly decide which domain-owned objects remain physically here. Do not rename/rebuild working interfaces by default. |
| `sw_comms` | `sw_comms` | Runtime references BP11 recovery work. V1 places incident master in `sw_comms`, but BP12 owns the incident master while BP11 owns calls/CAD/dispatch. | Keep BP11 communication records here if appropriate; BP12 incident master ownership must be separately specified, with exact call-to-incident link. |
| `sw_crime` | `sw_crime` | Runtime occurrence persistence calls `sw_crime.create_occurrence`; V1 groups BP13–BP25 here. | Keep occurrence/classification/hidden-truth ownership distinct; do not move cases/specialist data without explicit interface plan. |
| `sw_justice` | No direct qualified `sw_justice.*` references found in inspected runtime modules. | BP25–BP29 runtime modules mostly lack persistence adapters; physical namespace is not yet evidenced. | Candidate namespace only; not approved until domain persistence contracts are specified. |
| `sw_institution` | `sw_governance`, `sw_hr` | Runtime governance functions use `sw_governance`; HR/employment functions use `sw_hr`. V1 collapses them into `sw_institution`. | Keep current namespaces where adapters already depend on them; separately decide BP30 and BP33 object ownership. |
| `sw_sim` | `sw_runtime` | Event, schedule and recovery adapters call `sw_runtime.*` functions; V1 maps them to `sw_sim`. | Prefer `sw_runtime` for current execution functions; one engine/clock only. No duplicate event or schedule system. |
| `sw_records` | `sw_core` | BP38 PostgreSQL record store writes `sw_core.canonical_record` and `canonical_record_event`; V1 puts those in `sw_records`. | Keep one canonical record store; decide namespace based on runtime compatibility. Do not create both. |
| `sw_player` | `sw_player` | Runtime reads `identity_binding`; BP40 player context uses this schema. | Keep. Typed links to BP03/BP06/BP07 remain mandatory. |
| `sw_security` | `sw_auth` | Session, principal, policy version, role, grants, audit and delegated authority functions use `sw_auth`. | Prefer `sw_auth` to preserve current security/session adapter contracts. Do not create a second auth schema. |
| `sw_quality` | No direct qualified `sw_quality.*` references found in inspected runtime modules. | BP43 QA evidence contract is currently runtime/repository-oriented. | Candidate namespace only; decide whether durable evidence belongs in DB or GitHub evidence references after BP43 design review. |
| `sw_change` | No direct qualified `sw_change.*` references found in inspected runtime modules. | BP44 change-control module is currently in-memory and user approval remains external authority. | Candidate namespace only; avoid persisting an approval abstraction that falsely implies user approval. |
| Not in V1 | `sw_auth`, `sw_governance`, `sw_hr`, `sw_names`, `sw_property`, `sw_runtime`, `sw_social` (some overlap) | Runtime already depends on these names. V1 instead uses `sw_security`, `sw_institution`, `sw_world`, `sw_sim`, and folds naming/social into other schemas. | Reconcile before v2 approval; avoid gratuitous schema renames. |

## 3. High-risk ownership mismatches

1. **Case and investigation placement:** BP15 owns case lifecycle and BP16 owns investigation activity, but current PostgreSQL APIs are under `sw_police`. The schema name does not transfer domain ownership. V2 must record BP15/BP16 as logical owners and decide whether to preserve physical compatibility in `sw_police` or make an explicitly approved migration/refactor. Do not place case records in a generic BP13–BP25 bucket.
2. **Incident master:** BP12 owns the incident master; BP11 owns calls/CAD/dispatch and their source events. V1's `sw_comms` grouping must not blur this ownership. Keep source-call link typed and incident chronology referential.
3. **Shared record envelope:** BP38 currently expects `sw_core.canonical_record` and `canonical_record_event`; V1's `sw_records` proposal conflicts. There must be exactly one append-only canonical record envelope.
4. **Social context:** BP36 PostgreSQL writers use `sw_social`; V1 places relationships/households within `sw_people`. BP03 remains person owner; BP36 remains relationship/household assertion owner. Physical separation is allowed without duplicating people.
5. **Naming service:** Runtime `sw_names` has global and typed naming functions; V1 places global names in `sw_core`. Keep one SW-UNS authority and typed owner bindings.
6. **Authentication/security:** runtime `sw_auth` owns sessions/principals/policy/grants/audit; V1 `sw_security` is a rename. Keep one authoritative security schema.
7. **Governance and HR:** runtime `sw_governance` and `sw_hr` are separate interfaces. V1 collapses them into `sw_institution`; do not merge their authority or employment lifecycles.
8. **Event/schedule/recovery functions:** runtime uses `sw_runtime`; V1 uses `sw_sim`. Preserve one shared runtime engine and one clock; decide the namespace once.

## 4. Reconciliation rules for Architecture v2

- A physical schema is a namespace, not a new BP or source of truth. BP ownership stays explicit at table/function level.
- Prefer current runtime object contracts when they are implemented and tested. Rename only with a proven requirement and an explicit additive/compatibility plan.
- Every object must have: exact BP owner, source file/function, operation type (read/write), exact DDL source, columns/parameters, constraints, transaction boundary, idempotency semantics, security principal, test path and migration dependency.
- No generic `entity_type + entity_id` polymorphic FK where typed referential integrity is required.
- Do not create a universal entity registry as a substitute for domain-owned IDs.
- Do not create duplicate event engines, record stores, security policies, clocks, schedules or ledgers.
- Do not assume schemas absent from the runtime reference inventory are unnecessary; complete BP02/BP14/BP25–BP29/BP41/BP43/BP44 design reviews before final schema count.
- No SQL is applied to production by this document. Validation is disposable PostgreSQL only until separately approved production operation.

## 5. Current disposition

**Architecture V1 is not ready to be translated directly into domain DDL.** Its logical boundaries are useful, but its namespace names and several ownership placements conflict with current runtime SQL contracts. The fresh foundation exception is now implemented as migrations 0001–0004: database bootstrap/ledger/security roles; SW-UNS storage and normalizer; SW-UNS controlled routines; and BP02-owned geography schema. Migration 0004 provisions BP02 geography structures and portable parcel/address bridges, but imports no geography, address, parcel or road-network data. Migrations 0001–0004 do not provision BP03 people, BP04 property, or the remaining blueprint-owned persistence. All domain migration authoring remains gated on the complete canonical namespace/object map, exact owner contracts, and disposable acceptance.


## 6. BP12 incident namespace added by targeted follow-up

A targeted inspection of `runtime/bp12_incident_service.py`, `bp12_incident_operational_events.py`, `bp12_incident_location_history.py` and `bp12_incident_supervision.py` found a fourteenth runtime namespace: **`sw_incident`**. It contains the incident master/current projection, location/history, decision/assessment, operational timeline and command handover interfaces. The previous 13-schema inventory omitted it because BP12 modules were not named as PostgreSQL/store modules.

The runtime inventory and namespace count are corrected in [SALTWATER-RUNTIME-POSTGRESQL-DEPENDENCY-INVENTORY-V1.md](SALTWATER-RUNTIME-POSTGRESQL-DEPENDENCY-INVENTORY-V1.md). BP12 remains logical owner of incident master and command/decision history. BP11 call/CAD and BP10 field activity records remain separate sources linked by typed references. The complete runtime scan is still outstanding; this is not a claim that 14 is the final schema count.


## 8. Fresh foundation implementation update — 2026-12-19

The limited fresh baseline now exists on GitHub main:

- `0001_database_bootstrap.sql`: migration ledger, operation evidence and least-privilege foundation roles.
- `0002_sw_uns_registry_storage.sql`: `sw_names` storage, ICU normalizer, `pg_trgm`, namespace slots and verifier read model.
- `0003_sw_uns_registry_routines.sql`: controlled SW-UNS APIs, owner-contract fail-closed checks, transaction-bound generation preflight and append-only events.
- `0004_bp02_geography.sql`: BP02-owned geography entities, immutable versions, source archive, road/network structures, and portable parcel/address bridges; schema only, no world data import.

All four passed clean-install, per-migration fingerprint, replay and rollback acceptance on disposable PostgreSQL 18.7 in GitHub Actions run `50513876897`. The owner contract rows remain disabled until their actual domain tables and grants are installed. This is not evidence that the full runtime dependency inventory or the BP01–BP44 physical schema is complete. No production Neon DDL or data import has been performed.

## 9. Fresh migration boundary and next owner dependencies — 2026-12-19

The fresh baseline now establishes only the shared migration authority, SW-UNS service, and BP02 geography owner schema. It deliberately does not claim a complete runtime database. The next domain migrations must preserve the reconciled physical namespaces rather than translate Architecture V1 names mechanically:

| Migration owner | Physical namespace to preserve from current adapters | Key source contracts still to integrate |
|---|---|---|
| BP03 people | `sw_people` | Canonical `person_id`, population ledger/cap, residence and employment links to BP02 portable address/parcel IDs; naming owner validator and grants. |
| BP04 built world | `sw_property` | Stable typed text IDs for property/building/premises/unit/business/organisation; BP02 address links; naming owner validators and grants. |
| BP35 event execution | `sw_runtime` plus shared `sw_core` event envelope | Event-work/prerequisite/attempt lifecycle, deterministic claim/finalize, pause/player-presence gate; no second event identity ledger. |
| BP37 clock and scheduling | `sw_runtime` | One runtime state and monotonic world tick, schedule registry and due claims; no second clock. Temporal configuration remains separately versioned. |
| BP38 canonical records | `sw_core` | Existing durable canonical record/event envelope, owner registry, schema/reference contracts and read models; no duplicate `sw_records` store. |
| BP39 recovery | `sw_runtime` consuming BP38/BP35 records | Checkpoint manifests, domain-record manifests, claim recovery and validation; no second event or clock authority. |
| BP42 security | `sw_auth` | Principal/session/policy/grant/audit/delegation contracts and least-privilege object grants; runtime roles remain distinct from human principals. |

This is a dependency inventory, not an assertion that the listed SQL DDL is already present in the fresh migration sequence. In particular, the surviving adapters and acceptance SQL establish required interfaces and behavior but are not themselves complete, authoritative DDL sources. Before adding each owner migration, recover or author the complete source-controlled DDL from its owner specification and focused PostgreSQL acceptance, then run clean-install, privilege, fingerprint, replay and rollback tests on disposable PostgreSQL. Production Neon remains unchanged until the exact artifact and production database sizes, target identity, plan hash and operation-specific approval are confirmed.
