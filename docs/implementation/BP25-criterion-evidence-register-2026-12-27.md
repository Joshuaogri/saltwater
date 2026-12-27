# BP25 criterion evidence register — 2026-12-27

**Blueprint:** BP-25 — Arrests and Warrants  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Status:** BP25 global and BP42 migrations are installed and verified in production Neon. Disposable PostgreSQL restart/restore validation passed. Full 10-criterion sign-off remains partial and is not claimed.

## Evidence baseline

- BP25 disposable PostgreSQL workflow: [run 52180025489](https://github.com/Joshuaogri/saltwater/actions/runs/52180025489) — PASS.
- 29/29 tests passed in the disposable PostgreSQL validation, including actual PostgreSQL save/restart/restore and BP26 custody intake from a persisted BP25 arrest. The post-install workflow also ran 29 tests successfully; its one PostgreSQL-only integration test was intentionally skipped there because it runs in the separate disposable workflow.
- Global BP25 contract migration: `db/migrations/0017_bp25_arrests_warrants_record_contracts.sql`.
- BP38 schema manifest: `db/schema-manifests/0017.json`.
- BP42 player grants migration: `db/domain-migrations/bp42/0015_bp42_bp25_arrest_player_grants.sql`.
- Runtime adapter: `runtime/bp25_arrests_store.py`; production assembly: `runtime/application.py`; player commands: `runtime/player_interface.py`.
- Production Neon post-install read-only verification: database `neondb`, 157,802,496 bytes; global migration 17; BP42 migration 15; three BP25 restricted contracts; one BP25 typed reference namespace; 36 BP25 domain grants, 24 BP25 canonical-record grants and one arrest-command grant; zero BP25 canonical records.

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
| BP25-AT-10 — Security, time and evidence | BP42 action/source/field grants installed; monotonic ticks; BP38/BP39 canonical record adapter; disposable PostgreSQL integration; BP39 owner migration ledger verified in production. | Partial. BP25-specific BP39 checkpoint/owner-manifest acceptance and final BP43 evidence remain. |

## Production installation — 2026-12-27

- Explicit BP25 production authorization was recorded in `docs/production-approvals/BP25-NEON-INSTALL-2026-12-27.md` for project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, database `neondb`.
- Global migration `0017_bp25_arrests_warrants_record_contracts.sql` is installed at version 17. SHA-256: `ea50d58c6a2efecc314947ab09b0bd35bf693e2bc301435424636bb5a9676cde`; manifest SHA-256: `939be9893f57400cad0f5c2d6a57deb6ea016ccad66b8a804c5fd3bd84475ac0`.
- BP42 migration `0015_bp42_bp25_arrest_player_grants.sql` is installed at version 15. SHA-256: `607a61c0b055dab8ea2dcf5065e472d53d0a6af5dd1287d2176526d0d7140abb`.
- Guarded production installation and postflight: [GitHub Actions run 52181521908](https://github.com/Joshuaogri/saltwater/actions/runs/52181521908) — PASS. BP38/BP42 contracts and grants, global/BP42/BP39 owner ledgers, BP25 empty-record boundary, and BP25/BP26 acceptance tests were checked.
- Independent read-only Neon verification: global 17; BP42 15; three BP25 contracts; one BP25 namespace; 36 domain grants + 24 canonical-record grants + one arrest command grant; zero BP25 records; database size 157,802,496 bytes.
- No fictional arrest, warrant, search, person or case records were seeded.

## Formal sign-off boundary

Production installation is complete, but installation does not complete the 10 formal BP25 acceptance criteria. The partial items in the table above remain open; BP25 must not be marked fully accepted until those criterion-specific gaps and BP25-specific BP39/BP43 evidence are closed.
