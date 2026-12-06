# BP15 — Case Management

**Saltwater fictional game | One human player | NPC Director controls NPCs**  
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
- **BP38/BP39:** durable schema, persistence and recovery.

A case reference to an incident or classification is a link only. It does not prove guilt, merge source records, or change their owner.

## Game implementation

`runtime/bp15_case_management.py` provides immutable case records and small functions for registration, state transitions, reopening and ownership assignment. Actors are the player or the NPC Director. All times are Saltwater simulation ticks. The module performs no I/O; later persistence belongs to BP38/BP39.

## Acceptance coverage

The focused tests cover source linking without duplication, case registration, state changes, closure/reopening, ownership transfer, event history, invalid transitions, duplicate event IDs, actor validation and immutable prior versions.

**Deliberately excluded:** a second incident store, a second classification catalogue, investigative task execution, wall-clock scheduling, complex permissions, and any Neon changes.
