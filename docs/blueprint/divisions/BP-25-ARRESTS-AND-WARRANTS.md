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

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test or verification completion. The compact BP25 gameplay scope is complete on the recorded focused CI evidence; broader shared-platform persistence/integration is not claimed.
