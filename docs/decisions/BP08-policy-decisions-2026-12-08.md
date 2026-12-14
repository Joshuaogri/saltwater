# BP08 policy decisions — 2026-12-08

**Authority:** User instruction in the Saltwater project conversation: "now complete bp 8. pls make all decisions." These are the selected project defaults for the existing BP08 specification. They resolve its section 18 open design choices without changing BP05–BP07 authority, creating people, changing the 44-blueprint canon or authorising production Neon writes.

**Status:** Decisions selected; implementation and acceptance remain separate and must still be demonstrated. This record is not a claim that BP08 is complete.

## Decisions

| # | Open decision | Adopted rule |
|---|---|---|
| 1 | Unit hierarchy, names and codes | Retain the existing 31 canonical unit profiles and stable IDs. BP05 remains authoritative for the hierarchy, approved names/codes, parent relationships and command posts. BP08 must not invent a new hierarchy or rename existing units. New units require BP05/BP44 approval and a stable new ID. |
| 2 | Establishment and staffing | Retain 480 authorised posts. The 500-person opening police cohort is not automatically assigned. The 20-person difference is an unposted central reserve until approved post/rank allocation exists; it is not 20 extra posts and cannot be rostered as operational capacity. A substantive assignment requires a vacant authorised post, BP06 active identity/service, BP07 appointment/rank fit, BP32 qualifications where required, and authorised approval. |
| 3 | Geographic remit | BP02 is the sole geography authority. Each operational beat/sector/facility coverage interval has exactly one primary accountable unit. Named support units may be attached as secondary responders. Specialist, command and support units may have citywide functional remit. No free-text or out-of-city jurisdiction. Boundary changes are versioned and effective-dated. |
| 4 | Command and succession | BP05 command posts and delegated authority are authoritative. No command is inferred from seniority, presence, roster position or unit membership. Acting command requires an explicit BP05-authorised appointment with scope, start, expiry and handover. Vacant/conflicted authority blocks approval and routes to the BP05 alternate. |
| 5 | Membership | One effective primary operational posting per person. Secondary membership requires explicit compatibility and workload validation. Attachments/task groups never replace home-unit primary membership. Post, rank, career appointment, unit membership, operational supervision and task command remain distinct. |
| 6 | Rank, qualifications and restrictions | Use BP07 substantive/acting appointment, BP31 restrictions, BP32 current qualifications, BP33 duty/leave/attendance and BP42 clearance/access. Requirements are task/function-specific. Missing, expired or stale mandatory evidence means not eligible; never infer qualification from unit membership or job title. |
| 7 | Temporary attachment | Every attachment has home unit, host unit, purpose, supervisor, scope, authority, start and end. Default maximum is 30 simulation days; one documented extension of up to 30 additional simulation days is permitted by the same or higher competent authority. Absolute maximum 60 simulation days, then mandatory return to home unit or a separately approved permanent transfer. Paused simulation time does not elapse. |
| 8 | Deployment priority and conflict | Incident commander controls objectives within the BP12 incident and delegated remit. Dispatch/response sequencing remains BP10/BP11. For competing non-incident demands, BP05 command authority decides and records priority, rationale, displaced task, risk and notifications. Emergency redeployment never silently cancels an existing task. |
| 9 | Readiness | No invented numeric readiness score. Use four explicit states: READY, DEGRADED, UNAVAILABLE, UNKNOWN. READY requires fresh, verified personnel, qualification, attendance/duty, resource and command inputs for the requested function. Missing/stale inputs produce UNKNOWN or DEGRADED, never READY. |
| 10 | Confidential units | Existence is concealed only where BP42 explicitly classifies the unit itself as existence-restricted. Otherwise unit existence may be visible while membership, assignment, function detail and location are separately access-filtered. Denials must not disclose protected existence where policy requires concealment. |
| 11 | Joint coverage | One primary lead unit per geographic responsibility interval. Additional units are typed support with defined scope, lead, start/end and handover. Joint lead is allowed only through an explicit approved arrangement naming decision precedence; conflicting exclusive claims are rejected. |
| 12 | External liaison | Liaison/secondment records do not create foreign jurisdiction or police powers. No Saltwater unit or person is deployed to exercise police authority outside the Saltwater city-state under BP08. External requests are handled as liaison referrals under BP05/BP33 and applicable canon. |
| 13 | Establishment/budget changes | BP05 approves organisational establishment and post ownership; BP34 budget approval is required wherever a post change has a budgetary consequence. BP08 cannot increase 480 posts or create funded capacity by roster/temporary attachment. Without required approval, proposed changes remain draft/rejected. |
| 14 | Status/event model | Keep immutable event history and effective simulation ticks. Membership and attachment states: proposed, approved, active, suspended, ended, expired, rejected. Deployment order states: proposed, awaiting_approval, authorised, issued, acknowledged, mobilising, active, paused, reassigned, stood_down, completed, cancelled, expired, rejected. Order authority/status is distinct from BP10/BP11/BP12 execution status. Only valid transitions are accepted; all writes are attributed, idempotent and auditable. |

