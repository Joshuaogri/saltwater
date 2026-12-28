# BP43 evidence crosswalk — BP26 custody and detention

**Evidence ID:** BP43-BP26-CUSTODY-2026-12-28
**Owning division:** BP26 — Custody and Detention
**Evidence owner:** BP43 — Testing and Quality Assurance
**Repository:** `Joshuaogri/saltwater`, branch `main`
**Implementation commit at evidence review:** `cf9352ecf1f65785c8b8cbe7a288398bbd7f1811`
**Evidence disposition:** Reproducible focused suites and a physical BP39 restore are PASS within their stated scope. BP26 overall acceptance remains PARTIAL/BLOCKED; this document does not promote unverified criteria to PASS.

## 1. Evidence scope and method

This crosswalk maps the fixed 12 BP26 acceptance criteria to implementation and executed tests. It distinguishes unit/command integration, disposable PostgreSQL, physical backup/restore, and production read-only inspection. GitHub Actions runs are cited by exact run ID. Synthetic fixtures are used only in disposable CI; they are not canonical Saltwater production data.

Production write boundary: no production custody records were seeded and no new BP26 production migration was applied during this evidence cycle. Existing Neon installation was read-only inspected.

## 2. Reproducible execution evidence

| Evidence run | Scope | Result |
|---|---|---|
| [52287115778](https://github.com/Joshuaogri/saltwater/actions/runs/52287115778) | Integrated custody, booking, BP03/BP30, BP12, BP28/BP29, BP41 and control regressions | PASS — 64/64 |
| [52286803561](https://github.com/Joshuaogri/saltwater/actions/runs/52286803561) | Authoritative facility/cell profile resolver and fail-closed placement | PASS — 63/63 |
| [52287376305](https://github.com/Joshuaogri/saltwater/actions/runs/52287376305) | Trusted NPC Director handover decision port; accept/reject/redirect | PASS — 66/66 |
| [52288802989](https://github.com/Joshuaogri/saltwater/actions/runs/52288802989) | BP42-protected custody shift handover and incoming acceptance/rejection | PASS — 68/68 |
| [52287692358](https://github.com/Joshuaogri/saltwater/actions/runs/52287692358) | BP39 checkpoint capture, 14 technical gates, physical pg_dump/pg_restore, BP26 owner validation | PASS — checkpoint `1c4fa9b7-bf2b-4fc7-ae7c-bae20922e869`; 1 custody episode and 1 structured control validated |
| [52287061282](https://github.com/Joshuaogri/saltwater/actions/runs/52287061282) | Safeguarding escalation and supervisor-attributed review | PASS — 63/63 |

## 3. BP26 acceptance traceability

| BP26 criterion | BP43 evidence / implementation references | Evidence disposition |
|---|---|---|
| BP26-AT-01 — Custody episode | `runtime/player_interface.py`, `runtime/bp26_custody_store.py`; BP03 canonical-person and BP25 arrest/case ownership validation; run 52189622396 (24/24). | PASS within the live intake ownership boundary. |
| BP26-AT-02 — Handover decision | Staged OFFERED/ARRIVED/ACCEPTED controls; trusted NPC Director decision port; accepted/rejected/redirected outcomes; run 52287376305 (66/66). | PARTIAL — accepted/rejected/redirected decisions are tested; durable rejected/redirected offer records and production resolver composition remain. |
| BP26-AT-03 — Booking and identity | BP03-linked booking snapshot; `BOOKING_CORRECTION` requires the same canonical person and BP30 authority; run 52287115778 (64/64). | PARTIAL — identity correction is gated and audited; broader discrepancy-source reconciliation and production resolver provisioning remain. |
| BP26-AT-04 — Detention authority | `custody control AUTHORITY`; BP30 grant/action/scope/effective-window validation; run 52287115778 (64/64). | PARTIAL — runtime fail-closed gate is tested; production BP30 resolver provisioning and automatic expiry/suspension scheduling remain. |
| BP26-AT-05 — Custody clock and reviews | BP37 canonical world tick and pause integration; authority review deadlines; safeguarding escalation and supervisor review; runs 52287061282 and 52287115778. | PARTIAL — canonical time and pause-aware elapsed time are verified; automatic detention expiry/suspension scheduling remains. |
| BP26-AT-06 — Capacity and placement | `CustodyCellProfile`, authoritative profile resolver and person-specific placement requirements; fail-closed intake/transfer; run 52286803561 (63/63). | BLOCKED for production acceptance — production has no facility operational-state rows, cell registry or authoritative capacity/staffing/occupancy data. No operational facility/cell data was invented. |
| BP26-AT-07 — Risk and safeguarding | Structured safeguarding event, review deadline, due-state, escalation snapshot and supervisor-attributed review; run 52287061282 (63/63). | PARTIAL — escalation and supervisor review are tested; BP41 escalation notification and downstream follow-up remain. |
| BP26-AT-08 — Healthcare and welfare | Emergency healthcare controls route reference-only incidents to BP12; host-supplied authorization/credential port; run 52287115778 (64/64). | PARTIAL — runtime handoff is tested; production credentials, responder acknowledgement and outcome closure remain. |
| BP26-AT-09 — Communication and access | Access arrangement control and reference-only BP41 mailbox notice; run 52287115778 (64/64). | PARTIAL — notice handoff is tested; production recipient directory/authorization, visit execution and restriction lifecycle remain. |
| BP26-AT-10 — Property, incidents and movement | Property/movement controls; complaint/injury/force and emergency incident handoff to BP12; BP23 exhibit references; run 52287115778 (64/64). | PARTIAL — BP12 incident handoff is tested; production credentials/acknowledgement, incident closure and BP23 exhibit linkage remain. |
| BP26-AT-11 — Release and transfer | BP28 bail/release order adapter; `custody corrections-transfer` with trusted BP29 execution resolver and receiving acknowledgement; run 52287115778 (64/64). | PARTIAL — BP28/BP29 owner boundaries and command are tested; durable BP29 resolver provisioning and hospital/court-attendance transfers remain. |
| BP26-AT-12 — Handover, security and recovery | BP42 migration 0017 and BP39 migration 0001 installed in production; BP42 shift handover run 52288802989 (68/68); full disposable BP39 physical restore run 52287692358. | PARTIAL — disposable checkpoint/restore and BP42 shift handover pass; existing production checkpoint history is not yet qualified and BP43 review/approval remains. |

## 4. Production read-only evidence

Target: Neon project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`.

- Global migration version: 18.
- BP42 migration version: 17.
- BP39 schema migration: version 1 installed.
- BP26 custody contract: 1.
- Active BP26-purpose grants: 18.
- Custody records: 0.
- Database size at latest read-only audit: 157,810,688 bytes.
- Facility records and operational facility-state rows: 0.
- Police resource-facility profiles/readiness rows: 0.
- Existing production checkpoint manifests: 8; domain-record manifest rows: 0; business rows: 0. Those existing checkpoints are not accepted as a clean production BP26 recovery certification.

No production writes or custody-record seeds were performed for this crosswalk.

## 5. Defect and exception handling

- Safeguarding review command/parser mismatch was found by the focused suite, fixed, and rerun; the corrected custody suite passed 38/38 before later expansion.
- Custody incident command registration and control-record reference mapping were corrected after focused failures; the integrated BP12 suite passed 53/53.
- Shift handover actor attribution was corrected to distinguish outgoing and incoming actors; both accepted and rejected handover regressions passed in run 52288802989.
- The BP39 disposable fixture was updated to provide required upstream roles, schema ownership and pgcrypto prerequisite. The final physical restore test passed without writing to production.
- Production facility/cell data absence and production checkpoint baseline deficiencies are recorded as blockers, not waived exceptions.

## 6. Overall BP43 disposition

This is a scoped BP43 evidence crosswalk for BP26, not a BP43 programme-wide completion declaration. The BP26 test and restore evidence is reproducible, but BP26 remains PARTIAL/BLOCKED until the production facility/cell source, host-owned BP12/BP29/BP30/BP41 resolver provisioning, remaining transfer paths, production recovery checkpoint qualification, and BP43 review/approval are resolved.