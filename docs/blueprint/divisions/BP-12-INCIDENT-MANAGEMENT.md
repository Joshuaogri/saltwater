# BP-12 — Incident Management

**Project:** Saltwater, fictional one-city police simulation  
**Gameplay model:** One human player. Every other person, officer, commander and partner is an NPC controlled by the shared NPC Director.  
**Status:** COMPLETE — accepted BP12 scope and production Neon database installation verified  
**Production database:** Installed in Saltwater Neon production; see `db/domain-migrations/bp12/README.md`.

## Purpose

BP12 gives the game one simple, authoritative record for each police incident. It follows an incident from report to assessment, response, resolution and closure. It also records who is currently in charge and what happened over time.

An incident is not automatically a crime or an investigation.

## Simple gameplay rules

1. A report or game event creates an incident once. Repeated reports from the same source do not create duplicate incidents.
2. The NPC Director coordinates NPC call handlers, officers, supervisors and commanders. NPCs make routine operational decisions; the player does not have to manage individual NPC identities or accounts.
3. Each open incident has one current lead/commander reference where command is needed. The Director selects an eligible NPC and handles succession when that NPC becomes unavailable.
4. A command handover is complete only when the incoming NPC commander acknowledges acceptance. Until then, the outgoing commander remains responsible.
5. The incident timeline records important changes and links to the original BP11 and BP10 events. BP12 does not copy or take ownership of their records.
6. The player remains the only player. NPC actions never create additional human players or require real-world identities.

## What BP12 owns

- Incident ID, source link, current status and operational summary.
- Basic category, priority and severity assessment.
- Current incident lead/commander reference.
- Command handover record and incoming NPC acknowledgement.
- Incident event history and a read-only operational timeline.
- Resolution, closure, reopening and duplicate linkage.

Keep the workflow small: create, assess, assign command, coordinate, resolve, close. Add complexity only when a real game mechanic requires it.

## What other blueprints own

- **BP11:** incoming contacts, call records, dispatch and communications.
- **BP08/BP09:** NPC staffing, unit eligibility, equipment and availability.
- **BP10:** patrol activity, deployment and field events.
- **BP04/BP02:** organisations, properties and canonical locations.
- **BP13:** crime/non-crime classification decisions and reclassification history.
- **BP14/BP15 and later case blueprints:** crime occurrence and investigation records.

BP12 links to those records; it does not duplicate them or change their authoritative state. When a canonical incident-created event is processed, the BP12 handler calls BP13's NPC Director adapter using only the explicit BP12 category code and created tick. BP13 owns the resulting provisional classification decision. Unknown category codes remain unclassified; the handler does not inspect report narrative or BP14 hidden occurrence truth.

## Command and succession

The NPC Director chooses the next eligible NPC commander using the existing command and staffing rules. It records the outgoing and incoming NPC references, effective game tick and authority/source references. The incoming NPC must acknowledge acceptance before the handover is considered complete. A rejected or unacknowledged handover remains pending; responsibility is not silently transferred.

No elaborate command structure is required for ordinary incidents. Use one lead commander, with additional command roles only for incidents that genuinely need them.

## Timeline

The incident timeline is a chronological view of:
- incident creation and status changes;
- assessments and material decisions;
- BP11 dispatch acknowledgements;
- BP10 field-activity handovers and arrivals;
- command handovers and acknowledgements;
- resolution, closure and reopening.

BP11 and BP10 remain the source of truth for their own events. BP12 displays their linked events without making duplicate operational records.

## Acceptance and completion

BP12 is complete when all of the following work:
- incident creation is idempotent and lifecycle changes are event-backed;
- NPC command can be assigned and succeeded;
- a handover requires incoming NPC acknowledgement;
- incident history is ordered and preserves source provenance;
- BP10 handover events and BP11 communications events appear in the incident timeline;
- the focused Python tests and full disposable PostgreSQL integration pass.

## Implementation boundary

The BP12 production schema and migrations are installed in Saltwater Neon. BP13's cross-blueprint classification handoff does not add BP12 tables or operational records; BP12 remains the authoritative incident master. The BP13-owned read-only source projection exposes only the incident ID/reference, created event ID, explicit category code and creation tick required by the handler.

No additional BP12 features are required for this scope.

## Optional NPC supervision integrations

The accepted BP12 core remains complete. Its optional supervision adapter now also supports related-incident candidate detection, incident performance exceptions, independent post-incident review, and multi-agency assistance requests/status updates. These use the existing BP12 immutable decision history and the shared Simulation Director; they do not add a second incident store or take ownership of BP11 partner communications, BP08 staffing, or BP10 field deployments.

Related incidents are only flagged using a canonical cluster reference or a strict shared-location/category/time-window match. They are never merged automatically. Performance alerts use supplied canonical simulation ticks. Post-incident review requires a terminal incident and a different NPC reviewer. Partner requests require a canonical registry entry marked AVAILABLE, and partner updates require source provenance.

See the implementation and regression boundary in [BP12 NPC incident supervision](../../implementation/BP12-NPC-INCIDENT-SUPERVISION.md). The application composition path now automatically wires the read-only canonical PostgreSQL incident provider and NPC commander selector. The selector uses effective BP08 command authority and eligible active NPC personnel; it does not fabricate personnel or assignments. Fast-feedback run [48202307929](https://github.com/Joshuaogri/saltwater/actions/runs/48202307929) passed all 30 jobs, including compile and incident-command tests. Disposable PostgreSQL validation [48202308034](https://github.com/Joshuaogri/saltwater/actions/runs/48202308034) passed. These results verify the implemented code and disposable database acceptance; live production-session activation has not been claimed. No production Neon operation was performed.
