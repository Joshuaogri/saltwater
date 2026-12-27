# BP26 criterion evidence register — 2026-12-27

**Blueprint:** BP-26 — Custody and Detention  
**Repository:** `Joshuaogri/saltwater`, branch `main`  
**Formal denominator:** 12 criteria from the BP17–BP44 Streamlined Acceptance Catalogue.  
**Current status:** Compact gameplay baseline and durable BP38 persistence are implemented and disposable-PostgreSQL validated. BP26 global migration 0018 and BP42 migration 0016 are installed and read-only verified in production Neon. Full formal acceptance is not claimed.

## Reproducible evidence

- Compact gameplay baseline: GitHub Actions run [48549382571](https://github.com/Joshuaogri/saltwater/actions/runs/48549382571), 12/12 focused tests.
- Durable persistence and BP25 integration: GitHub Actions run [52182761671](https://github.com/Joshuaogri/saltwater/actions/runs/52182761671), **45/45 tests passed**.
- Global migration: `db/migrations/0018_bp26_custody_record_contracts.sql`; manifest `db/schema-manifests/0018.json`.
- BP42 migration: `db/domain-migrations/bp42/0016_bp42_bp26_custody_player_grants.sql`.
- Runtime: `runtime/bp26_custody_detention.py`, `runtime/bp26_custody_store.py`, `runtime/player_interface.py`, `runtime/application.py`.
- Disposable PostgreSQL confirms custody episode contract, existing BP26 typed namespace, BP42 canonical grants, append-only version progression and restart restore.
- Production read-only preflight: [run 52182937520](https://github.com/Joshuaogri/saltwater/actions/runs/52182937520) — PASS; confirmed the exact target and baseline before authorization. Guarded production installation: [run 52184271775](https://github.com/Joshuaogri/saltwater/actions/runs/52184271775) — PASS. Global migration 0018 checksum `812371a6122c8ee04ec5e234015eee3b4dfd6aa750c7f4a69f74f9852be98e99`, manifest checksum `10b114818894bbc6afb221df861f770be85e1d351194890bbfcaa588cf8b81a1`, artifact 1,441 bytes; global plan SHA-256 `1d508b28ab842c1cdab44eea5a1b90011b025201ce9923cc43ce23b53410231c`. BP42 migration 0016 checksum `fb5a04229f6f468e6549a8e63e77415e41808c04c63afdfd16f186f190bfdcde`, artifact 3,542 bytes; BP42 plan SHA-256 `213e3dab46ad35a825121aa20c19eb05d928736e71e92c1d02722ce7efdd4dfc`. Production postflight: global migration 18; BP42 migration 16; one BP26 custody contract; one BP26 typed namespace; 8 canonical-record grants; 18 gameplay/domain grants; 0 custody records. Database size 157,810,688 bytes (8,192-byte growth from BP42; global migration growth 0). BP38/BP39 owner-ledger checks passed read only. No production records were seeded.

## Formal acceptance assessment

| Criterion | Current evidence | Assessment / remaining work |
|---|---|---|
| BP26-AT-01 — Custody episode | Stable custody ID links case, person and originating BP25 arrest; BP38 canonical record store and typed namespace are tested. | Partial. Add owner-backed BP03/BP25 existence and relationship checks at the domain boundary. |
| BP26-AT-02 — Handover decision | Intake requires a completed BP25 arrest and records NPC custodian and event. | Partial. Offer, arrival, acceptance, rejection and redirection are not yet distinct; current compact intake records acceptance directly. |
| BP26-AT-03 — Booking and identity | Facility, cell, person, case, arrest, receiving custodian, received tick and chronology persist. | Partial. Booking officers, identity confidence, discrepancies and correction of original belief are not yet represented. |
| BP26-AT-04 — Detention authority | Release and transfer require explicit authority references. | Partial. Detention scope, conditions, start/expiry/review and decision-maker authority validation are incomplete. |
| BP26-AT-05 — Custody clock and reviews | Events use monotonic simulation ticks. | Partial. BP37 custody clock, review deadlines, extensions and pause-aware enforcement are not implemented. |
| BP26-AT-06 — Capacity and placement | Intake and transfer carry facility/cell references. | Partial. Capacity, staffing, accessibility, separation and unavailable-space checks are not implemented. |
| BP26-AT-07 — Risk and safeguarding | Welfare checks record COMPLETED/DECLINED with actor, tick and note. | Partial. Structured risk, protective measures, review and escalation are incomplete. |
| BP26-AT-08 — Healthcare and welfare | Welfare-check events are persisted without creating medical records. | Partial. Medical concerns, referrals, emergency response and outcomes are not implemented. |
| BP26-AT-09 — Communication and access | Contact references and outcomes are stored without copying correspondence. | Partial. Visit, legal access, interpreter, support arrangements and restrictions need explicit lifecycle fields and validation. |
| BP26-AT-10 — Property, incidents and movement | Facility/cell changes on acknowledged transfer; custody event history is append-only. | Partial. Personal property, incidents, complaints, injuries, force and detailed movements need owner-separated records and chronology. |
| BP26-AT-11 — Release and transfer | Release requires authority; transfer completes only after receiving NPC acknowledgement; rejection returns to original facility/cell. | Partial. Bail, hospital, court-attendance and corrections transfer interfaces and their authority/conditions are incomplete. |
| BP26-AT-12 — Handover, security and recovery | BP42 workflow and canonical-record grants validated in disposable PostgreSQL; BP38 restart restore passes. | Partial. Shift handover, production BP42 install, BP39 recovery proof and BP43 formal evidence remain. |

## Production installation boundary

BP26 global migration 0018 and BP42 migration 0016 are installed in production Neon and verified by guarded workflow run [52184271775](https://github.com/Joshuaogri/saltwater/actions/runs/52184271775). Production currently has global migration 18, BP42 migration 16, one custody episode contract, one BP26 namespace, 8 canonical-record grants, 18 gameplay/domain grants and zero custody records. Production installation is complete; no custody records were seeded. Full formal acceptance remains partial as shown above.


## Code reconciliation — 2026-12-28

A follow-up source audit compared the formal criteria with the live command path, canonical store, BP25 interfaces and the additional control-model module.

- The compact BP26 command path remains the implemented gameplay path: `runtime/player_interface.py` calls `bp26_custody_detention.py` and persists episodes through `bp26_custody_store.py`; production assembly injects that store from `runtime/application.py`.
- `runtime/bp26_custody_controls.py` now contains standalone value objects and guards for handover states, booking identity, detention authority, placement, safeguarding, healthcare, access, property, movement, pause-aware elapsed time and BP03/BP25 owner-link validation. Its tests are included in the BP25/BP26 disposable workflow.
- The latest relevant disposable workflow, [run 52184929070](https://github.com/Joshuaogri/saltwater/actions/runs/52184929070), completed successfully. This validates the included tests; it does **not** establish that the control objects are called by the player command path, saved/restored by BP38, or integrated with BP03/BP25/BP37 source records.
- Source inspection confirms that the player interface does not import or invoke `bp26_custody_controls.py`; its controls are therefore not yet end-to-end runtime features. In particular, `validate_owner_links` is not invoked at intake, the multi-stage handover is not connected to custody intake, and the authority/placement/safeguarding/healthcare/access/property/movement records are not part of the canonical custody episode serialization.
- The custody clock helper accepts a pause boundary but is not yet bound to BP37's canonical clock/pause source. A helper-level pause test is not evidence of runtime pause enforcement.
- BP42 production grants and BP38 episode persistence remain installed and verified as stated above. BP39 recovery and BP43 criterion-level evidence are still not demonstrated for the expanded lifecycle.

**Reconciliation decision:** retain the original compact gameplay implementation and the new control models; do not create a second custody engine or repeat the already-installed migrations. The formal criteria remain **12/12 partial** until the missing controls are connected to the existing command/domain/store path and tested end to end. The separate fast-feedback workflow also had a failure in its BP16 investigation job; its BP26 custody job passed, and this does not change the BP26 disposable result.


## Structured lifecycle-control expansion — 2026-12-28

The former standalone control models are now connected to the existing custody domain and player command path through `custody control`. Validated control snapshots are appended to the existing BP38 custody episode and restored from the canonical record payload. The new command is BP42-gated by the dedicated BP42 migration 0017. Handover state progression, booking-belief preservation, detention-authority identity and review progression, and placement identity are checked at the domain boundary.

**Verification:** guarded GitHub Actions run [52186883246](https://github.com/Joshuaogri/saltwater/actions/runs/52186883246) completed successfully. Its disposable PostgreSQL job passed **59/59 tests**, including the new player-command handover progression test and BP38 structured-control round-trip test. BP42 migration 0017 was applied and checksum-verified in the disposable database.

**Production Neon installation:** the same guarded run passed the explicit approval check, exact-target read-only preflight, migration apply and read-only postflight. Production target: project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, endpoint `ep-rough-shadow-bdexbsy3`, database `neondb`. Global migration remains 18; BP42 is now 17. Migration `bp42_bp26_custody_expansion_grant` checksum is `4f50739b7c500adb79508f9cc593fcc2d47eb9474baeed02552d9a66a8937cfa`. The new custody-control grant count is 1. No custody records were seeded. Database size remained **157,810,688 bytes**; measured migration growth was **0 bytes**.

The formal 12-criterion assessment remains partial. The command/store integration now persists structured control snapshots, but the implementation does not fabricate BP03 owner-backed person resolution, BP37 live clock/pause binding, authoritative live facility capacity, BP39 recovery proof or BP43 sign-off.
