# BP15 — Case Management

**Saltwater fictional game | One human player | NPC Director controls NPCs**  
**Status:** COMPLETE — agreed persistent case-ledger and lifecycle scope verified  
**Neon:** no writes, migrations or uploads

## Purpose

BP15 owns the police case record and its lifecycle. It links to BP12 incidents and BP13 classification decisions by reference. It does not copy or replace those records, generate crimes, or perform investigations (BP16).

## Simple case lifecycle

1. A case is registered from a recorded basis, normally a BP12 incident.
2. The case receives a stable case ID, initial owner (or remains unallocated), source references and a registration event.
3. The case moves through REGISTERED, TRIAGE, ALLOCATED, ACTIVE, SUSPENDED, DORMANT, COLD, REVIEW, REFERRED and CLOSED as needed.
4. Ownership changes and every state change append attributable events using simulation ticks.
5. A closed case can be explicitly reopened. Its previous closure and history remain intact.
6. BP16 performs investigative work; BP15 records case-level status and references.

## Ownership boundaries

- **BP12:** operational incident identity and lifecycle.
- **BP13:** crime/non-crime classification decisions.
- **BP14:** generated occurrence and hidden truth.
- **BP15:** case identity, ownership, state and case-level chronology.
- **BP16:** investigative plans, tasks, actions and findings.
- **BP38/BP39:** shared persistence and recovery controls; BP15 owns the case-specific durable ledger.

A case reference to an incident or classification is a link only. It does not prove guilt, merge source records, or change their owner.

## Game implementation

`runtime/bp15_case_management.py` provides immutable in-memory domain records for deterministic previews and unit tests. Durable game records are stored by `db/proposals/0250_bp15_persistent_case_ledger.sql` in `sw_police.case_record` and the append-only `sw_police.case_event` ledger. `runtime/postgres_case_port.py` is the trusted PostgreSQL adapter for registration, reads, state changes, ownership transfer and history. Actors and all timestamps remain game entities and Saltwater simulation ticks.

## Acceptance coverage

The focused tests cover source linking without duplication, case registration, state changes, closure/reopening, ownership transfer, event history, invalid transitions, duplicate event IDs, actor validation and immutable prior versions. PKG-001 additionally tests durable registration/idempotency, state and owner changes, append-only history, PostgreSQL adapter calls, and BP08's requirement for an allocated/active case with an owner before case-support tasking.

**Verification:** The `case-management` fast-feedback group passed in run [48196477975](https://github.com/Joshuaogri/saltwater/actions/runs/48196477975). Full PKG-001 disposable PostgreSQL validation [48196478016](https://github.com/Joshuaogri/saltwater/actions/runs/48196478016) passed, including durable BP15 case registration/idempotency, state and owner changes, append-only event history, BP08 case-support eligibility and writer-permission checks. No production Neon operation was performed.

**Deliberately excluded:** a second incident store, a second classification catalogue, investigative task execution, wall-clock scheduling, complex permissions, and any Neon changes.
