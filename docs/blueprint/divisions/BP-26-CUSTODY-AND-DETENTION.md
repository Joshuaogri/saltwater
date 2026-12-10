# BP-26 — Custody and Detention

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PASS — GitHub Actions run 48549382571, job `fast-custody-detention`, 12/12 focused tests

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
- Text-only and lightweight. No database persistence or Neon writes; durable storage belongs to BP38/BP39.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for BP26 is the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **12 formal criteria**. This compact custody overview is retained as an implementation-oriented companion; the detailed BP26 custody specification remains the authoritative domain design. Legacy AT lists are traceability/regression material, not additional formal sign-off criteria. Catalogue reduction does not establish implementation, test or verification completion; BP43 evidence remains required.


## Completion record

**Status: COMPLETE — compact single-player gameplay scope.** The player can list and inspect custody episodes, accept a completed BP25 arrest into detention through an NPC custodian, record welfare checks and contact outcomes, release with an authority reference, and transfer custody only after receiving NPC acknowledgement. Rejected transfers leave the person held at the original facility. The focused GitHub Actions job passed **12/12 tests** in run [48549382571](https://github.com/Joshuaogri/saltwater/actions/runs/48549382571). This completion does not claim durable restart persistence, full facility-capacity simulation, or production Neon changes; those remain outside this compact gameplay baseline.