| 15 | Unit hierarchy, rename, merger and split | BP05 owns organisation-component hierarchy and structural change approvals; BP44 owns canonical naming/history. BP08 never directly creates, renames, merges or splits unit identities. The current BP05 writer supports single-component rename/reparent/suspend/reactivate/close only; atomic merger/split is explicitly unsupported and must be rejected until a separately approved multi-component migration plan can preserve posts, memberships, deployments, coverage and history. Structural change must retain stable IDs/history and resolve all active BP08 deployments, attachments, geographic coverage, filled posts and published rosters before closure or transfer. |
| 16 | Emergency surge | Emergency redeployment is limited to a current incident/major-event authority. It must identify the objective, displaced task, risk assessment, accountable commander and review tick. It cannot silently cancel another deployment; at the review boundary it must be reaffirmed, stood down or replaced. No duration in days is converted to ticks without BP37's active calendar mapping. |
| 17 | Player preference versus organisational order | Player preference does not silently override law, approved command authority, an active incident command decision or an issued deployment order. A conflicting player instruction is refused with the reason; a replacement order must use the normal authorised proposal/approval path. |
| 18 | Case-support tasking | A case-support deployment must reference an active BP15 case and preserve the case's owner/authority. BP08 stores only the task reference and unit deployment history; it does not copy case evidence or assume investigative control. Until BP15 exposes a persistent case identity/state/owner interface, case-support tasking remains blocked from production use. |

## Roster policy

- BP08 owns police roster content and assignment; BP37 owns clock, recurrence and time execution; BP33 owns actual attendance and leave.
- Continuous 24-hour functions may use three 8-hour shifts (A/B/C) only when the unit's approved mandate requires continuous coverage and a BP37 calendar/rotation is configured. This is a roster design rule, not proof that any shift has been created or staffed.
- Non-continuous, specialist, administrative and command functions use explicit BP37-backed schedules; they are not presumed 24/7.
- A roster plan must identify its effective interval, unit, approving BP05 authority, shift instances, function-specific coverage slots and required staffing. Publication must fail closed when authority or required schedule data is missing.
- The Director publication workflow may assign only eligible NPCs to existing approved slots. It cannot create personnel, posts, qualifications, command authority or shift requirements. Unfilled slots remain visible as shortfalls.
- The opening 500 NPCs remain unallocated until an approved post/rank/qualification allocation is supplied by authoritative BP05/BP07/BP32 records. The 20-person reserve is not treated as available shift coverage.

## Required implementation order

1. Build a criterion-to-test matrix for UNIT-001–UNIT-040 and reuse existing tests/proposals.
2. Implement BP02-linked geographic coverage and the attachment lifecycle under the decisions above.
3. Implement controlled deployment-order commands and legal transitions, integrating BP10/BP11/BP12 without taking over their execution ownership.
4. Materialise approved roster configuration only from authoritative BP05/BP37 inputs; do not fabricate NPC assignments.
5. Add compact integrated positive/negative acceptance for all 40 original scenarios, including permission, temporal, idempotency, history rebuild and cross-owner boundaries.
6. Run the full disposable PostgreSQL acceptance workflow on `main`; reconcile dashboard/register only on a passing result.

## Explicit non-actions

No production Neon schema/migration/seed/import/write is authorised by this record. No new people, rank allocations, posts, shift requirements, unit names, geographic boundaries or command appointments are fabricated. No BP09 resource inventory is assumed. Existing proposals remain proposals until their own approved deployment process is used.
