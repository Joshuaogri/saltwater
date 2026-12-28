# BP-26 — Custody and Detention

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPLETE — BP38 durable custody, owner integrations and production Neon installation  
**Formal acceptance:** PASS — BP26 12/12 criteria, BP43 QA review [52318555444](https://github.com/Joshuaogri/saltwater/actions/runs/52318555444)  
**Current evidence:** 94/94 focused BP26 tests [52317543483](https://github.com/Joshuaogri/saltwater/actions/runs/52317543483); production checkpoint and all BP39 gates [52317808888](https://github.com/Joshuaogri/saltwater/actions/runs/52317808888).

## Simple operating model

BP26 begins only after a completed BP25 arrest is formally handed over. The NPC Director controls detention officers, receiving staff and detainees. The player remains the only human player.

## Ownership

- BP25 owns arrest decisions and execution.
- BP26 owns custody intake, detention, welfare-check logs, contact references, release and transfer.
- BP23 owns exhibit custody; BP26 never handles evidence.
- BP15 owns cases. BP18 owns suspect/person roles. These are linked by reference only.

## Compact workflow

1. Receive a completed arrest into a named facility and cell, with an NPC custodian accepting the handover.
2. Record the person as HELD.
3. Log simple welfare checks as COMPLETED or DECLINED. These are game events, not medical records.
4. Log contact/visit references and outcomes without copying private correspondence.
5. Release only with an explicit fictional authority reference.
6. For a transfer, mark TRANSFER_PENDING; only the receiving NPC's acknowledgement completes it. Rejection returns the person to HELD at the original facility.

## Rules

- Every action records a unique event ID, player/NPC Director actor and monotonic in-game tick.
- Intake requires BP25 arrest status COMPLETED; an authorisation alone is insufficient.
- Facility, cell, person, case, arrest and contact details are references, not duplicated source records.
- No real-world identity verification, biometric data, medical diagnosis, audio/video, hidden-truth access or automatic legal decisions.
- Text-only and lightweight. BP38 owns canonical durable record storage; BP39 owns backup, checkpoint and recovery policy.


---


## Durable persistence extension — 2026-12-27

- Added `runtime/bp26_custody_store.py`, a BP38 canonical-record adapter for custody episodes. Custody state, welfare-check history, contact references and event chronology are restored through canonical versions after a process restart.
- Wired `bp26_store` into `runtime/player_interface.py` and production assembly in `runtime/application.py`. The in-memory custody dictionary remains only as the no-adapter test/demo fallback.
- Added global migration `0018_bp26_custody_record_contracts.sql` and manifest `0018.json`, registering the restricted BP26-owned `custody.episode` contract in BP38. The existing `bp26` typed reference namespace is verified, not recreated.
- Added BP42 migration `0016_bp42_bp26_custody_player_grants.sql` for custody workflow actions, reference reads and canonical record operations.
- Added adapter round-trip, player-interface restart, and real PostgreSQL restart/version-history tests.
- Disposable PostgreSQL validation: [run 52182761671](https://github.com/Joshuaogri/saltwater/actions/runs/52182761671) — **45/45 tests passed**; migrations 0018 and BP42 0016 applied in the disposable database; BP25 regression and BP26 integration remained green.
- Production Neon installation: [guarded workflow run 52184271775](https://github.com/Joshuaogri/saltwater/actions/runs/52184271775) — PASS. Exact target project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, endpoint `ep-rough-shadow-bdexbsy3`, database `neondb`. Global migration 0018 and BP42 migration 0016 are installed; postflight verified global version 18, BP42 version 16, one BP26 custody contract, one BP26 reference namespace, 8 canonical-record grants, 18 BP26 gameplay/domain grants, and zero custody records seeded. Database size after install: 157,810,688 bytes (8,192-byte growth from BP42; global migration growth 0 bytes). BP38 and BP39 owner-ledger verification passed read only.
- BP26 is not yet formally complete. The 12-criterion catalogue still has material gaps in handover decision states, booking identity/discrepancy capture, detention authority conditions and reviews, custody clock, capacity/placement, risk and healthcare, legal communication/access, property/incidents/movement, full release/transfer interfaces, shift handover and BP39 recovery evidence.


## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for BP26 is the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **12 formal criteria**. This compact custody overview is retained as an implementation-oriented companion; the detailed BP26 custody specification remains the authoritative domain design. Legacy AT lists are traceability/regression material, not additional formal sign-off criteria. Catalogue reduction does not establish implementation, test or verification completion; BP43 evidence remains required.


## Completion record

**Status: COMPLETE — compact single-player gameplay scope.** The player can list and inspect custody episodes, accept a completed BP25 arrest into detention through an NPC custodian, record welfare checks and contact outcomes, release with an authority reference, and transfer custody only after receiving NPC acknowledgement. Rejected transfers leave the person held at the original facility. The focused GitHub Actions job passed **12/12 tests** in run [48549382571](https://github.com/Joshuaogri/saltwater/actions/runs/48549382571). This completion does not claim full facility-capacity simulation or full formal acceptance. Durable BP38 restart persistence is implemented and disposable-PostgreSQL verified; production migrations 0018 and BP42 0016 are installed and verified. The 12-criterion formal acceptance remains partial.


## Structured lifecycle-control expansion — 2026-12-28

- Connected the existing BP26 control value objects to the custody domain as validated, append-only control snapshots.
- Added the `custody control` player command for handover, booking identity, detention authority, placement, safeguarding, healthcare, access, personal property / BP23 exhibit references, movement and custody-clock records.
- Control snapshots are serialized inside the existing BP38 `custody.episode` payload and restored with the episode; no second custody store or global schema migration is introduced.
- Handover snapshots enforce OFFERED → ARRIVED → ACCEPTED/REJECTED/REDIRECTED progression. Booking corrections preserve the original belief; authority reviews preserve the authority identity/scope/term; duplicate one-off control references are rejected.
- BP42 migration 0017 adds the specific control action grant. Production installation is performed only by the guarded BP26 expansion workflow after disposable validation and a read-only exact-target preflight.
- This expansion provides a structured persistence/command boundary, not proof that every external owner interface is fully connected. BP03 canonical person existence, BP37 live clock/pause source, facility/cell occupancy data, BP39 recovery evidence and BP43 formal sign-off remain separate acceptance checks.


## Expansion installation evidence — 2026-12-28

Guarded expansion workflow [52186883246](https://github.com/Joshuaogri/saltwater/actions/runs/52186883246) passed: 59/59 disposable tests and production Neon postflight. BP42 migration 0017 (`bp42_bp26_custody_expansion_grant`) is installed; global migration 18 remains unchanged and BP42 ledger is now version 17. The BP26 control permission is present once. Production custody records remain at zero and database size is unchanged at 157,810,688 bytes. The expanded formal acceptance remains partial pending the external owner, clock, facility, recovery and evidence integrations listed in the criterion register.


## Final implementation and acceptance — 2026-12-28

**Status: COMPLETE — implemented, tested, independently reviewed and installed in production Neon.**

The complete formal acceptance record is maintained in:
- [BP26 criterion evidence register](../../implementation/BP26-criterion-evidence-register-2026-12-27.md)
- [BP43 BP26 evidence crosswalk](../../implementation/BP43-BP26-custody-evidence-crosswalk-2026-12-28.md)
- [BP43 independent QA review — 12/12 PASS](../../implementation/BP43-BP26-QA-REVIEW-2026-12-28.md)

### Installed production scope

- Global migrations 0018–0022: BP26 custody episode, facility/cell profiles, durable handover offers, BP29 sentence execution contract and BP28 court-proceeding contract.
- BP30 migration 0008: custody detention and booking-correction authority decisions.
- BP42 migration 0017: player custody-control permission.
- BP39 migrations 0001–0003: checkpoint, recovery and registered record-type manifests.
- One fictional operational facility, four cells, eight places and ten serving Custody Management staff.
- Durable BP38 custody episode and handover-offer contracts; no second custody store.

### Verified integration scope

- BP03 person identity and placement requirements; BP25 arrest handover and personal-property provenance.
- NPC Director custody handover decisions, including accepted, rejected and redirected offers.
- BP30 detention authority, booking correction, authority review and expiry scheduling.
- BP37 canonical clock/pause, BP41 notifications/mailbox/access/visits, BP12 incident/healthcare acknowledgement and outcomes.
- BP23 exact-version exhibit references, custody property and source-backed internal cell movement.
- BP28 court orders/hearings, BP29 sentence execution, hospital/court attendance and return.
- BP42 custody shift handover and BP39 physical recovery.

### Final evidence

- BP26 focused integration: **94/94 passed**, [run 52317543483](https://github.com/Joshuaogri/saltwater/actions/runs/52317543483).
- BP43 independent QA review: **12/12 criteria PASS**, [run 52318555444](https://github.com/Joshuaogri/saltwater/actions/runs/52318555444).
- BP39 current-schema production checkpoint: schema watermark 22, 16 record-type groups, both BP26 groups present, all 14 technical gates PASS, [run 52317808888](https://github.com/Joshuaogri/saltwater/actions/runs/52317808888).
- BP39 disposable physical backup/restore: one synthetic custody episode and one structured control restored; 14 technical gates and BP26 owner gate PASS, [run 52315937782](https://github.com/Joshuaogri/saltwater/actions/runs/52315937782).

### Production state and safeguards

Production Neon is at global migration 22, BP30 8, BP42 17 and BP39 3. The latest verified database size is 158,097,408 bytes (158.097 MB). Production contains the facility/cell inventory and staffing, but zero custody episodes, handover offers, court proceedings or sentence-execution records. No detainee or custody occupancy was fabricated. A live gameplay intake will create those records only when an actual in-game arrest is accepted by a receiving NPC.

**Final disposition: BP26 is COMPLETE — 12/12 formal criteria PASS; production Neon installation and recovery evidence verified.**
