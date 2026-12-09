# BP-20 — Surveillance

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation status:** COMPACT_EXECUTABLE_BASELINE  
**Verification status:** PENDING_AUTOMATED_WORKFLOW

## Purpose

BP20 records player-directed fictional surveillance activity and observations. It is deliberately simple: an operation, existing case and investigation references, a fictional authority reference, registered sources, observations, status and append-only history.

The user is the only human player. All other actors are NPCs controlled by the existing NPC Director.

## Ownership and boundaries

- BP15 owns cases; BP16 owns investigations and investigative strategy. BP20 stores references only.
- BP09 owns equipment inventory and maintenance. BP20 records sources used during an operation.
- BP21 owns intelligence assessments; BP23 owns exhibit registration and custody.
- BP38/BP39 own durable schemas and persistence.
- BP14 hidden occurrence truth is never read or exposed.
- No automatic identity recognition, suspect creation, guilt scoring, target recommendation or culprit hints.
- No audio/video or binary capture storage. Text notes and source references only.
- Fictional authority references are explicit game records; no real-world legal process is implemented.
- Source limitations, uncertainty and unavailability are recorded. Missing observation is never proof that an event did not occur.
- Time advances only with the simulation clock; no background activity while the player is absent.

## Compact executable model

Implemented in `runtime/bp20_surveillance.py`:
1. Create a planned operation linked to an existing BP15 case and BP16 investigation.
2. Require purpose, scope and a fictional authority reference.
3. Register physical, fixed-source or mobile-source entries with explicit limitations.
4. Track source availability.
5. Activate, pause, complete or cancel an operation using validated state transitions.
6. Record attributed observations only during an active operation and from an available registered source.
7. Preserve certainty and limitations with every observation.
8. Link external source records by reference only.
9. Keep immutable values and append-only, uniquely identified, monotonic event history.

## Verification

Focused database-free tests: `tests/pkg001/test_bp20_surveillance.py` (9 tests). Automated workflow result: pending; do not treat implementation as fully verified until the BP20 job passes.

This is a compact baseline, not completion of every original surveillance design requirement. Detailed source geometry, clock calibration, retrieval/derivative provenance, access permissions, oversight, BP23 transfer, full BP42 controls and persistent BP38/BP39 integration are deferred to their owning blueprints. No Neon writes or migrations are part of this work.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
