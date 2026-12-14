# Saltwater implementation-first blueprint ledger

**Date opened:** 2026-12-05  
**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main` only  
**Authority:** Restored BP01–BP44 framework under SW-CANON-003 (2026-12-01)  
**Purpose:** Track implementation across the 44 active blueprints before the planned blueprint-by-blueprint acceptance campaign.  
**Status:** Initial evidence-based baseline; not a completion declaration.

## 1. Delivery order

1. Complete implementation across BP01–BP44 in dependency order, reusing existing code and interfaces.
2. Keep a narrow compile/smoke check where useful; defer the full acceptance campaign.
3. Maintain this ledger as implementation changes land.
4. Once implementation is complete, test each blueprint against its original active specification and acceptance IDs.
5. Finish with cross-blueprint, disposable PostgreSQL and whole-system verification.

This ledger does not replace the division specifications, acceptance catalogues, criterion matrices or test evidence. No criterion is passed merely because code exists. No canonical acceptance ID is removed or renumbered.

## 2. Important scope correction

SW-CANON-003 restored the original BP01–BP44 framework and superseded the temporary BP01–BP15 consolidation. The old consolidated work remains useful implementation evidence only after mapping to the original owner. In particular:

- Original BP06 = Police Personnel; BP07 = Career System; BP08 = Units and Deployment; BP09 = Police Resources.
- Former consolidated BP08 (patrol/communications/incidents) maps to original BP10 Patrol Operations, BP11 Emergency Communications and BP12 Incident Management.
- Former consolidated BP09 (crime model/generation) maps to original BP13 Crime Architecture and BP14 Crime Generation.
- Former consolidated BP10 Casework and Investigations maps primarily to original BP15–BP22.
- Former consolidated BP11 Evidence and Forensics maps to original BP23–BP24.
- Former consolidated BP12 Arrests and Custody maps to original BP25–BP26.
- Former consolidated BP13 Legal Proceedings maps to original BP27–BP29.
- Former consolidated BP14 Runtime and NPC Behaviour maps to original BP35–BP37 and relevant BP36 ownership.
- Former consolidated BP15 Interface, Records and Continuity maps to original BP38–BP44.

A legacy feature or test may support multiple original divisions, but each mapping must name the exact receiving criterion and preserve domain ownership.

## 3. Initial implementation ledger

Status meanings:
- **Implemented slice:** a bounded capability exists; this does not mean the full blueprint is implemented.
- **Partial:** material implementation exists, with documented missing lifecycle, integration or owner-side functionality.
- **Not started / not evidenced:** no reliable implementation evidence was found in the inspected active records; confirm against source before starting.
- **Acceptance deferred:** full criterion-by-criterion testing is intentionally postponed to the later test phase. Historical passing evidence remains recorded but is not repeated here.

| BP | Active blueprint | Initial implementation position | Known implementation work / guardrail |
|---|---|---|---|
| BP01 | Game Identity, Foundations and Governing Rules | **Substantial foundation implemented; full traceability partial.** | Canon, player command gateway, one-player/NPC boundary, hidden-truth trigger, runtime kernel, event intake and clock foundations exist. Complete hidden-truth non-leakage across every outward channel, NPC knowledge provenance, player-choice agency and final case-owned reveal integration. Do not reopen settled canon. |
| BP02 | Sovereign City-State and Geographical Architecture | **Implementation/acceptance recorded complete for the 37-criterion baseline.** | Preserve canonical geography, map and spatial identity. Maintain package/cache controls; do not rebuild geography for unrelated changes. Any remaining presentation or operational interface is tracked as a bounded follow-on, not a reason to recreate the accepted base. |
| BP03 | Population and Individual Simulation | **Partial; not production-ready.** | Population identity/cap, naming and source foundations exist. Finish canonical geography/name-provenance bridge, relational residence/household materialisation, import packaging, NPC knowledge access firewall and BP37 schedule-claim recovery integration. Do not import to Neon without MB disclosure and explicit approval. |
| BP04 | Built World, Property, Businesses and Organisations | **48/48 criterion audit recorded passed; source breadth and ongoing operational controls remain separate.** | Preserve accepted property/business baseline. Continue required business naming reservation integration, source/property lifecycle and recurring validation controls only where current owner evidence shows a real gap. Do not reopen the 48 passed criteria without a demonstrated regression. |
| BP05 | Police Architecture | **Partial; core architecture verified.** | Preserve structure, hierarchy, command succession, controlled reorganisation, Chief lifecycle and effective-dated post ownership. Complete only remaining BP32 qualification, BP33 workforce, BP34 funded-post, BP31 standards, restricted-read/interagency and final traceability interfaces. Do not build duplicate finance/HR/qualification systems inside BP05 or fabricate appointments. |
| BP06 | Police Personnel | **Partial; personnel substrate and 500-person disposable cohort implemented.** | Complete service lifecycle transition matrix, dossier/read projections, service-number and supervision history, qualification interface and full PERS-001–030 mapping. Disposable cohort evidence is not a production seed or filled posts. |
| BP07 | Career System | **Partial; substantial career primitives implemented.** | Preserve career episode, rank/appointment history and controlled NPC post appointment/vacate/transfer primitives. Complete full CAREER-001–044 lifecycle, eligibility/qualification, temporal progression, NPC career progression and BP08 membership integration. Do not infer post occupancy from personnel dossiers. |
| BP08 | Units and Deployment | **Partial; 31 unit profiles, 480 authorised posts and several readiness/roster/deployment components exist.** | Complete original UNIT-001–040 reconciliation; shift/duty assignment, geographic coverage, temporary attachment writers/policy, NPC roster lifecycle and deployment/return continuity. Temporary attachment schema is proposal-only and has not been applied to Neon. Do not invent staffing or fill all vacancies. |
| BP09 | Police Resources | **Substantial resource/readiness slice exists; original RES acceptance not reconciled.** | Existing models, assets, allocations, requirements and readiness projection are reusable. Proposals 0155–0156 add controlled movement and issue/return custody; 0157 adds inspection and defect reporting; 0158 adds work orders, linked defect resolution and post-repair return-to-service acceptance; 0159 adds calibration records, tolerance checks, expiry status and a calibration gate on return-to-service; 0160 adds vehicle identity, usage, fuel/charge, roadworthiness and a non-authorising vehicle resource-readiness projection; 0161 adds controlled stock receipt/issue/reconciliation, lot expiry, FEFO and replenishment visibility; 0162 adds police facility-use occupancy, access, custodian and readiness records linked to canonical BP02/BP04 property references. Proposal 0163 adds controlled loss/theft/damage/recovery/write-off/disposal; 0164 adds traceable model/item/asset/lot recalls, quarantine and stock-issue blocking; 0165 adds evidence-backed campaign closure without automatic release. 0166 adds capacity-controlled digital licences, subscriptions and service entitlements with BP30/BP37 lifecycle control; 0167 adds immutable versioned model operating policies with approved inspection/maintenance intervals, service-life limits, qualification and task-scope requirements; 0168 expands model/stock-item recalls across all eligible assets/lots and freezes the target count so closure cannot omit affected records; 0169 adds time-bounded serialized-asset reservations with overlap prevention, BP30-controlled release/fulfilment and movement/issue blocking; 0170 adds staged serialized-asset receipt, discrepancy resolution, inspection/condition gates and acceptance into the asset register; 0171 requires immutable, BP30-authorised pre-registration inspection evidence, with the latest inspection required to pass before acceptance; 0172 adds staged bulk-stock receipt, immutable inspection and discrepancy evidence, rejection, and acceptance that alone posts on-hand quantity through the existing stock ledger. A database guard blocks positive stock-receipt events without a matching accepted staged receipt; inspection and discrepancy event types were corrected before application. 0173 adds BP30-authorised stock requests, FEFO reservations, competing-commitment protection, partial issue, queue visibility and release of unused commitments through the existing stock ledger. Proposal 0174 adds BP30-authorised request denial/cancellation, preserves partial issue history and releases unissued commitments without altering on-hand stock. Proposal 0179 adds immutable stocktake counts and separately authorised, stale-count-protected variance reconciliation through the canonical stock ledger. Proposal 0180 adds controlled external asset loans with agreement/custodian/scope/condition/term records, BP30-authorised return, append-only history and tick-derived overdue status; it blocks conflict with internal custody and reservations, marks assets unavailable during external custody and restores recorded location only on consistent return; it does not transfer ownership or certify returned condition. All twenty-five proposals (0155–0174 and 0179–0183) remain unapplied and untested. Proposal 0183 adds a shared exact-match digital-entitlement check and tick-aware capacity projection for BP10/BP11 and other consumers; it grants no access by itself and does not replace authentication, BP30 authority or operational approval. Proposal 0182 adds BP30-authorised tick-eligible external-loan due/overdue/senior-review escalation and a returned-asset disposition record that reuses the canonical BP09 inspection writer; it does not send notices or automatically restore serviceability. Remaining work: verify recall expansion and receipt-to-stock reconciliation during deferred testing (the latter is already implemented by 0161/0172; no duplicate writer), establish approved catalogue and policy values (none invented), complete RES-001–058 mapping, including reservation/issue fulfilment and substitute approval (proposal 0184) and shared-pool checkout (covered by 0156/0169; no duplicate writer); verify external-loan escalation/return-condition disposition (0182) and digital entitlement consumption integration (0183); reconcile inventory counts/variance against BP34 and BP30 authority; and finish BP10/BP11/BP34/BP42 interfaces. Proposal 0179 remains proposal-only and untested. Do not duplicate finance/procurement. |
| BP10 | Patrol Operations | **COMPLETE — implementation, integration, consolidated acceptance and verification passed.** | Original 0073–0080 field-activity lifecycle; 0175–0178 terminal/handover/pause/coverage plans; 0190–0195 coverage, contact/traffic, evidence-gated access connector, field reports/review and source-bounded external handoff are in the disposable PostgreSQL chain. Runtime composition connects BP37 scheduling to authoritative BP08/BP09/BP33 eligibility, active NPC service/career, selected-officer verified patrol qualification, durable BP10 activity execution and the accepted BP02 road graph/versioned travel policy. The stateful SQL fixture exercises distinct active outgoing/incoming NPC crews, Director handover acceptance and decline, source-responsibility preservation and checkpoint coverage variance. Field-report acceptance covers submit/replay/return/amend/independent review/history. Access-point mappings remain intentionally empty because no reviewed physical-entry/legal-access approval pair exists; unresolved access points fail closed. PAT matrix: 34 BP10-owned passes and 56 BP10-side interface passes; receiving divisions' downstream completion is not claimed. Fast feedback 47661493487 passed 7/7 jobs. Disposable PostgreSQL 47661287459 passed all 72 executed steps (2 conditional skips), including the live NPC reader query and consolidated BP10 SQL gate. Production Neon untouched. |
| BP11 | Emergency Communications | **Partial dispatch/call-response slice exists under former consolidated work.** | Map police-call intake, dispatch board, authorised deployment dispatch and acknowledgements to COM-001–120. Complete call-taking/communications lifecycle, channel/message handling and operator workflow where required by the original specification. |
| BP12 | Incident Management | **Partial incident service and chronology exist under former consolidated work.** | Map incident intake, triage, assessment, state transitions, source lineage, location history, dispatch/arrival mirrors and closure/reopen to IM-001–100. Complete original incident command, scene/handover and continuity requirements. |
| BP13 | Crime Architecture | **Not yet reconciled; crime model foundations exist under former consolidated work.** | Map catalogue/archetype, offence model and crime occurrence contracts to CA-001–100. Preserve separation of occurrence facts and hidden truth; do not treat BP14 generator tests as proof of BP13 completion. |
| BP14 | Crime Generation | **Partial generator and persistence foundation exists.** | Map deterministic occurrence generation, hidden-truth storage, NPC knowledge, atomic incident linkage and player-safe projections to CG-001–140. Complete autonomous generation integration and original acceptance coverage. |
| BP15 | Case Management | **Not yet evidenced as a complete implementation.** | Build the authoritative case record and lifecycle, linking existing BP12 incident and BP14 occurrence records. Preserve exact case ownership and avoid parallel incident or hidden-truth stores. |
| BP16 | Investigation | **Not started / no complete implementation evidenced.** | Implement investigative plan, leads, tasks, decisions and case progression using canonical case, person, location and evidence references. |
| BP17 | Victims and Witnesses | **Not started / no complete implementation evidenced.** | Implement case-linked victim/witness records, contact/participation and source-bounded knowledge; preserve privacy and NPC knowledge constraints. |
| BP18 | Suspects and Offenders | **Not started / no complete implementation evidenced.** | Implement case-linked suspect/offender status, links and history without exposing hidden truth or presuming guilt. |
| BP19 | Interviews and Interrogations | **Not started / no complete implementation evidenced.** | Implement interview planning, conduct, participants, statements, provenance and disclosure boundaries. |
| BP20 | Surveillance | **Not started / no complete implementation evidenced.** | Implement bounded, authorised surveillance tasks, observations, timelines and source provenance; no unnecessary real-world surveillance capability. |
| BP21 | Intelligence | **Not started / no complete implementation evidenced.** | Implement intelligence items, source grading, confidence, dissemination and case/person links with strict knowledge boundaries. |
| BP22 | Crime Scenes | **Not started / no complete implementation evidenced.** | Implement scene creation, access, examination, scene log and links to BP23 evidence and BP24 forensic requests. |
| BP23 | Evidence Management | **Not started / no complete implementation evidenced.** | Implement collection, packaging, continuity, custody, storage, transfer and disclosure links. This is a protected integrity-critical owner. |
| BP24 | Forensics | **Not started / no complete implementation evidenced.** | Implement examination requests, methods/results, analyst provenance, limitations and evidence/case linkage. |
| BP25 | Arrests and Warrants | **Not started / no complete implementation evidenced.** | Implement warrant application/authorisation/execution and arrest decision/grounds, actor, time and case/evidence links. |
| BP26 | Custody Management | **Not started / no complete implementation evidenced.** | Implement booking, custody events, detention review, safeguards, release/transfer and immutable custody chronology. |
| BP27 | Legal Processes | **Not started / no complete implementation evidenced.** | Implement charge/referral and legal-process records, disclosure and prosecution interface without creating a second playable jurisdiction. |
| BP28 | Courts and Outcomes | **Not started / no complete implementation evidenced.** | Implement hearings, pleas, decisions/verdicts, sentencing outcomes and appeal/review references as specified. |
| BP29 | Corrections | **Not started / no complete implementation evidenced.** | Implement the approved corrections/post-sentence scope and interfaces. Do not expand into an unnecessary prison-management simulation unless the active specification requires it. |
| BP30 | Department Governance | **Partial shared governance primitives exist; original owner implementation not reconciled.** | Map governance decisions, delegated authority and approvals to GOV criteria. Preserve existing BP30 decision authority used by other writers; complete governance lifecycle and original acceptance. |
| BP31 | Professional Standards | **Not started / owner-side implementation not evidenced.** | Implement complaints, misconduct matters, investigations, findings and authorised outcome references; integrate personnel consequences through BP06/BP07/BP33 rather than duplicate their records. |
| BP32 | Training and Development | **Not started / qualification consumer interfaces exist but owner system is not evidenced.** | Implement training, assessment, qualification award, validity, renewal, suspension/revocation and academy admission. Do not invent awards or exemptions. |
| BP33 | Human Resources | **Partial availability/attendance/work-rest/leave interfaces exist; full owner implementation not reconciled.** | Complete employment/working patterns, attendance, leave/absence, workforce reporting and effective-time reconciliation with BP06/BP07/BP08. |
| BP34 | Finance and Procurement | **Not started / no owner-side implementation evidenced.** | Implement only as specified, including budget/funded-post, commitment, procurement and financial transaction authority. BP05 consumes a funded reference; it must not create a duplicate finance ledger. |
| BP35 | Simulation Engine | **Bounded event-intake/dispatch slice implemented and verified; full engine partial.** | Preserve deterministic event processing and idempotency. Complete world/NPC simulation, replay, autonomous progression and integration with the single canonical runtime. |
| BP36 | Relationships and Social Context | **Not started / no complete owner implementation evidenced.** | Implement NPC relationships and social context only as needed for plausible behaviour, knowledge, motive and continuity. |
| BP37 | Time and Scheduling | **Partial clock/scheduling/calendar foundations exist.** | Preserve single world clock and pause/absence freeze. Complete recurrence, cancellation, scheduling claims, temporal recovery and NPC schedule integration. |
| BP38 | Records and Databases | **Partial foundation and naming/search interfaces exist.** | Complete canonical record/search contracts, domain ownership, migrations, database interfaces and record-level acceptance; avoid duplicate authoritative stores. |
| BP39 | Persistence and Recovery | **Partial checkpoint/recovery and backup/restore slices exist.** | Complete save/load, backup/restore, integrity verification, recovery continuity and post-restore reconciliation across domain records. |
| BP40 | Interface | **Partial text command/application interface exists.** | Complete trusted runtime integration, player-facing workflows, readable state/records, command routing and text-first continuity. Player remains the only human principal. |
| BP41 | Notifications and Reporting | **Not started / no complete owner implementation evidenced.** | Implement concise player alerts, reports and summaries using authorised player-safe projections; ensure hidden truth and restricted NPC information cannot leak. |
| BP42 | Security and Permissions | **Partial authorisation/session/audit and protected-read foundations exist.** | Complete original security catalogue, least-privilege access, player/NPC separation, session binding, audit, redaction and denial behaviour. Preserve unique security assertions. |
| BP43 | Testing and Quality Assurance | **Partial CI and acceptance infrastructure exists.** | Maintain build/fast feedback and disposable database workflow. During implementation defer full acceptance runs; later map and execute every original criterion with evidence. Keep release, recovery, security and integration gates distinct. |
| BP44 | Configuration and Change Control | **Partial naming/versioning/change-control foundation exists.** | Complete configuration/version history, migration governance, controlled changes, rollback and provenance needed to operate the game. Avoid administrative bureaucracy that does not support the simulation. |

## 4. Implementation rules for every next increment

- Work on `main` only. No feature branches or pull requests.
- Inspect existing code, proposals and commits before adding anything. Reuse authoritative interfaces; do not create duplicate stores, clocks, rosters, cases or ledgers.
- Implement in dependency order, but do not restart already completed blueprints.
- Treat all non-player characters as NPCs. Do not fabricate appointments, qualifications, staffing, attendance, assets or world events to satisfy a demonstration.
- Keep implementation and acceptance statuses separate. The acceptance campaign is deferred, but any historical passing evidence remains attributed to its exact source commit/run.
- Use disposable PostgreSQL for database implementation checks where a risky change requires validation. No production Neon write or import without a measured size in MB and explicit user approval.
- Keep fast feedback lightweight; do not repeatedly run long suites after every implementation increment. Never describe skipped or deferred tests as passed.

## 5. First implementation batches

1. **Foundation/dependency closeout:** resolve BP03 geography/name-provenance and population materialisation dependencies that block real BP06/BP07 operational records; close BP05 owner-interface contracts without adding duplicate BP05 systems.
2. **Personnel and operational staffing:** finish BP06 service lifecycle, BP07 career/appointment lifecycle, BP08 units/rosters/attachments/deployment, and BP09 resource lifecycle.
3. **Call-to-response:** complete BP10 patrol operations, BP11 communications and BP12 incident management using the existing field-activity/dispatch/incident slices.
4. **Crime-to-case:** finish BP13 crime architecture and BP14 generation, then implement BP15–BP24 casework, investigation, participants, suspects, interviews, surveillance, intelligence, scenes, evidence and forensics.
5. **Justice:** implement BP25–BP29 warrants/arrests, custody, legal processes, courts and corrections.
6. **Institutional and runtime support:** implement/complete BP30–BP37 governance, standards, training, HR, finance, engine, relationships and time/scheduling.
7. **Player continuity and control:** complete BP38–BP44 records, recovery, interface, reporting, security, QA and configuration/change control.

This order is dependency-aware; small upstream interface tasks may be completed when required by a downstream implementation, but the ledger must be updated rather than duplicating an existing owner.

## 6. First evidence refresh required

The baseline above combines the active 2026-12-02 completion dashboard with detailed 2026-12-01/04 implementation reconciliations. Some records are dated snapshots and may have advanced. Before declaring any item newly complete, fetch the current source file/commit and workflow evidence. This ledger is an initial working map, not a replacement for a fresh code-level audit.

## 7. Production status

No production Neon operation is authorised by this ledger. The production database remains outside implementation scope until the user is shown the exact proposed upload/import size in MB, baseline and projected storage impact, and explicitly approves that operation.


### BP09 latest implementation increment — substitute approval
Proposal `db/proposals/0184_bp09_stock_request_substitute_approval.sql` is committed on `main`. It adds BP30-authorised, append-only approval for one substitute item on a single-item stock request line, preserves the originally requested item, and permits the line to switch to the approved substitute only before reservation or issue. Existing BP09 reservation and issue writers remain the inventory fulfilment path. Receipt-to-stock reconciliation is already covered by proposals 0161/0172; no duplicate proposal was added. Both increments are proposal-only, unapplied to Neon and untested; acceptance testing remains deferred to the blueprint test phase.

### BP09 latest integration increment — BP11 vehicle dispatchability
Proposal `db/proposals/0185_bp11_bp09_vehicle_dispatch_readiness_gate.sql` is committed on `main`. It gates insertion of a BP11 deployment-vehicle reservation on BP09's canonical `vehicle_dispatch_readiness='resource_eligible'` projection. This closes the gap where BP11's original assignment writer checked allocation/serviceability but did not enforce inspection, roadworthiness, defects and energy readiness. BP09 remains the readiness-policy owner; BP11 remains the deployment owner. Proposal-only, unapplied to Neon and untested; acceptance testing remains deferred.

### BP09/BP10 integration increment — mobile-patrol vehicle revalidation
Proposal `db/proposals/0186_bp10_mobile_patrol_vehicle_readiness.sql` adds a BP10 task-boundary guard that reuses BP09's canonical `vehicle_dispatch_readiness` projection. A `mobile_patrol` must have at least one vehicle reserved to its BP08 deployment and currently `resource_eligible` at activity start and arrival. Foot patrol and other activity types are not globally vehicle-gated. This is a command-time snapshot, not a future readiness forecast; later dispatch-time revalidation remains outstanding. Proposal-only, unapplied to Neon and untested. No production Neon write was made.


### BP11 latest integration increment — dispatch-time vehicle readiness
Proposal `db/proposals/0187_bp11_dispatch_time_vehicle_readiness.sql` rechecks BP09 vehicle readiness when a BP11 deployment enters `mobilising` or `started`. If vehicles are reserved, at least one must still be assigned and `resource_eligible`; otherwise the transition is rejected. Deployments with no reserved vehicle remain valid for foot/non-vehicle response, and BP10 proposal 0186 separately requires a ready vehicle for mobile-patrol activity. The guard reuses BP09's readiness projection, adds no lock-order inversion, and does not create dispatch authority. Proposal-only, unapplied to Neon and untested. Deferred acceptance must validate event-trigger ordering, view cardinality, resource release chronology, permissions and concurrency. No production Neon write was made.


### BP10/BP11 status-freshness increment
The BP10 current-activity reader was already composed into the BP11 board, so no duplicate integration was created. Updated `runtime/bp11_dispatcher_console.py` to compare the activity's effective status tick (departure for `en_route`, arrival for `on_scene`) with the trusted BP37 tick reader and expose/display `status_age_ticks`. Invalid or future-dated status chronology is rejected. No arbitrary stale threshold is imposed; policy can later configure warning thresholds. Added two focused regression cases in `tests/pkg001/test_bp11_dispatcher_console.py`; not run because acceptance testing remains deferred until implementation is complete. No SQL/Neon writes.


### BP11 unit commitment visibility increment
The read-only dispatch board now derives and displays a commitment label from BP08's existing authorised `operational_status`: available, committed, deployed, restricted/unavailable, or unknown. This makes existing BP11 lifecycle commitments visible without duplicating deployment counts or treating staffing/resource readiness as availability. No migration or Neon write. Focused regression cases added; execution deferred until the planned blueprint acceptance phase.


### BP11 unit/deployment reconciliation increment
Updated proposal 0094 so same-unit deployment transitions are serialised and unit status is recomputed from all outstanding canonical deployment rows after each transition. An outstanding mobilising/active/paused deployment takes precedence as deployed; authorised/issued/acknowledged yields committed; only when no commitment remains may a deployment-controlled unit return to available. Independent unavailable/out-of-service/training/administrative states are preserved. The BP11 dispatch board now reads active deployment count/refs and derives commitment directly from deployment status, forcing displayed dispatch eligibility false while a commitment exists even if the unit-status event is stale. Proposed SQL and runtime code only; no Neon writes. Focused Python and SQL acceptance checks added/updated; execution deferred.


### BP09 completion work — 2026-12-06

- Added a consolidated disposable schema acceptance suite: `tests/pkg001/bp09_resource_lifecycle_acceptance.sql`.
- Added focused chain contracts: `tests/pkg001/test_bp09_lifecycle_chain_contract.py`, included in fast feedback.
- Fixed duplicate redeclaration of the canonical BP09 append-only resource-history guard in proposal 0170.
- Added proposal 0188, a governed extensible resource-category registry replacing the closed seven-value model category CHECK while preserving existing category codes.
- Tightened proposal 0183 so the digital-entitlement predicate only evaluates at the trusted current BP37 tick while the simulation is running and player-present.
- Corrected proposal 0185 SQL quoting and placed proposals 0186/0187 after their BP10 schema dependencies in disposable validation.
- Full disposable PostgreSQL validation has exposed and corrected three concrete defects (0170 duplicate function, 0188 repeated provenance key, 0185 comment quoting). The subsequent rerun was cancelled before completion; **no full BP09 acceptance pass is claimed**. No production Neon write has occurred.
- BP09 remains PARTIAL pending a successful complete disposable migration/acceptance run and closure of any behavioural gaps found by that run.


### BP09 completion verdict — 2026-12-06

- **Implementation:** complete for BP09-owned resource lifecycle in the repository.
- **Database chain:** additive event subject-reference migration 0098 plus resource proposals 0155–0174, 0179–0184, 0188 and 0189; BP10/BP11 integration proposals 0185–0187.
- **Key closures:** controlled movement/custody/inspection/repair/calibration/fleet/stock/facility/recall/receipt/request/reservation/loan/diversion/substitute workflows; extensible resource categories; trusted-tick entitlement checks; work-order cancellation without stock reversal; sanitisation and access-revocation evidence gate for data-bearing disposal.
- **Validation:** disposable PostgreSQL run 47589673737 passed all 69 steps; fast-feedback run 47589673755 passed all 6 jobs. BP09 inventory/readiness, lifecycle schema, and BP11 vehicle-readiness integration checks passed.
- **Test reduction:** RES-001–058 remain traceability scenarios covered by consolidated schema, service, SQL-contract and connected integration checks; no duplicated 58-test suite was added.
- **Production boundary:** no Neon production migration or data import was performed. Production installation is a separate release requiring exact MB sizing and explicit production-write approval.


## BP10 — Patrol Operations implementation increment (2026-12-06)

- Added deterministic BP02 road-graph route planning with mode access, closures, congestion/weather factors, sequential tick-based route legs and an authorised movement executor.
- Added NPC patrol opportunity scoring bounded by attendance, qualification, availability, resources, workload, commitments and known-information provenance; added a BP37 recurring schedule adapter with a durable BP10 executor contract.
- Added BP10 verified checkpoint coverage evidence SQL and BP42-authorised read integration; planned minutes are explicitly separate from verified checkpoint presence.
- Added focused tests for route planning, route progress/execution, NPC decisions/scheduling and coverage reader access.
- Disposable PostgreSQL run [47634224839](https://github.com/Joshuaogri/saltwater/actions/runs/47634224839) passed; fast-feedback run [47634224844](https://github.com/Joshuaogri/saltwater/actions/runs/47634224844) passed for the earlier route planner/coverage/NPC-decision increment.
- Latest fast-feedback run [47634945420](https://github.com/Joshuaogri/saltwater/actions/runs/47634945420) passed all 7 jobs, including compile, runtime orchestration, patrol operations, route execution and NPC scheduler tests.
- BP10 remains **PARTIAL** pending concrete NPC snapshot/executor composition, authoritative access-point-to-road-node connector, PAT-001–090 criterion-to-evidence reconciliation and consolidated division acceptance.
- No production Neon writes.


## BP10 follow-on implementation — 2026-12-06

- Added proposal 0193, a BP10-owned, evidence-gated access-point-to-road-node connector. It resolves only a BP02 access point and BP02 road node within the canonical operational geography release and only when the mapping is approved, physically verified, legally authorised and effective at the requested tick. Ambiguous, missing, stale or unverified mappings fail closed.
- Added runtime resolver runtime/bp10_access_node_connector.py, composed it into the dispatcher application, and added focused runtime tests plus disposable PostgreSQL fail-closed acceptance.
- Added the PAT-001–PAT-090 ownership/evidence matrix at docs/blueprint/divisions/BP-10-PAT-TRACEABILITY.md. All 90 scenarios now have explicit owner/interface mapping. This is traceability, not acceptance pass evidence.
- Updated the BP10 specification and project dashboard. BP10 remains PARTIAL.
- No production Neon write, migration, seed or import was performed. Proposal 0193 is applied only in the disposable PostgreSQL workflow.
- Remaining: concrete NPC authoritative input reader and durable activity executor using NPC-specific authority; reviewed connector mapping records and route-connectivity evidence; end-to-end shift handover, coverage variance and report/review acceptance; consolidated PAT execution.


## BP10 concrete NPC and canonical node integration — 2026-12-06

- Added runtime/bp10_npc_patrol_postgres.py. Its input reader consumes BP08 active deployment/membership and roster-assignment attendance evidence, BP33 verified presence, NPC-only active career/service identity, BP08 dispatch/qualification readiness, BP09 unit resource readiness and BP37 effective tick. It excludes player-bound identities.
- Added the durable NPC activity executor. It revalidates the eligibility snapshot in the same database transaction as the BP10 start_field_activity writer, uses the NPC person identity and a deterministic UUID/idempotency key, and never borrows the player credential.
- Composed register_authoritative_npc_patrol_schedule into the dispatcher application. It routes origins/checkpoints through the canonical BP02 node/access resolver before the deterministic route-feasibility provider.
- Extended the BP02 resolver to accept direct canonical road-node references or an approved, physically verified and legally authorised access-point mapping.
- Fast-feedback run 47637991605 passed all 7 jobs, including the authoritative NPC patrol tests. Follow-on run 47638048412 passed all 7 jobs, including canonical-node resolver tests.
- Disposable PostgreSQL run 47637924035 passed the BP10 connector installation and fail-closed acceptance steps, but the overall run later failed at the separate persisted officer-session integration step. Do not claim the entire PKG-001 run passed.
- PAT-001–PAT-090 ownership/evidence reconciliation remains in docs/blueprint/divisions/BP-10-PAT-TRACEABILITY.md.
- Remaining: supply the approved BP02 graph snapshot and travel-policy inputs to route feasibility; populate approved connector mappings from reviewed evidence; complete end-to-end shift handover, coverage variance and report/review; run consolidated PAT acceptance.
- Production Neon remains untouched.


## BP10 final acceptance reconciliation — 2026-12-06

- The BP02 graph reader verifies the accepted operational release and manifest; the versioned BP10 travel policy is composed into NPC route feasibility, and access-point references resolve only through approved physical/legal evidence.
- The BP37 NPC patrol schedule now uses the concrete BP08 deployment/member, BP33 attendance, active NPC career/service, BP08 unit capability/qualification readiness, the selected officer's own current verified qualification for the relevant patrol capability, and BP09 resource-readiness reader, then starts activities through the durable BP10 SQL writer with deterministic identity and idempotency. Player identities and player credentials are excluded. A live disposable-PostgreSQL test executes the authoritative reader SQL and confirms a read-only no-route decision does not create activity.
- The stateful BP10 disposable SQL acceptance exercises the Director-managed two-deployment handover with distinct active NPC crew, accepted and declined outcomes, coverage/checkpoint variance, and the activity lifecycle. Separate report/review and outbox acceptances are included in the consolidated gate.
- PAT-001–PAT-090 are reconciled as 34 BP10-owned passes and 56 BP10-side interface passes. The latter do not certify receiving divisions' downstream work. No unsupported access mapping is invented; unresolved access points remain unusable.
- Disposable PostgreSQL run 47660113216 passed all 72 executed steps, including the consolidated BP10 SQL gate. Corrected fast-feedback confirmation for the PAT matrix is pending.
- Production Neon remains untouched.


## BP10 final acceptance — COMPLETE (2026-12-06)

- Fast-feedback run [47661493487](https://github.com/Joshuaogri/saltwater/actions/runs/47661493487) passed all seven jobs.
- Disposable PostgreSQL run [47661287459](https://github.com/Joshuaogri/saltwater/actions/runs/47661287459) passed all 72 executed steps; two conditional steps were skipped. The real NPC eligibility-reader query and consolidated BP10 SQL gate passed.
- NPC scheduling is composed with the authoritative BP08 deployment/member and capability readiness, BP32 current individual qualification, BP33 verified attendance, BP09 resource readiness, BP37 tick scheduler, accepted BP02 road graph and versioned BP10 travel policy. The durable BP10 writer rechecks NPC eligibility and uses deterministic activity identity/idempotency; no player credential is used.
- The stateful activity acceptance verifies separate outgoing/incoming NPC crews, Director-managed handover acceptance, declined handover preserving outgoing responsibility, activity chronology and checkpoint coverage variance. Field-report and independent-review, access connector and cross-division outbox acceptance also passed.
- PAT-001–PAT-090 are reconciled: 34 BP10-owned passes and 56 BP10-side interface passes. Interface passes do not claim downstream completion by the receiving divisions.
- No access-point mapping is fabricated. Because no reviewed physical-entry/legal-access evidence pair exists, those access-point endpoints remain fail-closed; direct canonical BP02 road-node routing remains usable.
- **BP10 is COMPLETE.** Production Neon remains untouched; no production migration, seed, import or other production write was performed.

## 2026-12-10 implementation and focused-evidence update — BP28–BP44

This is a bounded status delta to the initial ledger above, not a repeat audit of BP01–BP27. It records the new compact player workflows and focused verification already committed on `main`.

| BP | Updated status | Evidence / boundary |
|---|---|---|
| BP28 | **COMPLETE — compact single-player gameplay** | Filed referral → hearing/material → verdict/order player workflow passed [48554122904](https://github.com/Joshuaogri/saltwater/actions/runs/48554122904). |
| BP29 | **COMPLETE — compact single-player gameplay** | BP28 sentence handoff, custody admission/community supervision, completion and exact court release order passed [48555978216](https://github.com/Joshuaogri/saltwater/actions/runs/48555978216). |
| BP30 | **COMPLETE — compact single-player gameplay** | NPC-led governance decision/status player workflow passed [48556359416](https://github.com/Joshuaogri/saltwater/actions/runs/48556359416). |
| BP31 | **COMPLETE — compact single-player gameplay** | Complaint/allegation/source/finding/outcome player workflow passed [48556931074](https://github.com/Joshuaogri/saltwater/actions/runs/48556931074). |
| BP32 | **COMPLETE — compact single-player gameplay** | Course/attendance/completion/assessment/qualification player workflow passed [48557408804](https://github.com/Joshuaogri/saltwater/actions/runs/48557408804). Completion, assessor, evidence and award authority references are retained. |
| BP33 | **COMPLETE — compact single-player gameplay** | Leave and attendance workflow passed [48557822018](https://github.com/Joshuaogri/saltwater/actions/runs/48557822018); only verified attendance is exposed as BP34 payroll input. |
| BP34 | **COMPLETE — compact single-player gameplay** | Budget, commitment and balanced journal workflow passed [48558137996](https://github.com/Joshuaogri/saltwater/actions/runs/48558137996). |
| BP35 | **COMPLETE — compact baseline** | Existing kernel, scheduler and Simulation Director suites passed [48558259529](https://github.com/Joshuaogri/saltwater/actions/runs/48558259529); no duplicate clock/coordinator created. |
| BP36 | **COMPLETE — compact social-context baseline** | Existing append-only social-context, BP42 authorization and disposable PostgreSQL evidence [48344527956](https://github.com/Joshuaogri/saltwater/actions/runs/48344527956). |
| BP37 | **COMPLETE — compact time/scheduling baseline** | Runtime/time/scheduling suite [48352945893](https://github.com/Joshuaogri/saltwater/actions/runs/48352945893) and pause-boundary PostgreSQL acceptance [48351891847](https://github.com/Joshuaogri/saltwater/actions/runs/48351891847). |
| BP38 | **PARTIAL — compact record contract VERIFIED** | Focused record-store tests passed [48558665712](https://github.com/Joshuaogri/saltwater/actions/runs/48558665712). Full 14-criterion records/database programme and production rollout remain open. |
| BP39 | **PARTIAL — compact recovery contract VERIFIED** | Recovery adapter tests passed [48558952406](https://github.com/Joshuaogri/saltwater/actions/runs/48558952406). Live backup/PITR/production restore remains open. |
| BP40 | **PARTIAL — compact interface VERIFIED** | Command/workspace/interface/safe-error tests passed [48559583590](https://github.com/Joshuaogri/saltwater/actions/runs/48559583590). Full criteria and universal BP42/accessibility coverage remain open. |
| BP41 | **PARTIAL — compact notification/report service VERIFIED** | Eleven focused tests passed [48559783768](https://github.com/Joshuaogri/saltwater/actions/runs/48559783768). Persistent queues/provider channels/full report catalogue remain open. |
| BP42 | **PARTIAL — compact game-access baseline VERIFIED** | Player/NPC Director game-access contract passed [48559951428](https://github.com/Joshuaogri/saltwater/actions/runs/48559951428). Full domain integration/durable policy administration remain open. |
| BP43 | **PARTIAL — compact QA evidence register VERIFIED** | QA register and evidence reconciliation passed [48560103184](https://github.com/Joshuaogri/saltwater/actions/runs/48560103184). Full programme remains open; design approval is pending. |
| BP44 | **PARTIAL — compact change-control baseline VERIFIED** | Change-control tests passed [48560237282](https://github.com/Joshuaogri/saltwater/actions/runs/48560237282). Full programme remains open; design approval is pending. |

All BP28–BP37 COMPLETE labels are explicitly limited to their compact playable/runtime baseline. BP38–BP44 remain PARTIAL at division level as stated above. No production Neon write, migration, seed, import or upload was performed. No Vercel operation was performed.
