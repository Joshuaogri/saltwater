> **HISTORICAL CONSOLIDATED RECONCILIATION — superseded as BP ownership authority on 2026-12-01 by [SW-CANON-003](../blueprint/decisions/SW-CANON-003-restore-44-blueprint-framework.md).** This call-to-response evidence is retained and must be mapped to original BP10 Patrol Operations, BP11 Emergency Communications and BP12 Incident Management. The former BP08 label is not the active 44-blueprint BP08 owner.

# BP08 — Patrol, Communications and Incident Response: consolidated reconciliation

**Status:** VERIFIED against the approved minimum gameplay scope  
**Date:** 1 December 2026  
**Repository:** `Joshuaogri/saltwater`, branch `main`

## 1. Scope and boundaries

BP08 provides the playable call-to-response layer: police-call source intake, incident triage and assessment, allocation/dispatch, field response, arrival, resolution, and persistent incident history. It consumes canonical world, personnel, unit, deployment, resource and simulation-time records rather than maintaining parallel copies.

This is a game simulation interface. A police call is represented by a persistent `police_call` source reference; this acceptance does not claim to implement external telephony, audio recording, real-world emergency services, live GPS or traffic-aware route optimisation.

## 2. Consolidated acceptance results

| Test | Required outcome | Evidence | Result |
|---|---|---|---|
| BP08-AT-01 | A police call creates an incident, which is triaged, assessed, allocated, dispatched, answered, attended and resolved | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25 | Pass |
| BP08-AT-02 | Incident location, people, staffed/available unit, resources, movement and arrival agree with canonical world/police records | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25 | Pass |
| BP08-AT-03 | Source lineage, current state and append-only incident history survive updates, close/reopen and idempotent replay | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 24 | Pass |

## 3. What the acceptance proves

### BP08-AT-01 — Call to response

The field-response acceptance now begins with a fictional `police_call` source. It progresses the incident through the BP12 state sequence from `RECEIVED` and triage/assessment through allocation, dispatch, responding, attendance and resolution. It exercises the BP11 authorised deployment writer and lifecycle, field activity, movement, arrival, unit return and resource/crew release.

The call source and incident are linked by stable source identity and an idempotency key. Replaying the incident/deployment operations does not create duplicate records.

### BP08-AT-02 — World integration

The test uses canonical SW-GEO-V1 identities rather than synthetic location strings:
- `SW-POI-004` — Police Headquarters (unit origin)
- `SW-POI-005` — Central General Hospital (incident location/arrival)
- `SWR-H10` and `SWR-H15` — canonical road identities used in movement checkpoints

It verifies the canonical entities exist, incident and deployment location references agree, the unit begins at its canonical base, and the active Patrol crew, supervisory eligibility, unit readiness and resource readiness support dispatch. Field-activity movement and arrival preserve the origin/destination sequence.

### BP08-AT-03 — Incident continuity

The incident-management acceptance verifies the police-call source link, canonical primary location, incident state history, idempotent intake, immutable event/location records, closure/reopen behaviour and current incident projection. The incident remains reconstructable from authoritative database records rather than transient screen state.

## 4. Source files and workflow evidence

- `tests/pkg001/incident_management_acceptance.sql`
- `tests/pkg001/bp10_field_activity_acceptance.sql`
- `db/proposals/0028_bp12_incident_management.sql`
- BP11 deployment and lifecycle proposals, including `0032_bp11_authorised_deployment_creation.sql` and `0094_bp11_deployment_unit_state_synchronisation.sql`
- Canonical geography acceptance: `tests/pkg001/geography_identity_map_acceptance.sql`

The consolidated evidence is PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), steps 24–26. Steps 24 and 25 passed; step 26 also passed the authorised field-activity read-model/table-ACL acceptance.

## 5. Limitations and next work

BP08 is verified against its three approved minimum acceptance tests. This does not claim that every future communications or dispatch enhancement is implemented. The workflow's later NPC-dispatch integration check and overall PKG-001 smoke check are separate project-wide checks and must pass before the overall workflow can be called green.

No production Neon changes were made. All evidence described here comes from disposable PostgreSQL CI.
