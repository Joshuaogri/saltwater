# BP12 Incident Operations Service

**Status:** Implemented and covered by focused runtime tests and the full disposable PostgreSQL integration.  
**Owner:** BP12 — Incident Management  
**Production Neon:** unchanged.

## Gameplay model

Saltwater has one human player. Officers, dispatchers, supervisors and commanders are NPCs controlled by the shared NPC Director. The officer principal/session used by the existing runtime is an internal game-NPC authority record, not a real-world identity or another player account.

## Delivered

`runtime/bp12_incident_service.py` uses the canonical BP12 database functions for:
- listing and inspecting open incidents;
- creating an incident from an attributable game source;
- recording valid lifecycle transitions.

Creation and transitions are idempotent and event-backed. The database owns the authoritative state transition. The service does not create a second incident store or take over BP11 dispatch, BP08 staffing or BP10 field activity.

The existing authorisation boundary distinguishes game NPC officers and checks their allowed game actions. It is simulation access control, not real-world identity verification.

## Keep it simple

The NPC Director coordinates NPC operational activity. The player does not need to sign in as an officer, manage NPC credentials, or manually operate every command handover. Routine NPC decisions remain with the Director; the player remains the sole player.

## Integration

- BP11 communications events link to the incident record and timeline.
- BP10 field-activity handovers are projected into the incident timeline from the original BP10 event.
- BP08/BP09 continue to own staffing, eligibility and resource readiness.
- BP12 owns incident status, incident-level command handover and the linked incident timeline.

## Verification

The BP12 incident-command focused Python suite passed. The full PKG-001 disposable PostgreSQL workflow passed, including BP12 incident schema acceptance, BP10 handover timeline projection, BP11-to-BP12 contact/incident bridge, and BP11 cross-blueprint integration against canonical upstream schemas.

No production database was changed.