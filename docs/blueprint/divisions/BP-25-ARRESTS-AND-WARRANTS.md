# BP-25 — Arrests and Warrants

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Status:** COMPLETE — approved compact, player-facing gameplay scope.  
**Automated verification:** PASSED — GitHub Actions run `48548609584` (40/40 jobs, including `fast-arrests-warrants` and `fast-player-interface`).

## Simple operating model

BP25 records fictional arrest decisions and execution, warrant applications and decisions, searches and seizure references. The player is the only human player. The NPC Director controls NPC officers and fictional decision-makers.

## Ownership

- BP18 owns suspect/offender roles and person attribution.
- BP25 owns arrest, warrant, search and seizure decisions and their operational history.
- BP23 owns accepted exhibit identity and custody. BP25 only links the exhibit reference.
- BP26 owns detention after formal custody handover.
- BP15/BP16 own cases and investigative work.

## Compact workflow

1. Record an arrest consideration against one person, with case, source/grounds references, explicit fictional authority and purpose.
2. Record a separate decision: authorised, not authorised or deferred.
3. Record execution separately as completed, failed or cancelled. An arrest decision is not proof of guilt and does not automatically authorise a search or seizure.
4. Draft a warrant with exact target, target type, scope, authority and expiry reference. A draft is not executable; record a separate issue/refusal decision.
5. Record a search with its own target, explicit scope and authority. Move it through planned, authorised and in-progress states.
6. Record each seized item as a BP23 exhibit reference. BP25 does not create or manage custody.

## Rules

- Every action has a unique event ID, player/NPC Director actor and monotonic in-game tick.
- Arrest, warrant, search and seizure are separate actions; none silently grants another power.
- Authority is represented by an explicit fictional rule/reference. This compact baseline does not invent unresolved legal powers or real-world legal advice.
- Warrant changes are versioned; expiry changes require an explicit variation event.
- Failed, partial, refused and cancelled outcomes remain visible.
- No automatic arrest, search, seizure, guilt finding or hidden-truth access.
- Text-only; no audio, video or image payloads. No off-screen actions while the player is absent.
- This completed scope uses the existing in-session player interface; it does not claim durable restart persistence or production Neon changes. Those remain shared platform capabilities, not blockers for this deliberately compact BP25 gameplay scope.


---

## Durable persistence extension — 2026-12-27

- Added `runtime/bp25_arrests_store.py`, a BP38 canonical-record adapter for arrest, warrant and search records. Corrections append new canonical versions; event history, references and idempotency are preserved.
- Wired the production application assembly to inject `PostgresBP25ArrestStore` into the player command interface. The in-memory dictionaries remain only as the no-adapter test/demo fallback.
- BP26 custody intake now reads the arrest through the BP25 store port, so a completed arrest can be restored after a process restart before custody intake.
- Arrest safeguards are separately recorded: notice and support references, interpreter and welfare references. Execution details record location, persons present and deviations. Personal property has its own BP25 reference list and is not conflated with BP23 exhibits.
- Warrant lifecycle is now explicitly staged: draft → submission → independent issue/refusal → service → execution outcome. Execution records a location, persons-present references and deviations; direct execution from an unserved warrant is rejected.
- Added global migration `0017_bp25_arrests_warrants_record_contracts.sql` and manifest `0017.json`: three restricted BP25-owned BP38 record contracts and the already registered `bp25` typed namespace.
- Added BP42 migration `0015_bp42_bp25_arrest_player_grants.sql` for player workflow, source/reference, field-level and canonical record operations. The BP42 verifier's baseline gameplay-grant inventory was advanced for the new BP25 command grant.
- Disposable PostgreSQL workflow: [BP25 validation run 52180025489](https://github.com/Joshuaogri/saltwater/actions/runs/52178667311). It applied the BP38/BP42 prerequisites and BP25 migrations in isolated PostgreSQL 18, ran 29/29 tests (including actual PostgreSQL restart/restore and BP26 custody intake using the persisted arrest), and verified all three contracts, the BP25 namespace and 24 canonical record grants.
- Production Neon installation completed under explicit approval: global migration 0017 and BP42 migration 0015 are installed and verified. Production read-only postflight reports database size 157,802,496 bytes; global version 17; BP42 version 15; three BP25 contracts; one BP25 typed namespace; 36 BP25 domain grants; 24 BP25 canonical-record grants; one arrest-command grant; and zero BP25 canonical records. [Guarded installation run 52181521908](https://github.com/Joshuaogri/saltwater/actions/runs/52181521908) passed.
- This extension and production installation do not by themselves sign off every BP25 formal criterion. The 10-criterion catalogue remains the formal acceptance denominator; authority conditions, full warrant service/execution detail, safeguards, and complete lifecycle evidence still require explicit criterion-by-criterion review and tests. The post-install acceptance workflow ran 29 tests successfully with one PostgreSQL-only integration test skipped by design; that integration test passed in the separate disposable PostgreSQL workflow.

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test or verification completion. The compact BP25 gameplay scope is complete on the recorded focused CI evidence; broader shared-platform persistence/integration is not claimed.
