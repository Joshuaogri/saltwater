# BP25 criterion evidence register — 2026-12-27

**Blueprint:** BP-25 — Arrests and Warrants  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Status:** Implementation extension and disposable PostgreSQL persistence validation passed. Production Neon installation and full 10-criterion sign-off are pending.

## Evidence baseline

- BP25 disposable PostgreSQL workflow: [run 52180025489](https://github.com/Joshuaogri/saltwater/actions/runs/52178667311) — PASS.
- 29 tests passed, including BP25 domain rules, BP25 player interface, BP38 store adapter, actual PostgreSQL save/restart/restore, and BP26 custody intake from a persisted BP25 arrest.
- Global BP25 contract migration: `db/migrations/0017_bp25_arrests_warrants_record_contracts.sql`.
- BP38 schema manifest: `db/schema-manifests/0017.json`.
- BP42 player grants migration: `db/domain-migrations/bp42/0015_bp42_bp25_arrest_player_grants.sql`.
- Runtime adapter: `runtime/bp25_arrests_store.py`; production assembly: `runtime/application.py`; player commands: `runtime/player_interface.py`.
- Read-only production Neon check: database `neondb`, 157,786,112 bytes; global migration 16; BP42 migration 14; BP25 contracts 0; BP25 records 0; BP25 grants 0. No production write has occurred.

## Formal acceptance criteria

| Criterion | Evidence currently available | Assessment / remaining work |
|---|---|---|
| BP25-AT-01 — Legal/fictional authority | Explicit authority references on arrest, warrant and search; separate NPC decision events; versioned warrant variation. | Partial. Need full authority condition/version linkage and validate decision-maker role for every lifecycle transition. |
| BP25-AT-02 — Person and case reference | Arrest links case/person; warrant/search link case and typed targets; BP42 source/reference checks. | Partial. Add owner-backed existence checks rather than relying only on grants/reference visibility. |
| BP25-AT-03 — Grounds and rationale | Grounds/source references, purpose and event reasons are retained. | Partial. Explicit uncertainty, alternatives and structured decision rationale are not yet first-class fields. |
| BP25-AT-04 — Warrant lifecycle | Draft, submission, issue/refusal, service, suspension/revocation/expiry, execution outcome and versioned expiry variation; execution captures location, persons present and deviations. | Partial. Conditions are supported in the record contract but not yet fully surfaced in the player command; automatic expiry and full authority-condition validation remain. |
| BP25-AT-05 — Execution record | Actor, monotonic game tick, reason, outcome, location, persons-present references and deviations are recorded; canonical versions preserve changes. | Partial. Structured action-taken and explicit scope-compliance confirmation remain to be added. |
| BP25-AT-06 — Rights and safeguards | Arrest-stage notice/support references, interpreter and welfare references are recorded; BP26 owns post-handover custody welfare/contact; BP42 gates BP25 records. | Partial. The references are recorded, but complete notice delivery/acknowledgement and escalation workflows remain. |
| BP25-AT-07 — Property and exhibits | BP25 seizure links exact BP23 exhibit references; BP25 now separately records personal-property references; BP23 retains exhibit identity and custody. | Partial. Add explicit inventory/disposition lifecycle for personal property; keep it separate from exhibits. |
| BP25-AT-08 — Custody handover | BP26 accepts only a completed arrest; cross-interface test restores the BP25 arrest through the canonical store before intake. | Partial/pass for current handover path. Rejection and redirection responsibility semantics remain BP26-owned. |
| BP25-AT-09 — Corrections and audit | BP38 corrections append versions; events preserve actor/tick/reason; invalid transitions are rejected. | Partial. Add explicit mistaken/withdrawn authority review linkage and tests. |
| BP25-AT-10 — Security, time and evidence | BP42 action/source/field grants; monotonic ticks; BP38/BP39 canonical record adapter; disposable PostgreSQL integration. | Partial. Need production BP39 owner-manifest verification and final BP43 evidence after production installation. |

## Installation boundary

The BP25 schema and BP42 migration are validated in disposable PostgreSQL only. Production Neon still has global migration 16 and BP42 migration 14; BP25 production migrations 0017 and 0015 have not been applied. A separate, explicit BP25 production approval is required before those writes.
