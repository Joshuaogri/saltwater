# BP-26 — Custody and Detention

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE + BP38 durable custody persistence  
**Automated verification:** PASS — compact gameplay baseline run 48549382571 (12/12 focused tests); durable persistence and disposable PostgreSQL run 52182761671 (45/45 tests).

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


## Owner integration and formal acceptance progress — 2026-12-28

The compact baseline and BP38 persistence remain complete. The formal 12-criterion acceptance is **not complete**. The following implementation work has since been added without introducing another BP26 schema migration:

- Intake records a BP03-linked booking identity snapshot and append-only OFFERED → ARRIVED → ACCEPTED NPC handover snapshots.
- Booking corrections require the same canonical BP03 person and a matching BP30 custody_booking_identity_correction authority. Original belief and correction references remain auditable.
- Detention-authority controls fail closed unless a trusted BP30 authority-register resolver confirms the holder, custody_detention action, exact custody scope, effective dates and review state.
- BP37 canonical world ticks and pause state drive custody elapsed time. Overdue safeguarding reviews create a unique persisted NPC-supervisor escalation on the next canonical tick advance.
- Emergency healthcare and complaint/injury/force controls can create BP12 incidents through host-supplied authorization and credential providers. Only custody/event/source/referral references are sent; health-response text is not copied.
- Access arrangements can send reference-only BP41 notices to an explicit recipient.
- BP28 bail/release orders are validated against the custody case/person. custody corrections-transfer can end detention only after a trusted BP29 resolver returns a matching active custodial sentence with receiving-institution acknowledgement.
- Full BP39 checkpoint capture, all 14 technical gates, physical disposable PostgreSQL pg_dump/pg_restore, domain-record manifest validation and the BP26 owner validator passed together in [run 52287692358](https://github.com/Joshuaogri/saltwater/actions/runs/52287692358). Checkpoint 1c4fa9b7-bf2b-4fc7-ae7c-bae20922e869 restored with one custody episode and one structured control; the BP26 owner gate passed.\n- Added `CustodyCellProfile` as the authoritative source contract for facility/cell identity, capacity, occupancy, staffing, accessibility, separation groups, availability, source reference and verification tick. Intake validates a supplied profile and person-specific placement requirements; the persistent production custody path now fails closed if either owner resolver is absent. Focused BP26 run [52286803561](https://github.com/Joshuaogri/saltwater/actions/runs/52286803561) passed 63/63 tests. The current Neon inventory still contains no authoritative facility/cell rows, so this is a tested gate and integration port, not a claim that operational cells have been provisioned.
- Persistent custody intake also requires a trusted NPC Director handover decision resolver. The returned typed decision must match the current arrest offer, receiving officer and canonical tick; accepted decisions are persisted with the actual officer/reason, while rejected/redirected outcomes do not create a held episode. Focused BP26 run [52287376305](https://github.com/Joshuaogri/saltwater/actions/runs/52287376305) passed 66/66 tests. Durable rejected/redirected offer storage and production resolver composition remain.

Focused BP26 evidence:
- [Run 52287115778](https://github.com/Joshuaogri/saltwater/actions/runs/52287115778): **64/64 tests passed** across custody, safeguarding, booking corrections, BP28/BP29/BP30 owner bridges, BP12 incident integration and BP41 access notices.
- [Run 52286803561](https://github.com/Joshuaogri/saltwater/actions/runs/52286803561): **63/63 tests passed** for the persistent custody-cell profile resolver and fail-closed placement path.
- [Run 52287376305](https://github.com/Joshuaogri/saltwater/actions/runs/52287376305): **66/66 tests passed** for the trusted NPC Director handover decision port, including accepted/rejected/redirected outcomes.
- [Run 52288802989](https://github.com/Joshuaogri/saltwater/actions/runs/52288802989): **68/68 tests passed** for BP42-protected custody shift handover, including incoming acceptance and rejected acknowledgement with outgoing custody retained.
- [Run 52287061282](https://github.com/Joshuaogri/saltwater/actions/runs/52287061282): **63/63 tests passed**, including the post-escalation safeguarding-supervisor attribution regression.
- [Run 52287692358](https://github.com/Joshuaogri/saltwater/actions/runs/52287692358): **full BP39 physical checkpoint restore passed**, including 14 technical gates and the BP26 owner-domain validator.
- [Run 52280525282](https://github.com/Joshuaogri/saltwater/actions/runs/52280525282): earlier BP26-only physical PostgreSQL backup/restore and owner validation passed.
- [Run 52281227204](https://github.com/Joshuaogri/saltwater/actions/runs/52281227204): automatic safeguarding escalation regression passed 32/32 tests.

### Remaining formal blockers

1. **BP26-AT-06:** Production has no authoritative property facility or facility operational-state rows, no police resource-facility profiles/readiness rows, and no cell registry. Capacity, occupancy, staffing, accessibility, separation and unavailable-space checks cannot be certified or fabricated.
2. **BP26-AT-02:** The trusted NPC Director accept/reject/redirect decision port is implemented and tested; durable rejected/redirected offer storage and production resolver composition remain.
3. **BP26-AT-07/08/09/10:** BP12/BP41 owner handoffs require production host credentials, recipients and downstream acknowledgements/outcomes; BP23 exhibit linkage and incident closure remain.
4. **BP26-AT-11:** BP28 and BP29 owner adapters exist; production BP29 durable resolver provisioning and hospital/court-attendance transfer workflows remain.
5. **BP26-AT-12:** BP39 checkpoint-manifest and BP26 domain restore passed in disposable PostgreSQL; BP42-protected custody shift handover is implemented and tested. A BP43 BP26 evidence crosswalk is now recorded; BP43 specification review/approval remains. Existing production checkpoint history remains unqualified (eight older manifests, zero domain manifests and zero business rows).

Production Neon remains at global migration 18 and BP42 migration 17. No additional production migration or custody record seed was performed for these runtime-only integrations. The last read-only production audit reported database size 157,810,688 bytes and zero custody records.