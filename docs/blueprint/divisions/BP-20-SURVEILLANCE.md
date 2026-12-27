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
5. Authorize, activate, pause, resume, complete or cancel an operation using validated state transitions.
6. Record attributed observations only during an active operation and from an available registered source.
7. Preserve certainty, limitations, context and method with every observation; enforce source effective periods.
8. Link external source records by reference only and record summaries linked to exact observations without changing originals.
9. Keep immutable values and append-only, uniquely identified, monotonic event history.

## Player commands

The player interface supports `surveillance list`, `create`, `show`, `authorize`, `start`, `pause`, `resume`, `complete`, `cancel`, `source`, `source-status`, `observe`, `link`, `summary` and `coverage`. Mutations use the simulation tick and require active play. The application reuses the existing BP38 canonical record store when that adapter is configured; otherwise the game session uses its in-memory fallback.

## Verification

- Formal acceptance: **9/9 PASS**. Criterion-level evidence is recorded in [BP20 Surveillance Acceptance Evidence 0001](../../implementation/test-evidence/BP20-surveillance-acceptance-0001.md).
- BP20 domain suite: 19 tests passed in fast-surveillance job [52109847862](https://github.com/Joshuaogri/saltwater/actions/runs/52109847862).
- Player-interface/regression suite: 86 tests passed, including BP20-specific BP42 permission, command, restore and source-read tests, in fast-player-interface job [52109847862](https://github.com/Joshuaogri/saltwater/actions/runs/52109847862).
- Disposable PostgreSQL/BP38 integration: 24 tests passed, including BP20 lifecycle, observation and derivative restoration across new store instances, in [run 52109847837](https://github.com/Joshuaogri/saltwater/actions/runs/52109847837).
- Runtime compilation passed. The aggregate fast-feedback workflow had one unrelated BP19 player-application factory regression failure; all BP20-specific jobs and the BP38 PostgreSQL job passed.
- Production Neon read-only verification confirms migration 0007, the BP20 record contract, the `bp20` reference namespace and BP-20 owner registry are installed. No BP20 production records or test rows exist; world tick remains 0.
- BP20 uses the existing BP38 canonical record store; no separate BP20 table or additional production migration is required.

**Sign-off:** BP20 implementation, automated acceptance and production Neon schema installation are complete. Hosted runtime deployment is a separate operation and is not claimed here.
---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
