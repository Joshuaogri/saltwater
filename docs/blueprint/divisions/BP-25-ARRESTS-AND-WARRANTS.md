# BP-25 — Arrests and Warrants

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PENDING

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
- No database persistence or Neon writes in this compact baseline; durable records remain with BP38/BP39.
