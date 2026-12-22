# BP05 — Police Architecture Completion Audit

**Date:** 2026-11-30 (status reconciliation)  
**Branch:** `main`  
**Status:** BP05's 48-component organisational baseline, structural controls, NPC succession/acting command, handover, BP30 authority resolution and coordinated reorganisation are implemented. Chief lifecycle includes player-bound renewal responses, evidence-backed NPC renewal decisions, exact-final-tick scheduling, immutable term-bound selection cycles, frozen top-three substantive-rank shortlists, controlled interview records, player interview/appointment commands, accepted same-incumbent renewal appointments, rejected-renewal succession at the vacant boundary and mandatory-retirement precedence. Disposable PostgreSQL workflow [46479036642](https://github.com/Joshuaogri/saltwater/actions/runs/46479036642) passed all focused architecture, BP03 historical life/scope, coordinated graph multi-move/dependency-negative, mandatory-retirement succession, NPC policy/scheduler renewal, authenticated player command/scheduler renewal, rollback and concurrency steps. Full Python regression [46479036649](https://github.com/Joshuaogri/saltwater/actions/runs/46479036649) passed. BP05 remains PARTIAL pending the remaining cross-blueprint operational reconciliation. Production Neon remains unchanged.

## 1. Canonical structure verified

The approved BP05 baseline in `db/proposals/0023_bp05_police_architecture.sql` contains:

| Element | Authored count |
|---|---:|
| Saltwater Police Service department | 1 |
| Command portfolios | 4 |
| Divisions | 12 |
| Operational/support units | 31 |
| Organisational components | 48 |
| Parent reporting relationships | 47 |
| Substantive ranks | 9 |
| Position definitions | 24 |
| Authorised establishment posts | 500 |

All 500 posts are initially vacant. The proposal does not create personnel records or claim that 500 officers have been recruited. Recruit is a service standing, not a tenth substantive rank. Rank, position, post, authority and appointment remain separate concepts. The Chief of Police position accepts substantive ranks 1–9 and does not itself promote the appointee.

## 2. BP05-owned architecture work added

Proposal `db/proposals/0041_bp05_architecture_relationships_and_functional_coverage.sql` adds:

- effective-tick component and reporting-relationship snapshots;
- explicit relationship scope, authority, actor and reason fields;
- expanded typed links for line management, operational command, professional supervision, support, attachment, incident command, acting/succession and independent oversight;
- database rejection of overlapping duplicate typed relationships and circular administrative/command/line-management chains;
- an immutable organisational structure-change event ledger, including the initial establishment event;
- 16 functional-domain definitions and 16 accountable coverage records, each identifying an owner, operational performer, supervisor, escalation route and continuity plan;
- 499 post-level direct line-management links, giving every authorised post except the Chief position a named structural supervisor post; the links do not invent post occupants.
- explicit supporting-component links for shared functions.

The coverage map uses only the existing 48 components. It adds no divisions, units, posts, personnel or playable jurisdictions. Financial posting remains BP34-owned; personnel records remain BP06/BP33-owned; permissions remain BP42-owned; case/incident and evidence custody remain with their operational owners.

## 3. Acceptance evidence authored

- Existing baseline: `tests/pkg001/police_architecture_acceptance.sql`.
- New architecture controls: `tests/pkg001/bp05_architecture_controls_acceptance.sql`.
- Disposable PostgreSQL workflow: `.github/workflows/bp05-architecture-disposable.yml`, applying the exact disposable prerequisites and both BP05 acceptance suites independently of the longer PKG-001 benchmark. The full PKG-001 integration run [46201489992](https://github.com/Joshuaogri/saltwater/actions/runs/46201489992) has also completed its schema-application step (including proposal 0041 and both BP05 architecture SQL tests) and the separate BP05 Chief-selection test successfully. The overall PKG-001 job is still running its later 20,000-business-name reservation benchmark, so its overall conclusion is not yet available.
- Gemini evidence pack and push routing include the new BP05 proposal and tests.

The new test checks effective-time snapshots, all 16 function-owner mappings, supporting links, initial change provenance, cycle rejection, overlapping-relationship rejection, finite relationship validity, append-only change history, and preservation of the 500 vacant posts/no-personnel seed boundary.

**Disposable PostgreSQL acceptance passed:** [focused BP05 architecture workflow 46201490020](https://github.com/Joshuaogri/saltwater/actions/runs/46201490020) completed successfully on `main`. Both the canonical 48-component baseline test and the new temporal/function/post-reporting controls test completed successfully. The separate full PKG-001 workflow remains queued behind an older long-running business-name benchmark; BP05 has its own focused workflow so its acceptance is independently verified.

## 3A. Coordinated ownership and functional-responsibility reorganisation writer

Proposal `db/proposals/0062_bp05_coordinated_reorganisation_writer.sql` and migration `db/migrations/0068_bp05_coordinated_reorganisation_writer.sql` add the first controlled atomic reorganisation writer:

- `sw_police.apply_coordinated_organisation_reorganisation(...)` is SECURITY DEFINER with a fixed trusted search path; only `sw_game_command` may execute it, while direct ledger inserts remain unavailable to game roles.
- The writer locks the runtime singleton and a transaction advisory key, requires a running simulation/player-present state, and requires the effective tick to equal the committed world tick and advance the structure version.
- It validates BP30 `decision_authorises` against the approving actor, the `organisation_reorganisation` action, exact `police_service / SWPS-DEP-001` scope and effective tick.
- A canonical JSON manifest may contain position-definition transfers, individual authorised-post transfers and function-coverage replacements. Each transfer validates the expected prior owner and active destination. Position catalogue ownership and individual post ownership are resolved independently; a post retains its stable `position_id` and is not forced to move with the catalogue definition.
- Position and post transfers append to the 0065 ownership ledgers. Function coverage is cloned into a consecutive immutable version with new accountable owner, performer and supervisor, existing support rows are copied, and the 0066 supersession ledger selects the new version at the effective tick.
- The writer records one immutable structure-change event, a reorganisation header and SHA-256 manifest digest in the same transaction. Identical replay returns the original event; reuse of the idempotency key with different content fails. Any failure rolls back all writes.
- Disposable acceptance verifies wrong-actor rejection with no partial header, a combined position/post/function change, historical resolution immediately before and at the boundary, support-row preservation, idempotent replay, conflicting replay rejection, and role boundaries.

**Verification:** the full focused BP05 disposable PostgreSQL workflow [46290206076](https://github.com/Joshuaogri/saltwater/actions/runs/46290206076) passed all 23 steps on `main`, including the new coordinated reorganisation acceptance, existing BP05 suites, and the full BP07 NPC retirement positive path. The first test attempt exposed an extension-schema side effect; the final implementation uses a schema-qualified `public.digest` call without relocating pgcrypto, and the complete suite then passed. Production Neon remains unchanged; migration 0068 is source-only.

**Remaining scope:** the first ownership/function writer is extended by section 3B to component-parent, component-reporting and post-reporting changes. Full manifest dependency reconciliation, multiple simultaneous graph moves, omitted/duplicate dependency negative paths and the complete cross-blueprint matrix remain outstanding. Injected late-failure rollback and independent-session concurrency now pass in [BP05 workflow 46424397021](https://github.com/Joshuaogri/saltwater/actions/runs/46424397021). BP05 remains PARTIAL.

## 3B. Coordinated component hierarchy and reporting-graph transfers

Proposal `db/proposals/0069_bp05_coordinated_reporting_graph.sql` and migration `db/migrations/0069_bp05_coordinated_reporting_graph.sql` extend the 0062 writer manifest with:

- `component_parents`: expected current parent and proposed new parent for each component. The writer validates active components, stale-parent protection, root protection and the complete resulting parent graph for cycles. It creates a new immutable `organisation_component_version` tied to the same structure version; it never updates the old component version.
- `reporting_relationships`: explicit component-to-component relationship replacement. The old link is ended through the existing append-only `reporting_relationship_termination` ledger and a new typed, scoped and provenance-bearing link supersedes it.
- `post_reporting_relationships`: explicit post-to-post relationship replacement. The old link is ended in a new append-only `position_reporting_relationship_termination` ledger and the replacement keeps the same subordinate post identity while changing the supervisor/relationship details as declared.
- `organisation_reorganisation_item`: one ordered immutable item ledger now records position-owner, post-owner, function-coverage, component-parent, component-reporting and post-reporting items under the single reorganisation header and effective tick.
- `position_reporting_at_tick(tick)`: a temporal reader resolves post-to-post relationships while excluding links terminated at or before the requested tick. The direct-line-manager unique index was replaced by trigger-enforced interval validation that understands the termination ledger, allowing a legitimate successor link without rewriting the old row.

All these changes run inside the same 0062 command transaction and share the BP30 decision, committed simulation tick, structure version, canonical event, manifest hash and idempotency key. A failed hierarchy or relationship operation rolls back the ownership/function changes already staged by that transaction.

**Acceptance:** the disposable test now combines position and post ownership transfers, function coverage supersession, one component reparent, one explicit component reporting-link replacement and one post-to-post reporting-link replacement. It checks historical resolution immediately before and at the effective tick, item-ledger completeness, replacement/termination records, BP30 actor rejection, authorised hierarchy-cycle rejection without a partial batch, idempotent replay, conflicting replay rejection and writer role boundaries. Full BP05 disposable workflow [46291419962](https://github.com/Joshuaogri/saltwater/actions/runs/46291419962) passed all steps on `main`, including the existing BP05 suites and BP07 NPC retirement positive path.

**Remaining:** the acceptance is not yet the full graph migration matrix. Multiple simultaneous component moves and deliberate duplicate/omitted-dependency rejection remain. Injected late-failure rollback and independent-session duplicate/competing writer acceptance now pass in [BP05 workflow 46424397021](https://github.com/Joshuaogri/saltwater/actions/runs/46424397021). The tested BP06/BP08/BP42 temporal readers have been integrated; remaining consumers still require audit before these transfers are considered operationally complete. BP05 remains PARTIAL; production Neon is unchanged and migration 0069 is source-only.

## 4. Remaining BP05 acceptance work

The following are genuine implementation gaps, not missing user design decisions:

| Requirement | Owner / dependency | Remaining work |
|---|---|---|
| Controlled structural changes and effective-dated reorganisation | BP05 / BP30 / BP44 | Proposal 0043 implements idempotent rename/reparent/suspend/reactivate/close commands, immutable version/event provenance, historical reporting-link termination and mandatory impact-manifest safeguards. the coordinated position/post/function writer now exists (section 5); the first component-parent and component/post reporting-link writer slice now exists (section 3B); multi-component graph dependency reconciliation, omitted/duplicate dependency negative paths and remaining temporal-reader audit remain open; late-failure rollback and independent-session concurrency acceptance now pass in BP05 workflow 46424397021 |
| Command succession and acting appointments | BP05 / BP06 / BP07 / BP30 | Proposal 0042 now resolves eligible direct-report successors by substantive rank then stable identity; records time-limited acting command authority, superior-post authorisation, powers/limits, handover, early termination and matching delegation closure. BP07 proposal 0044 supplies shared NPC career episodes; positive-path personnel fixtures cover rank eligibility, stable tie-break, authorising superior, acting appointment, overlap rejection, expiry and early handover. All suites passed in [focused BP05 disposable workflow 46203068324](https://github.com/Joshuaogri/saltwater/actions/runs/46203068324) |
| Post occupancy and exclusive appointment reconciliation | BP06 / BP07 | Use canonical personnel and career-post records; no duplicate occupancy or rank-to-position inference |
| Operational command and handover | BP08 / BP12 | Resolve task/incident command separately from permanent reporting lines; persist handovers and termination |
| Staffing and deployability reconciliation | BP06 / BP08 / BP09 / BP33 | Reconcile authorised, funded, filled, active, absent, deployable and on-duty measures without duplicate headcounts |
| Qualifications and academy eligibility | BP32 | Enforce role competence and age-35 inclusive admission boundary |
| Finance/procurement authority | BP30 / BP34 | Keep structural ownership separate from approval and financial posting authority |
| Complaints/standards independence | BP31 | Verify independent oversight and conflict/self-review restrictions |
| Information security and restricted records | BP42 | Enforce clearance, task-purpose and permission boundaries; rank/position alone grants no access |
| Paused-clock and event execution controls | BP35 / BP37 | Ensure structural/command events cannot execute while simulation time is paused |
| Service-year and Chief selection integration | BP06 / BP07 / BP05 | BP37-backed service-year reader, authoritative candidate snapshot adapter and append-only six-dimension interview-assessment storage are now present. The controlled Chief appointment writer is already implemented in `runtime/chief_appointment.py` and covered by `tests/pkg001/test_chief_appointment.py`; it atomically checks current eligibility, canonical vacant post, selection provenance and idempotency. Still required: player/NPC decision routing, NPC decision-policy integration, atomic accepted-renewal-to-next-term and rejection-to-vacancy/successor selection lifecycle, retirement-precedence integration, and full end-to-end acceptance. Exact final-tick offer scheduling now passes. Player-bound principal attribution and NPC personnel-identity accept/reject decision paths now have passing disposable PostgreSQL coverage in BP05 workflow 46422730297. |
| Historical audit and reconciliation | BP05 / BP38 / BP44 | Reconcile component versions, reporting relationships, post occupancy and structural events with reproducible evidence |

## 4A. Command succession implementation

Proposal `db/proposals/0042_bp05_command_succession_and_acting_command.sql` implements a data-driven non-Chief command continuity route. It uses active sworn personnel with a current substantive rank and current substantive post, draws candidates from the command post's occupied direct-report posts, applies the target position's rank range, orders by highest substantive rank and stable personnel identity, and requires the authoriser to occupy an active superior post in the same reporting chain. The Police Chief is excluded and remains governed by the special service-year/top-three selection process.

Acting command authority is an overlay on the officer's unchanged substantive post and rank. The immutable appointment records start/expected end, scope, delegated authorities, limitations, handover, authoriser, authority and source. Early termination appends an appointment event and a matching command-delegation termination event; query functions resolve both ledgers at a tick. No acting appointment or personnel is seeded in the vacant opening establishment. Tests are in `tests/pkg001/bp05_command_succession_acceptance.sql`. The suite passed in [focused BP05 disposable workflow 46202288387](https://github.com/Joshuaogri/saltwater/actions/runs/46202288387). The separate positive-path suite `tests/pkg001/bp05_command_succession_positive_path_acceptance.sql` creates five transaction-scoped NPC officers plus one non-police canonical person for supervision, establishes BP06 service records and BP07 NPC career/rank/post records, and verifies highest-rank selection, target-rank eligibility, stable UUID tie-break, authoriser validation, acting delegation, unchanged substantive rank/post, overlap rejection, natural expiry, early termination and idempotent replay. The complete focused suite passed in [workflow 46203068324](https://github.com/Joshuaogri/saltwater/actions/runs/46203068324).

BP05's substantive handover acceptance also exercises BP08 unit membership. Proposal `db/proposals/0048_bp08_effective_unit_membership.sql` replaces timeless per-post/per-person unique membership assumptions with effective-interval overlap guards, carries BP07 post appointment end ticks into unit membership and makes current readiness count memberships at the current simulation tick. This allows a substantive Branch Head successor to begin after the predecessor's appointment and unit membership end without duplicating active membership. Full focused BP05 CI is now green on commit `e62ff68e67116774a434e71dcb0c121e6167c4b8`; integrated PKG-001 validation on that earlier commit still failed at the BP08 membership constraint, so the BP08 correction must be verified in the next integrated run.

## 4G. BP42 command-role access boundary

Proposal `db/proposals/0050_bp05_command_authority_access_controls.sql` moves the organisational handover writer behind a narrow `SECURITY DEFINER` boundary with a fixed safe search path. Only `sw_game_command` receives EXECUTE on the writer; `sw_game_readonly` cannot execute it, and neither role receives direct SELECT/INSERT/UPDATE access to the handover ledger. The BP35 enqueue trigger also runs as a controlled definer and is not directly executable by game roles. Broad police-record read grants are deliberately withheld pending BP42 purpose- and scope-filtered read APIs. Focused BP05 privilege acceptance passed in [workflow 46208124395](https://github.com/Joshuaogri/saltwater/actions/runs/46208124395), including an idempotent replay executed under `sw_game_command`; integrated PKG-001 validation remains pending.

## 4F. BP35 effective-tick handover scheduling

Proposal `db/proposals/0049_bp05_handover_event_dispatch.sql` adds an after-insert bridge from the immutable BP05 handover ledger to BP35 `sw_runtime.event_work`. Each accepted handover queues one confidential `sw_police.organisation_command_handover_effective` work item due at its effective tick, with current committed tick as creation time and the canonical handover idempotency key. The acceptance fixture checks both acting and substantive handovers create one pending work item with the correct handler, version, due tick, creation tick and visibility. Focused BP05 disposable acceptance passed in [workflow 46207279193](https://github.com/Joshuaogri/saltwater/actions/runs/46207279193); integrated PKG-001 validation remains pending.

## 4E. Sequential substantive post occupancy dependency

The first substantive handover acceptance attempt exposed a BP07 lifecycle limitation: the post-appointment trigger treated `authorised_post.post_status='filled'` as a permanent blocker even when the prior appointment ended before a successor's effective tick. Proposal `db/proposals/0047_bp07_sequential_post_occupancy.sql` corrects this at the BP07 ownership boundary. It resolves occupancy at the requested tick, rejects overlapping appointment intervals, records the vacancy/fill timeline and allows a successor to be scheduled against a post whose current occupant has a recorded end before the successor's start. The BP05 acceptance fixture now covers both acting-to-acting and substantive-to-substantive command handovers. Focused disposable acceptance passed in [workflow 46207279193](https://github.com/Joshuaogri/saltwater/actions/runs/46207279193); integrated PKG-001 validation remains pending.

## 4D. Organisational command handover

Proposal `db/proposals/0046_bp05_organisational_command_handover.sql` introduces an append-only BP05 organisational command handover record and writer, independent of BP12 incident handover. It supports substantive-to-substantive, acting-to-acting and cross-type authority transitions at a specified simulation tick. The writer requires the outgoing officer's authority to be valid through the preceding tick, the incoming officer's authority to begin at the transfer tick, and an active substantive authoriser in the target post's superior chain. It requires a responsibility-transfer record, outgoing release acknowledgement and incoming acceptance acknowledgement; stores decision/action registers and provenance; creates a core simulation event; and supports idempotent replay and historical resolution by post/tick. Chief selection remains on its dedicated service-year/top-three interview route and is excluded from ordinary handover.

The positive-path NPC acceptance fixture now creates a future-effective Chief Inspector promotion for candidate4, changes candidate1's substantive rank effective at tick 10, ends candidate1's acting authority at tick 10, appoints candidate4 as successor from tick 10, and records the accepted organisational handover. It checks that no handover is visible at tick 9, the incoming officer resolves at tick 10, idempotent replay returns the original record, missing acknowledgements are rejected and a non-superior authoriser is rejected. Focused BP05 disposable acceptance passed in [workflow 46207279193](https://github.com/Joshuaogri/saltwater/actions/runs/46207279193). Integrated PKG-001 validation [46207279171](https://github.com/Joshuaogri/saltwater/actions/runs/46207279171) is pending; its predecessor run has passed BP05/BP07/BP08/BP09/BP11/BP12 acceptance and is exercising the BP04 20,000-name benchmark.

## 4C. Historical command-authority resolution

Proposal `db/proposals/0045_bp05_historical_command_authority_resolution.sql` introduces `personnel_service_at_tick` and `command_succession_candidates_at_tick`. The existing `command_succession_candidates` entry point now delegates to the historical resolver, preserving callers while changing its evidence source. Candidate selection resolves the service state from BP06 service events and resolves BP07 career status, substantive rank and substantive post occupancy at the requested tick; direct line-management relationships are also checked against their effective interval. Acting-command appointment validation now checks the acting officer's source appointment and the authorising superior's post/service at the appointment tick. It no longer relies on `personnel_service_current` or `career_current_rank` for historical decisions.

The positive-path acceptance fixture now gives candidate4 a substantive promotion effective at tick 10. It verifies that the candidate is excluded at tick 5 and included with the new rank at tick 10, while also exercising BP06 service resolution at the requested tick. The full focused BP05 disposable workflow passed in [workflow 46203979016](https://github.com/Joshuaogri/saltwater/actions/runs/46203979016). This is a focused historical rank/service/post/reporting resolver, not yet a complete historical life-status resolver: BP03's current life/scope projection is deliberately not reused as if it were historical evidence. A canonical BP03 temporal life/scope interface remains an integration dependency.

## 4B. Controlled structure-change implementation

Proposal `db/proposals/0043_bp05_controlled_structure_change_writer.sql` supplies an append-only, idempotent writer for single-component rename, reparent, suspend, reactivate and close actions. It records a new structure version, component version and structure-change event; old component reporting links are ended by a separate immutable termination event so historical queries remain accurate. Reporting-link integrity checks account for those terminations, allowing a valid new parent link without leaving the old parent active.

The writer requires an impact manifest explicitly confirming that open cases, assignments, resources and historical records are preserved. It blocks reparenting when a component has posts, positions or active children; suspension when active children, authorised posts or critical function ownership remain; and closure while children, posts, positions or critical function responsibilities remain. It does not auto-transfer cases, personnel, posts, resources or functional ownership. Tests in `tests/pkg001/bp05_structure_change_acceptance.sql` cover temporal rename, idempotent replay/conflict, parent-link replacement, unsafe operation rejection and impact-manifest enforcement. The suite passed in [focused BP05 disposable workflow 46202288387](https://github.com/Joshuaogri/saltwater/actions/runs/46202288387).

## 5. Completion gate

BP05 must not be labelled fully implemented merely because the 48-component chart exists. Full completion requires:

1. the 48-component/47-link/9-rank/24-position/500-vacant-post baseline to pass disposable PostgreSQL acceptance;
2. all 16 functional domains to have exactly one accountable owner and a documented performer, supervisor, escalation route and continuity plan;
3. temporal reporting and hierarchy-cycle controls to pass;
4. controlled structure-change and authority-resolution workflows to pass; non-Chief succession and acting-command controls are implemented in proposal 0042 and must pass disposable acceptance;
5. post/personnel/roster/resource/security/time interfaces to pass their integration tests;
6. Police Chief selection to consume authoritative BP06/BP07 records and persist the appointment without changing substantive rank or the 35-year retirement rule;
7. the complete BP05 acceptance matrix to have reproducible PASS evidence, with no unreported PARTIAL, BLOCKED or NOT VERIFIED criteria.

## 6. Database boundary

All work in this audit is repository source and disposable-test preparation. Production Neon has not been changed. No production migration, seed, import or upload has been run. Production upload/write amount: **0 MB**.


## 7. Latest organisational handover and access-control verification — 2026-11-29

The BP05 organisational command handover implementation is now included in disposable integration validation:

- Proposal `0046_bp05_organisational_command_handover.sql` records append-only substantive and acting command-post transitions, with effective-tick history, superior authorisation, release/acceptance acknowledgements, transferred responsibilities, outstanding actions, provenance and idempotent replay. It remains distinct from BP12 incident command handover.
- Proposal `0049_bp05_handover_event_dispatch.sql` schedules the confidential effective-tick BP35 event-work item; BP35 retains queue claiming, retries and completion.
- Proposal `0050_bp05_command_authority_access_controls.sql` restricts the handover writer to `sw_game_command` through a fixed-search-path SECURITY DEFINER entry point and withholds direct table access.
- Positive-path acceptance covers acting and substantive transitions, historical visibility before/at the effective tick, idempotency, missing acknowledgement rejection, non-superior authoriser rejection, BP35 event-work creation and command-role privilege boundaries.

**Focused BP05 acceptance:** [workflow 46208124395](https://github.com/Joshuaogri/saltwater/actions/runs/46208124395) — PASS.  
**Integrated PKG-001 disposable PostgreSQL validation:** [workflow 46208124392](https://github.com/Joshuaogri/saltwater/actions/runs/46208124392) — PASS. The integrated run applied proposal 0050 and passed the BP05 Chief-selection, succession, positive-path organisational handover, structure-change, BP08/BP09/BP11/BP12, BP37-02, BP04 naming benchmark, NPC dispatch integration and database smoke checks.

These passes validate repository migrations on disposable PostgreSQL only. They do not authorise or imply a production Neon migration.

### Remaining BP05 completion dependencies

1. BP06/BP07 must provide a canonical service-year calculation from the BP37 temporal configuration and service-credit history; a tick must never be assumed to equal a year.
2. The six Chief interview dimensions need authoritative, attributable assessment records. The current pure selector and unit tests do not load candidate records from PostgreSQL or persist the Chief appointment.
3. BP03 needs a historical life/scope-at-tick interface before BP05 can claim complete historical candidate eligibility.
4. BP42 must provide purpose- and scope-filtered read APIs; this work intentionally does not grant broad personnel or command-history reads.
5. Complex multi-component reorganisation, full concurrent-change and paused-clock acceptance, and the complete BP05 acceptance matrix remain open.

**Current status: PARTIAL —** baseline, temporal structure controls, NPC succession/acting authority, organisational command handover, effective-tick BP35 dispatch, and narrow command-role write access have passed focused and integrated disposable acceptance. Chief-selection data/appointment integration and the named cross-blueprint interfaces remain incomplete.

Production Neon remains unchanged; production upload/write amount: **0 MB**.

## 8. Current BP05 status and five-year Chief tenure — 2026-11-29

The implementation state has advanced beyond the earlier dependency notes above:

- **Service-year input:** BP07 now reads service history against the active BP37 temporal configuration. The BP05 bridge derives the 35→30 service-year cohort from verified BP07 readings and refuses unresolved service histories. The structured BP07 service-credit ledger is now present; because no complete credit-calculation policy has been approved, applicable adjudications correctly leave service-year readings unresolved rather than being silently applied.
- **Interview assessments:** proposal 0052 / migration 0058 persist immutable six-dimension Chief interview assessments. PostgresChiefSelectionStore reads the candidate/rank/service-number snapshot and assessments at a committed tick and delegates to the deterministic top-three substantive-rank selector. Python regression covers the store and selection bridge.
- **Still missing in Chief lifecycle:** player/NPC decision routing, automated NPC decision policy, creation of the accepted successor term/appointment, rejection-to-vacancy and ordinary top-three selection transition, and retirement-precedence integration. Exact final-tick offer scheduling is now implemented and tested. Initial appointment/term creation and the controlled lifecycle writer exist; player-bound and unbound-NPC decision acceptance now pass in BP05 workflow 46422730297. The five-year renewable rule remains binding canon in BP-05 section 6.6 and the NPC operating contract.
- **Historical eligibility:** a canonical BP03 historical life/scope-at-tick reader is still required for complete historical candidate eligibility.
- **Security:** BP42 purpose- and scope-filtered read APIs are still required; broad direct access remains intentionally withheld.
- **Structure/change acceptance:** coordinated post/position/function migration and injected rollback plus independent-session duplicate/competing request concurrency now pass focused disposable acceptance. Complex dependency-negative-path coverage, paused-clock/event-execution acceptance, and the complete BP05 acceptance matrix remain outstanding.
- **Other interfaces:** finish and prove the BP05 integration contracts with BP06/BP07 personnel/post occupancy, BP08 roster/unit deployment, BP09 resource readiness, BP30 authority/governance, BP31 independence, BP32 academy eligibility, BP33 staffing, BP35/BP37 time/event execution, BP38/BP44 audit/reconciliation as applicable.

**Current status: PARTIAL — not complete.** The police architecture itself exists and the structural baseline is accepted. The remaining work is to make the whole organisation and its Chief office operate end-to-end under the simulation clock, authoritative personnel records, security boundaries and lifecycle rules.

**Latest verification:** BP05/BP07 disposable PostgreSQL acceptance passed in [run 46270813423](https://github.com/Joshuaogri/saltwater/actions/runs/46270813423); the full Python regression passed in [run 46270813395](https://github.com/Joshuaogri/saltwater/actions/runs/46270813395). The read-only Neon migration inventory passed in [run 46270718584](https://github.com/Joshuaogri/saltwater/actions/runs/46270718584). Production Neon remains unchanged; migrations 0057–0060 are pending and no production write was performed.


## Chief five-year term ledger foundation — 2026-11-29

Proposal 0055 and migration 0061 add immutable term records, exact half-open tick boundaries, BP37 configuration provenance, canonical Chief-post/appointment linkage, sequential term numbering, explicit renewal lineage for same-incumbent consecutive terms, overlap rejection, append-only renewal/terminal events and a current-tick status view. Renewal offers and decisions must occur on the term's final tick. A new Chief selected after rejection is a new appointment, not a renewal lineage. Initial term creation is integrated atomically into `PostgresChiefAppointmentService`. Player-bound and unbound-NPC accept/reject decision attribution now have passing disposable acceptance. Remaining: player/NPC decision routing, NPC policy integration, renewal/rejection appointment lifecycle, retirement precedence, paused-clock and full cross-blueprint acceptance. Exact final-tick offer scheduling is implemented and tested. BP05 remains PARTIAL.


## Atomic initial Chief appointment and term creation — 2026-11-29

`PostgresChiefAppointmentService` now receives the BP37 temporal configuration store. It resolves the five-year anniversary using the active configured calendar, caps the exclusive term boundary at the BP07 verified 35-year retirement tick, locks the canonical runtime row and active calendar identity, and rejects a changed calendar before writes. The same transaction inserts the Chief appointment and immutable `chief_term` row, including the active temporal configuration identity/version and source event. Idempotent replay verifies the term exists and fails closed for a legacy appointment missing its term record. The composition root passes the shared temporal store. Unit tests cover atomic insertion and earlier retirement capping. CI is pending; no passing result is claimed yet. Remaining: lifecycle scheduler, renewal offer/decision writer, player/NPC decision provider, successor transition, retirement terminal event integration, and full acceptance matrix.


## Controlled Chief term lifecycle writer — 2026-11-29

Proposal 0056 and migration 0062 add `sw_police.record_chief_term_event`, a command-role-only SECURITY DEFINER writer. It locks the running runtime state, records lifecycle events at the committed tick, requires renewal offer/decision events on the term's final tick, requires retirement termination at the exclusive retirement boundary, supports earlier terminal service events, emits a canonical simulation event, and enforces source-reference plus idempotency-key replay consistency. The writer records supplied decisions only; it does not invent NPC policy or create successor appointments. Disposable acceptance now exercises player-bound incumbent acceptance/rejection, unbound-NPC acceptance, wrong-principal and personnel-UUID rejection, missing-offer rejection, exact replay and conflicting source/idempotency replay. BP05 workflow 46422730297 passed. Remaining: player/NPC decision routing, NPC policy integration, atomic acceptance-to-next-term/appointment and rejection-to-vacancy/successor selection, retirement terminal-event integration and full acceptance. The exact final-tick term registrar/handler is now wired into the player application and tested.


## General organisational lifecycle acceptance expansion — 2026-11-29

Expanded `tests/pkg001/bp05_structure_change_acceptance.sql` beyond rename/reparent and unsafe-change rejection. The disposable acceptance now also exercises effective-dated component suspension, reactivation under an active parent, and safe closure of a leaf component with no posts, positions, active children or critical function ownership. It verifies pre-change history, exact effective-tick status, and termination of the closed component's active administrative/command reporting link. This is test coverage only; it does not claim that coordinated multi-component reorganisation or post/position/function migration is implemented. CI verification is pending.


## Controlled structure-change writer security boundary — 2026-11-29

Added proposal `0057_bp05_structure_change_access_controls.sql` and migration `0063_bp05_structure_change_access_controls.sql`. The single-component organisational change entry point now runs as SECURITY DEFINER under a fixed search path, is executable only by `sw_game_command`, and is unavailable to PUBLIC and `sw_game_readonly`. Direct table writes remain withheld; trigger-only integrity helpers are not exposed as application entry points. Added a disposable ACL/security acceptance and wired it into the focused BP05 workflow. This secures the existing controlled writer; it does not yet implement coordinated multi-component reorganisation or validate every BP30 authority reference against a complete governance decision record. CI verification is pending.


**Disposable verification result — 2026-11-29:** BP05 architecture acceptance passed after the lifecycle and access-control additions in [run 46285347557](https://github.com/Joshuaogri/saltwater/actions/runs/46285347557), at commit `505b0ca566ce047251fda3e84ba0e1b4700e093c`. This includes the complete existing BP05 disposable sequence plus the new component lifecycle and structural-writer privilege tests. The full Python regression suite for the same commit is still running in [run 46285347617](https://github.com/Joshuaogri/saltwater/actions/runs/46285347617); no result is claimed yet.
 The full Saltwater Python regression suite also passed at the same source commit in [run 46285347617](https://github.com/Joshuaogri/saltwater/actions/runs/46285347617). Focused BP05 disposable acceptance and full Python regression are therefore both green for the tested implementation commit.


## 9. Structural change committed-tick and pause enforcement — 2026-11-29

Proposal `0058_bp05_structure_change_runtime_guard.sql` and migration `0064_bp05_structure_change_runtime_guard.sql` add a final-write trigger to `sw_police.structure_change_event`. It takes a row lock on `sw_runtime.state`, requires state code 2 (running) and `player_present=true`, and requires `NEW.effective_tick=world_tick`. The existing controlled writer performs component/version/reporting writes before this event insert; a failed trigger aborts the transaction, so no partial structure mutation survives. The guard is restricted as a trigger-only function with a fixed search path. The disposable structure acceptance now advances only one committed tick at a time and verifies future-tick rejection plus paused and player-absent rejection, including absence of corresponding lifecycle events.

**Scope:** this closes the pause/effective-time enforcement gap for the existing single-component structure-change writer. Coordinated multi-component post/position/function migration and BP30 governance-decision validation now exist. Injected late-failure rollback and independent-session concurrency acceptance pass in BP05 workflow 46424397021; full dependency-negative-path and cross-blueprint acceptance remain. BP05 remains **PARTIAL**. Production Neon remains unchanged; migration 0064 is source-only and has not been applied.


### Disposable acceptance result for section 9

The full focused BP05 architecture disposable workflow passed at source commit `6fc8cb7b16098f6a0bc329c8b0d7e3a75977554b`: [run 46286439167](https://github.com/Joshuaogri/saltwater/actions/runs/46286439167). The run applied the complete BP05 prerequisite/structural proposal sequence and passed the 48-component baseline, hierarchy/function controls, command succession, positive-path organisational handover, expanded structure-change runtime acceptance, Chief assessment/term contracts, structural writer ACL, and BP07 retirement contract/positive path. The full Saltwater Python regression suite also passed at the same commit in [run 46286439103](https://github.com/Joshuaogri/saltwater/actions/runs/46286439103). The structural acceptance fixture is wrapped in a rollback transaction so its synthetic clock/state changes cannot contaminate subsequent disposable suites. Production Neon remains unchanged.


## Coordinated multi-component reorganisation — schema and implementation contract (2026-11-29)

Source inspection confirms the existing single-component safeguards are correct and must not be bypassed. `position_definition.component_id` and `authorised_post.component_id` are stored on stable identity rows without a complete effective-dated ownership history. Functional coverage has effective tick fields, but its support-component records are tied to a coverage version. Directly updating position/post component columns would rewrite historical ownership; recreating identities would break BP06/BP07/BP08 references.

Added [the coordinated reorganisation implementation contract](BP05-coordinated-reorganisation-contract-2026-11-29.md). It defines the required append-only ownership ledgers, stable-identity/tick-aware views, atomic manifest writer, BP30 authority validation, downstream reader migration and disposable acceptance matrix. This is a design/source-contract milestone only: no multi-component writer or ownership migration is claimed implemented. Existing single-component reparent/suspend/close restrictions remain active. BP05 remains **PARTIAL**; production Neon remains unchanged.


## Stable-identity establishment ownership history foundation — 2026-11-29

Added proposal `0059_bp05_reorganisation_ownership_history.sql` and production-sequence migration `0065_bp05_reorganisation_ownership_history.sql`. The additive schema introduces an immutable reorganisation header plus append-only position-owner and authorised-post-owner transfer ledgers, preserving stable position/post identities and the original component columns. Tick-aware resolver functions return baseline ownership before the first transfer and the latest transfer at or before a requested tick; current-tick read views expose resolved ownership. Direct ledger writes are withheld from both game roles; read-only access is granted to the transfer history and resolver views. A disposable acceptance checks baseline coverage, resolver parity, append-only protections and grants. This is the ownership-history foundation only: there is not yet a transfer writer, batch manifest executor, BP30 authority validation, function-coverage transfer, or downstream reader migration. BP05 remains **PARTIAL**. Production Neon remains unchanged; migration 0065 is source-only.

**Verification:** the focused BP05 disposable workflow is queued at [run 46287796535](https://github.com/Joshuaogri/saltwater/actions/runs/46287796535); no pass is claimed until it completes.


## BP05 — immutable functional-coverage supersession and temporal reads (2026-11-29)

Proposal `0060` and migration `0066` add an append-only supersession ledger for police functional-coverage versions. A replacement must be the next version of the same function and begin at the exact supersession tick; an earlier coverage version remains unchanged for historical reads. Tick-aware resolver functions return the version and its linked support-component rows that apply at a requested tick, and a current-tick view follows the BP37 runtime clock. Direct ledger writes remain unavailable to both game roles; read-only temporal resolver access is granted. A disposable positive-path acceptance verifies the old version immediately before the boundary, the replacement at/after the boundary, support rows following the selected immutable version, and access controls. This is a history/read-model foundation only: the coordinated reorganisation command does not yet write these rows, BP30 governance authority validation is not implemented, and BP05 remains PARTIAL. Production Neon remains unchanged; migration 0066 is source-only.

**Verification:** focused BP05 disposable workflow [run 46288264079](https://github.com/Joshuaogri/saltwater/actions/runs/46288264079) passed. Source commits: proposal `250e8bd473b3f376b6acf0fb662b2e005d99c410`, migration `4c9bb04d14e46c227e47380410d37cd065934da0`, acceptance `baee1ac71635ca3577d83b655d285e51d388cd5c`, workflow `ab58c8cc726fd589823ec5785c976fd224a79b57`.


## BP30 authority records — BP05 governance-validation interface (2026-11-29)

Added proposal `0061` and migration `0067` as a narrow BP30 governance-record foundation consumed by the BP05 coordinated reorganisation writer. The additive `sw_governance` schema defines immutable authority grants, append-only grant suspension/reactivation/revocation events, immutable governance decisions, and a command-role-only `decision_authorises` resolver. Validation binds the approving actor, decision class/action, exact scope, effective tick, expiry and grant recipient/action/scope; suspended and revoked grants fail closed. Grant transitions advance effective time, and revocation is terminal. The disposable acceptance uses synthetic test-only grant/decision records and checks valid approval, wrong actor/action, pre-effective use, suspension, reactivation, revocation, terminal revocation and role boundaries. No fictional Saltwater authority grants or decisions have been seeded.

This is an authority-record/resolver foundation, not a complete BP30 governance runtime or a completed BP05 reorganisation writer. BP30 controlled record-creation workflows, initial canonically sourced grant setup, BP05 writer integration, manifest validation, position/post/function transfer execution, downstream reader migration and cross-blueprint acceptance remain. BP05 remains **PARTIAL**. Production Neon remains unchanged; migration 0067 is source-only.

**Verification:** focused BP05 disposable workflow [run 46288854072](https://github.com/Joshuaogri/saltwater/actions/runs/46288854072) passed. Source commits: proposal `269d0fdd39cd4a3a3fee9a2a4671eac41b3986dc`, migration `b07a2ef5a43867072e0abe263854cc422ba5fbb5`, acceptance `e56e436bfaec6c4147d4b0c6369a6c67e2fa2d97`.


## BP08 temporal post-ownership reader integration — 2026-11-29

Proposal and migration `0070_bp08_temporal_post_ownership_readers.sql` replace the remaining BP08 baseline-owner reads in three places:

- `unit_establishment` resolves each authorised post's owner at the committed BP37 world tick before counting authorised, vacant and filled posts.
- `unit_readiness` resolves the owning unit from each membership's post at the current tick, while preserving membership effective intervals and BP06 service-state eligibility.
- `create_unit_membership_from_post()` derives the unit from the post-owner resolver at the career appointment's effective tick, rather than reading the baseline component column.
- `PostgresNPCDispatchFactory.STAFF_SQL` resolves each active primary membership's unit at the committed tick, filters the membership and career-post appointment by their effective intervals, and does not use the stale stored `unit_id` as current ownership.

The BP05 coordinated-reorganisation acceptance checks the transfer of a Recruitment Unit post to the Performance Unit inside its rollback-scoped transaction and verifies that both unit establishment counts change at the effective tick. Its late-failure injection now proves all earlier writer writes roll back, and the independent-session concurrency suite proves idempotent duplicate handling and one-winner serialization. The separate BP08 acceptance checks all 31 unit rows, reconciles the 480 unit-authorised-post total to the resolved owner ledger, and inspects the three reader/writer definitions for resolver use.

**Verification:** BP05 architecture disposable workflow [run 46292488089](https://github.com/Joshuaogri/saltwater/actions/runs/46292488089) completed successfully; all 23 job steps passed at commit `8f898a53c07a6c131e6880907c967a80b8747103`. Python regression and migration-ledger checks are tracked separately. Production Neon remains unchanged; migration 0070 is source-only.

**Remaining downstream interfaces:** the tested BP06 personnel-supervision/post-reporting and BP42 purpose/scope-filtered readers have since been integrated with the temporal ownership/reporting resolvers; remaining consumers and the complete cross-blueprint matrix still require audit. BP05 remains **PARTIAL**.


## BP06 temporal personnel supervision and post-reporting integration — 2026-11-29

Proposal/migration `0071_bp06_temporal_personnel_reporting_readers.sql` add two read interfaces without conflating individual supervision authority with structural post reporting:

- `personnel_supervision_links_at_tick(p_tick)` resolves the existing BP06 person-to-person supervision ledger at the requested tick using its effective interval. This preserves the separate recruit-supervisor, line-supervisor, acting-supervisor, mentor and assessor relationship records.
- `personnel_reporting_at_tick(p_tick)` resolves BP05's `position_reporting_at_tick(p_tick)`, then joins each subordinate and supervisor authorised post to BP07 `career_post_appointment` and BP06 primary `personnel_service_engagement` intervals. It returns the personnel occupying the posts at that tick. A vacant supervisor post remains visible with a null supervisor personnel identifier; an unoccupied subordinate post does not appear as a person-to-person reporting row.
- `personnel_supervision_current` and `personnel_reporting_current` expose the two read APIs at the committed runtime tick.

Both functions are SECURITY DEFINER with fixed `pg_catalog,sw_police` search paths; PUBLIC execution is revoked and only `sw_game_readonly` and `sw_game_command` are granted execution. Current views are granted to those roles only. The acceptance checks direct-link effective intervals, structural post-to-person joins, current views, historical tick-zero resolution, duplicate rows and function ACL/security configuration.

**Verification:** BP05 disposable architecture workflow [run 46294096845](https://github.com/Joshuaogri/saltwater/actions/runs/46294096845) passed all 25 steps, including BP08 temporal ownership and the new BP06 temporal supervision/reporting acceptance. Full Python regression [run 46294091789](https://github.com/Joshuaogri/saltwater/actions/runs/46294091789) passed all 50 steps. Database migration-runner validation was still in progress at documentation time. Production Neon remains unchanged; migration 0071 is source-only.

**Remaining:** BP42 purpose/scope-filtered read interfaces have since been integrated for the tested consumers. Coordinated dependency reconciliation, multiple simultaneous graph changes and omitted/duplicate dependency negative paths remain. Concurrency serialization and injected late-failure rollback acceptance now pass in BP05 workflow 46424397021. BP05 remains **PARTIAL**.


## BP42 decision-scoped permission read integration — 2026-11-29

The first downstream BP42 read-scope integration is implemented in proposal/migration 0072. The PostgreSQL function `sw_auth.matching_permission_grants(session_id, action, resource, purpose, at)` derives principal and role context from a persisted session and returns only grants matching the request. It verifies active principal, active/unexpired session, active policy, action, exact purpose, exact resource or supported trailing-prefix wildcard, principal/principal-kind and role assignment. Grant and role revocations are evaluated at the requested security timestamp. Caller-supplied principal/role claims are not accepted.

`runtime/postgres_security.py` now uses this function through `PostgresGrantProvider.matching`; `runtime/security.py` supports decision-scoped grant providers while preserving in-memory compatibility and application-side explicit-deny/match checks. The SQL function is SECURITY DEFINER with fixed search path; PUBLIC/read-only execution is revoked; command role alone receives EXECUTE. Direct SELECT on the grant catalogue remains unavailable to game roles.

**Verification:** BP05 disposable architecture workflow [46294897511](https://github.com/Joshuaogri/saltwater/actions/runs/46294897511) passed all 26 steps, including BP08, BP06 and BP42 acceptance. Python regression [46294805306](https://github.com/Joshuaogri/saltwater/actions/runs/46294805306) passed all 50 steps. Production Neon remains unchanged; migration 0072 is source-only.

This is a narrow BP42 read-boundary implementation, not full BP42 completion. Field/record redaction, search/count/cache/export/notification/media controls, hidden-truth path coverage, permission lifecycle governance and the full acceptance matrix remain open. BP05 remains PARTIAL.


## BP42 — recipient-specific field redaction slice (2026-11-29)

Added `runtime/redaction.py` with an explicit field-access rule and `redact_record(...)` read-boundary helper. It returns only configured fields whose individual `read_field` authorization decision succeeds; unknown and unconfigured fields are omitted, explicit denies remain effective, each configured field is independently audited through the existing authorization service, invalid credentials return an empty result, and the source record is not mutated. The helper's contract requires the owning service to complete record-level authorization first and to call redaction before data enters any recipient-visible response, cache, queue, export, map, notification or media derivative.

Added `tests/pkg001/test_redaction.py` covering per-field allow/deny, omission of unknown fields, source immutability, invalid credentials, unsafe resource suffixes and malformed rule entries. Added the test to the main-branch Python regression workflow.

**Verification status:** GitHub Actions run [46301584314](https://github.com/Joshuaogri/saltwater/actions/runs/46301584314) was created for commit `4f389a1195a4cf4610068c9245e480171847adcf`; at the time of this note it was still pending, so no pass is claimed. This is a reusable field-redaction primitive, not proof that all owning services, search, counts, caches, exports, notifications, media and hidden-truth paths invoke it. BP42 and BP05 remain PARTIAL; production Neon is unchanged.


## BP42 — field-redaction hardening follow-up (2026-11-29)

The first regression [46301584314](https://github.com/Joshuaogri/saltwater/actions/runs/46301584314) identified a faulty test expectation: invalid credentials correctly produce audited per-field denials, so the expected audit count is three rather than zero. The corrected test now asserts both an empty recipient result and retained denial audit events. runtime/redaction.py now deep-copies authorized nested values, defaults field authorization to the request purpose unless explicitly overridden, and rejects unsafe suffix path segments. Added tests cover purpose fallback, nested mutation isolation and path traversal/absolute/backslash/empty-segment rejection.

Corrected full Python regression [46302450605](https://github.com/Joshuaogri/saltwater/actions/runs/46302450605) is pending; no pass is claimed. This remains a primitive and is not yet integrated into BP12 incident views or other downstream recipient surfaces. Production Neon remains unchanged; BP05 and BP42 remain PARTIAL.


**Verification update:** corrected full Python regression [46302450605](https://github.com/Joshuaogri/saltwater/actions/runs/46302450605) passed all 51 job steps on commit `1bdf199d85d7083ce3f88d1c663814863cd6fd95`. The result covers the hardened reusable primitive and its seven focused tests; it does not yet prove integration into BP12 or other read surfaces.


## BP42 — BP11 dispatch-board recipient-specific read integration (2026-11-29)

The BP11 dispatch board now applies the shared `runtime.redaction.py` helper to its incident queue and unit-readiness rows after the existing board-level authorization. Field-level authorization is independently scoped to each incident/unit and field. Regression tests confirm denied priority rationale, capability codes and dispatch eligibility are omitted, permitted fields remain visible, and a redacted eligibility field does not break the snapshot or count as eligible. Full Python regression [46303392683](https://github.com/Joshuaogri/saltwater/actions/runs/46303392683) passed all 49 job steps on commit `38aaa99d744c3ad6b9f9feb392425681a047bc48`. BP12 incident queue and inspection redaction separately passed [46302764704](https://github.com/Joshuaogri/saltwater/actions/runs/46302764704).

Two downstream service families now use field-level redaction. This is not the full BP42 security surface: remaining work includes other domain readers, search/count side channels, cache key and invalidation isolation, export filtering, notification/media derivatives, hidden-truth paths, service identities, audit review and full lifecycle governance. BP05 dependency reconciliation and remaining negative-path coverage remain outstanding; reorganisation concurrency and rollback acceptance now pass in BP05 workflow 46424397021. Production Neon remains unchanged; these are source/runtime/test changes only. BP05 and BP42 remain PARTIAL.

## BP42 — BP09 resource-view field redaction integration (2026-11-29)

The BP09 resource service now applies the shared field-redaction helper to `unit_readiness` and `unit_inventory` after its owning resource authorization. Field decisions use `bp09.resources.read_field` and are scoped to the unit, or unit plus resource model for inventory. Explicit allowlists cover readiness (`unit_id`, `resources_ready`, `requirement_count`, `satisfied_requirements`) and inventory (`resource_model_id`, `model_name`, `minimum_quantity`, `allocated_quantity`, `serviceable_quantity`).

Regression tests deny `satisfied_requirements` and `serviceable_quantity` independently while retaining permitted fields and checking denial audit events. Full Python regression [46303559311](https://github.com/Joshuaogri/saltwater/actions/runs/46303559311) passed on commit `6cd116fe951fb0364bdd4e92e8f0888b9e3378dd`.

BP11 dispatch-board, BP12 incident and BP09 resource reads now have service-specific field-redaction integrations. This remains partial BP42 coverage: other domain readers, search/count side channels, cache key/invalidation isolation, export filtering, notification/media derivatives, hidden-truth paths, service identities, audit review, lifecycle governance and full acceptance remain. BP05 remains PARTIAL pending broader dependency reconciliation, multi-change graph validation and omitted/duplicate dependency negative paths. Independent-session concurrency and injected late-failure rollback pass in BP05 workflow 46424397021. Production Neon remains unchanged.

## Integrated acceptance correction — NPC dispatch (2026-11-30)

PKG-001 run [46406099312](https://github.com/Joshuaogri/saltwater/actions/runs/46406099312) passed the BP05 selection/succession/structure steps and BP10 lifecycle plus authorised-read acceptance steps, but ultimately failed in the later NPC-dispatch integration test; the final database smoke step was skipped. The failure was specific: the NPC workforce loader included two disposable `SWP-TEST-*` personnel while the test's canonical eligible-personnel count excluded them. The loader was corrected on `main` in commit [`1231192`](https://github.com/Joshuaogri/saltwater/commit/1231192f9ec5fa68b9b662a003d1f14c57c22b2f) to exclude that reserved disposable-test namespace. A fresh integrated run is required before this correction can be called verified. Production Neon remains unchanged.


## BP05 — incumbent-bound Chief renewal decision attribution (2026-11-30)

Added `db/proposals/0081_bp05_chief_term_decision_actor_binding.sql`. The replacement lifecycle writer accepts renewal decisions only when `actor_ref` is the active player principal bound through immutable player identity records to the incumbent Chief's canonical person, or the incumbent's personnel UUID for an NPC who is not player-bound. Unrelated, malformed and cross-character decision actors are rejected. The focused BP05 disposable workflow applies the proposal after the original Chief term writer and checks the security guard. The expanded positive/negative decision acceptance suite passed in [workflow 46422730297](https://github.com/Joshuaogri/saltwater/actions/runs/46422730297), including player-bound acceptance/rejection, NPC acceptance, wrong-actor rejection, missing-offer rejection and replay/provenance controls. Remaining lifecycle work: player/NPC decision routing, NPC decision policy, atomic renewal appointment, rejection-to-vacancy/ordinary selection and mandatory-retirement precedence. Exact final-day offer scheduling is now implemented and tested. Production Neon remains unchanged.


## BP05 verification update — Chief renewal actor attribution (2026-11-30)
Proposal `0081_bp05_chief_term_decision_actor_binding.sql` replaces the Chief term lifecycle writer with an incumbent-bound actor check for renewal acceptance/rejection. The actor must be the active player principal whose immutable identity binding resolves to the incumbent Chief's canonical person, or the incumbent personnel UUID where no player binding exists. Other, malformed and cross-character actor references are rejected. The proposal applies successfully in the BP05 disposable architecture workflow [run 46414951369](https://github.com/Joshuaogri/saltwater/actions/runs/46414951369), which passed all steps. The first run exposed and led to correction of a duplicate function declaration; the final run verifies proposal application and the existing writer contract. **Direct positive/negative renewal-decision execution tests now pass** in [BP05 workflow 46422730297](https://github.com/Joshuaogri/saltwater/actions/runs/46422730297). Production Neon remains untouched.


## NPC renewal decision acceptance (2026-11-30)
The disposable BP05/BP07 positive-path fixture verifies unbound-NPC acceptance and idempotent replay. The expanded BP05 suite also verifies player-bound incumbent acceptance and rejection, different-principal and personnel-UUID rejection, missing-offer rejection and conflicting replay rejection. [BP05 workflow 46422730297](https://github.com/Joshuaogri/saltwater/actions/runs/46422730297) passed all steps. Player/NPC decision routing, NPC decision policy, next-term creation, rejection-to-vacancy/selection and retirement-precedence integration remain outstanding. Automatic final-tick offer scheduling is now implemented and tested. Production Neon remains untouched.

## BP05 acceptance status update — 2026-11-30

Three previously open acceptance groups now have passing disposable PostgreSQL evidence:

- **Chief renewal identity and decision execution:** player-bound incumbent acceptance/rejection, unbound-NPC acceptance, wrong principal/personnel UUID rejection, missing-offer rejection, exact replay and conflicting source/idempotency replay — [workflow 46422730297](https://github.com/Joshuaogri/saltwater/actions/runs/46422730297).
- **Coordinated reorganisation atomic rollback:** injected failure at the final function-coverage supersession write proves that the earlier structure, reorganisation, ownership, reporting, coverage and support writes do not persist — [workflow 46424397021](https://github.com/Joshuaogri/saltwater/actions/runs/46424397021).
- **Coordinated reorganisation multi-session concurrency:** independent PostgreSQL sessions issuing identical requests receive one canonical event and consistent ledger state; independent competing requests produce one committed winner and one expected loser without partial loser records — [workflow 46424397021](https://github.com/Joshuaogri/saltwater/actions/runs/46424397021).

These tests use only the workflow's disposable PostgreSQL 16 service. Production Neon remains unchanged. BP05 remains **PARTIAL**: final-day renewal scheduling, NPC decision policy, accepted renewal successor-term creation, rejection-to-vacancy and ordinary top-three selection, mandatory-retirement precedence, full dependency-negative-path coverage, historical BP03 life/scope eligibility and the complete cross-blueprint operational matrix remain open.

## BP05 final-tick Chief renewal offer scheduling update — 2026-11-30

`runtime/bp05_chief_term_scheduler.py` now registers every unresolved Chief term for an offer at its exact final tick (`ends_at_tick_exclusive - 1`) and dispatches through the separate `police_chief` schedule owner. The handler records the offer with the existing `record_chief_term_event` writer, uses a stable source/idempotency reference, skips already offered or terminal terms, and requests a same-tick retry on writer failure so the game clock does not pass the decision boundary. `RetirementTickCoordinator` now runs additional lifecycle registrars alongside BP07 retirement scheduling. `PostgresPlayerApplication` wires the handler and registrar into the live scheduler map; the composition test verifies both `police` and `police_chief` handlers are actually present.

Python unit and composition tests passed in [run 46425659389](https://github.com/Joshuaogri/saltwater/actions/runs/46425659389). The BP05 disposable PostgreSQL workflow passed in [run 46425659258](https://github.com/Joshuaogri/saltwater/actions/runs/46425659258), including an exact-final-tick schedule row with idempotent registration and a corresponding offer event. Commits: [7fe609f7](https://github.com/Joshuaogri/saltwater/commit/7fe609f72204d12717230f76943819839be32ed5) and [1beede51](https://github.com/Joshuaogri/saltwater/commit/1beede51241b34727b9c61fe506cbbc5ee6d8b01). Production Neon remains unchanged.

BP05 remains **PARTIAL**. Remaining Chief lifecycle work is player-controlled decision presentation/routing, NPC renewal decision policy, accepted renewal's next-term/appointment transaction, rejected renewal's vacancy and ordinary top-three selection transition, and mandatory-retirement precedence. The broader dependency-negative-path and cross-blueprint acceptance matrix also remains open.

## BP05 — player-controlled Chief renewal responses (2026-11-30)

The canonical player command catalogue now exposes `chief`, `chief status`, `chief accept` and `chief reject`. `PostgresPlayerChiefRenewalService` resolves a pending offer only through the authenticated player's immutable `identity_binding` to the incumbent person and active player principal. The response uses the bound principal UUID as actor and the existing controlled `record_chief_term_event` writer; no caller-supplied personnel/principal identity is accepted. Exact tick and prior-offer rules remain enforced by the database writer. Missing/ambiguous offers fail closed; failed writes are reported as retryable and do not invent a decision. Python service tests cover player-bound offer visibility, accept/reject event payloads, no-offer and ambiguity cases, invalid decisions and writer failure. Application composition and command grammar are covered in the Python regression suite, which passed [run 46429597377](https://github.com/Joshuaogri/saltwater/actions/runs/46429597377). Commits: [21725a20](https://github.com/Joshuaogri/saltwater/commit/21725a204b74189e7a324be18e54b8e4f2be2759), [08fa894a](https://github.com/Joshuaogri/saltwater/commit/08fa894afbd7f4248ac54ca106b8f6c37ca4019c), [4949b521](https://github.com/Joshuaogri/saltwater/commit/4949b5217c4f9b391af95031da382769c77eed48), [0830a86b](https://github.com/Joshuaogri/saltwater/commit/0830a86b3969da79597931676149e416daa54cda), and [bf997a83](https://github.com/Joshuaogri/saltwater/commit/bf997a835f52a3fab66ffe821906d3c6160c9161). Production Neon remains unchanged.

BP05 remains **PARTIAL**. The NPC renewal decision policy and automated NPC decision integration remain outstanding. Accepted renewal must still atomically create the successor term and preserve incumbent appointment continuity; rejection must atomically close the incumbent's term/appointment, vacate the Chief post, and trigger the ordinary three-highest-substantive-rank eligible-officer shortlist and interview/selection process. Mandatory-retirement precedence and full end-to-end player/NPC lifecycle acceptance remain open. No successor appointment or vacancy is fabricated by the player response service.


## BP05 verification update — NPC Chief renewal policy evidence gate (2026-11-30)

A repository-wide schema/runtime audit confirms that the NPC renewal event writer exists, but the authoritative inputs required for a believable NPC decision do not. BP06/BP07 supply service, career, rank, post and service-credit history; these are not incumbent performance reviews. The six-dimension `chief_interview_assessment` is scoped to candidate selection cycles and must not be repurposed as an incumbent review. No implemented BP31 final-finding/outcome store or persistent NPC career-intention record was found; the BP31 specification is still marked `DESIGNED_DRAFT` / `PENDING`. The evidence gap and required deterministic policy contract are documented in [BP05 NPC renewal policy evidence gate](BP05-NPC-renewal-policy-evidence-gate-2026-11-30.md).

This is not a reason to invent scores or random decisions. Next work is to establish sourced, immutable incumbent-review and NPC career-intention inputs, then implement a versioned deterministic evaluator. It must distinguish allegations from final findings, fail explicitly on missing/conflicting evidence, apply mandatory-retirement precedence and route only unbound NPC incumbents through the existing actor-bound lifecycle writer. Accepted-renewal successor creation and rejection-to-vacancy/selection remain separate atomic lifecycle gaps. **BP05 remains PARTIAL.** Production Neon remains unchanged.


## BP05 Chief succession lifecycle reconciliation — 2026-11-30

The previously open Chief succession lifecycle is now implemented in source/runtime and covered by focused Python and disposable PostgreSQL checks.

- **Selection cycle and frozen shortlist:** proposal `0084_bp05_chief_selection_cycle_and_assessment_writers.sql` adds an immutable cycle tied to the outgoing Chief term, a foreign key from interview assessments, controlled SECURITY DEFINER cycle/assessment writers, provenance and replay checks. The runtime derives BP07 service years, freezes the first eligible 35-to-30 cohort and its three highest substantive ranks, and uses the highest substantive-ranked serving officer below 30 years as the fallback. Acting rank does not change ordering.
- **Player interview and appointment:** the player command surface exposes `chief selection`, `chief interview <personnel-id> <six scores>` and `chief appoint`. The selection store reads only the frozen cycle and rejects missing, stale or out-of-shortlist assessments.
- **Rejected renewal:** player and NPC rejection schedule cycle opening at the next term's exclusive boundary, not on the outgoing term's final tick. This ensures the prior appointment has ended and the Chief post is vacant before the player interviews candidates and appoints a successor. Cycle IDs and assessment IDs are deterministic for safe retries.
- **Accepted renewal:** the appointment service verifies the prior accepted event, retains the incumbent and canonical post, and creates a contiguous next term/appointment with `renewal_of_term_id`. The scheduler registers it at the next exclusive boundary. The tick coordinator re-runs idempotent registrars after NPC decisions so an NPC acceptance can be scheduled before time advances.
- **Mandatory retirement:** the Chief term registrar suppresses a renewal offer when the term ends at the verified 35-year anniversary. BP07 retirement records the terminal Chief-term event and opens the succession cycle at the exclusive boundary. The cycle writer distinguishes the prior-tick rejected-renewal event from the exact-boundary retirement event.

**Verification:** full Python regression [46466735740](https://github.com/Joshuaogri/saltwater/actions/runs/46466735740) passed, including cycle selection, retry identity, accepted-renewal appointment, rejected-succession scheduler, exact-boundary retirement, and application composition tests. The focused disposable BP05 PostgreSQL workflow [46465130952](https://github.com/Joshuaogri/saltwater/actions/runs/46465130952) passed, including the updated selection-cycle writer contract. These are source and disposable-database validations only; production Neon was not changed.

**Remaining before BP05 completion:** add one integrated transaction/scheduler acceptance for player acceptance, NPC acceptance, player/NPC rejection-to-successor appointment, and mandatory-retirement succession; complete remaining graph dependency negative paths, historical BP03 life/scope eligibility and the full cross-blueprint operational matrix. Therefore BP05 remains **PARTIAL**, not complete.


### BP05 SQL writer row-level acceptance — 2026-11-30

The positive-path disposable acceptance fixture now creates a real outgoing Chief term, records a rejected renewal, advances to the exclusive vacancy boundary, and exercises the new cycle and interview writers against disposable database records. It verifies successful cycle creation and replay, source-reference conflict rejection, successful interview creation and replay, rejection of an assessment outside the frozen shortlist, rejection of changed replay content and out-of-range scores, and append-only update protection for both cycle and assessment rows.

- Disposable BP05 acceptance: [46468745964](https://github.com/Joshuaogri/saltwater/actions/runs/46468745964) — passed.
- Full Python regression: [46468746092](https://github.com/Joshuaogri/saltwater/actions/runs/46468746092) — passed.

Remaining BP05 acceptance work is separate-session concurrency for the new cycle/interview writers, one integrated end-to-end player/NPC lifecycle test across accepted renewal, rejected succession and mandatory retirement, and the wider dependency/negative-path and cross-blueprint completion matrix.


### BP05 cycle/interview writer concurrency acceptance — 2026-11-30

A dedicated disposable fixture now creates a real unbound NPC Chief term, records rejected renewal, advances to the vacant term boundary, and launches two independent PostgreSQL sessions concurrently against the same selection-cycle request and then the same interview-assessment request. Both sessions must return the same canonical cycle/assessment identity, and the database must contain exactly one cycle row, one assessment row, and one source event for each writer.

- Disposable BP05 architecture/concurrency workflow: [46469914346](https://github.com/Joshuaogri/saltwater/actions/runs/46469914346) — passed, including the new two-session cycle and assessment writer test.
- Full Python regression: [46469914248](https://github.com/Joshuaogri/saltwater/actions/runs/46469914248) — passed.

The remaining BP05 lifecycle gap is a single integrated end-to-end test spanning player and NPC acceptance, rejection-to-successor appointment, and mandatory-retirement succession, followed by the remaining cross-blueprint dependency and operational acceptance matrix.


### BP05 player/NPC lifecycle boundary integration — 2026-11-30

Added `tests/pkg001/test_bp05_chief_lifecycle_integration.py`. It composes the real tick coordinator, accepted-renewal and rejected-succession registrars, and their schedule handlers. Four scenarios pass: player acceptance before advancing, NPC acceptance produced during final-tick dispatch, player rejection, and NPC rejection produced during final-tick dispatch. In each case, the coordinator's second idempotent registrar pass schedules the appropriate next-boundary work; acceptance creates the next-term appointment at the boundary, while rejection opens succession only after the outgoing post is vacant.

Full Python regression [46470506032](https://github.com/Joshuaogri/saltwater/actions/runs/46470506032) passed. Disposable BP05 database/concurrency acceptance [46469914346](https://github.com/Joshuaogri/saltwater/actions/runs/46469914346) also passed, including two-session duplicate cycle and interview writer submissions.

**Still required for BP05 completion:** a transaction-level end-to-end acceptance that follows actual player/NPC decisions through real database appointment creation or successor selection/interview/appointment, plus mandatory-retirement handover in the same integrated lifecycle fixture; then finish the remaining cross-blueprint dependency and operational acceptance matrix.


### BP05 successor appointment and accepted-renewal lineage acceptance — 2026-11-30

The positive-path disposable fixture now exercises the full database-side Chief term lineage after a rejected renewal: it opens the successor cycle at the vacant boundary, records the selected candidate's interview, creates the successor's Chief appointment/term, records that incumbent's renewal offer and acceptance, advances to the next boundary, and creates the same-incumbent renewal appointment/term with `renewal_of_term_id`. The acceptance asserts the next term links to the accepted prior term and preserves the incumbent.

- BP05 disposable architecture acceptance [46471230292](https://github.com/Joshuaogri/saltwater/actions/runs/46471230292) — passed, including row-level cycle/interview writes, successor appointment, accepted renewal lineage and concurrent duplicate writer submissions.
- Full Python regression [46471230447](https://github.com/Joshuaogri/saltwater/actions/runs/46471230447) — passed, including the integrated player/NPC boundary routing scenarios.

**Remaining before BP05 completion:** one end-to-end runtime/database test that starts from authenticated player and NPC decisions and exercises the actual appointment/cycle services through the database in one lifecycle, including mandatory-retirement-to-successor appointment. Then complete the remaining BP03 life/scope eligibility, dependency negative paths and cross-blueprint operational matrix. BP05 remains **PARTIAL**.


## BP05 runtime/database lifecycle reconciliation — 2026-11-30

The focused BP05 disposable PostgreSQL workflow [46475201935](https://github.com/Joshuaogri/saltwater/actions/runs/46475201935) passed on the current `main` commit. It now runs two real runtime/database handover paths:

1. Rejected outgoing Chief term → frozen cycle and six-dimension interview → successor appointment/term → accepted same-incumbent renewal → contiguous next appointment/term with `renewal_of_term_id`.
2. Exact BP07 35-year Chief retirement → BP05 terminal-term event at the exclusive boundary → controlled below-30 fallback cycle and fresh interview → authenticated runtime selection/appointment service → successor Chief term and filled canonical post.

The earlier fixture-calendar failure was resolved by using complete BP37 payloads and giving the later Chief concurrency fixture its own ten-tick-year configuration. The organisational-concurrency fixture now advances beyond any prior Chief term's exclusive end boundary, avoiding overlapping test appointments. Full Python regression [46475201951](https://github.com/Joshuaogri/saltwater/actions/runs/46475201951) passed as well. No production Neon writes.

**Remaining before BP05 completion:** the current database E2E paths begin from fixture-recorded NPC lifecycle events; authenticated player command and NPC scheduler decisions are not yet composed all the way through the database appointment/cycle services in one E2E scenario. The BP03 historical life/scope-at-tick interface is also missing from BP05 candidate eligibility. Multi-item graph dependency and omitted/duplicate-dependency negative paths, downstream consumer reconciliation and the full cross-blueprint operational matrix remain open. BP05 remains PARTIAL.


### BP03 historical population eligibility now enforced in Chief succession — 2026-11-30

The new BP03 historical reader is now used at both controlled cycle creation and the final Chief selection read. Cycle creation refuses candidates without a historical BP03 row at the cycle tick, and refuses any candidate not both living and included in the Saltwater population. The runtime selection store repeats the same check immediately before choosing an appointee. The cycle concurrency and mandatory-retirement successor fixtures now represent their active candidates as included active police-service members. The disposable SQL/Python acceptance is pending; no production Neon writes.


### Coordinated graph multi-move and dependency-negative acceptance — 2026-11-30

The disposable reorganisation acceptance now submits simultaneous Recruitment and Academy component-parent moves in one atomic manifest and checks both before/after hierarchy and parent-reporting-link histories. It also injects a missing active parent-reporting dependency and verifies the coordinated writer rejects the move and rolls back the temporary termination, then submits a duplicate component-parent dependency and verifies rejection before any reorganisation ledger is persisted. This adds direct acceptance for multiple graph moves and the previously open omitted/duplicate dependency paths. Verification pending. Production Neon remains unchanged.


## BP05 historical eligibility and graph dependency verification — 2026-11-30

The focused disposable BP05 workflow [46477932627](https://github.com/Joshuaogri/saltwater/actions/runs/46477932627) passed on `main`. The BP03 historical reader was verified against a living/included state before a recorded death, the deceased/excluded transition at its exact tick, carry-forward at later ticks, missing-person history and role grants. The controlled BP05 cycle writer and runtime selection store both reject candidates without historical state or who are not living and included at the selection tick. Full Python regression [46477360009](https://github.com/Joshuaogri/saltwater/actions/runs/46477360009) passed, including deceased, out-of-scope and missing-history candidate tests.

The same BP05 workflow passed the expanded coordinated graph acceptance: two component-parent moves in one atomic manifest, both historical parent/reporting replacements, rejection of a parent move after its required active parent-reporting dependency is removed, and rejection of duplicate component-parent manifest entries without partial reorganisation rows. Existing late-failure rollback and independent-session duplicate/competing reorganisation concurrency checks also passed. The workflow also passed the two Chief runtime/database succession paths and the separate cycle/interview concurrency checks. No production Neon writes.

**Remaining before BP05 completion:** authenticated player command and NPC scheduler decisions still need to be composed through the database-backed decision, cycle/appointment services rather than relying on fixture-recorded decision events. The broader cross-blueprint operational matrix also remains: downstream staffing/deployability and operational-command consumers, BP31 independence, BP32 qualification, BP34 financial authority boundaries, BP35/BP37 paused-clock execution, BP38/BP44 audit and remaining BP42 read surfaces require explicit reconciliation and evidence. BP05 remains PARTIAL.


## Authenticated player and NPC Chief renewal E2E — 2026-11-30

The focused disposable BP05 workflow [46479036642](https://github.com/Joshuaogri/saltwater/actions/runs/46479036642) passed. The runtime/database E2E now composes the actual player application, Chief term scheduler, evidence-backed NPC review/intention writers, NPC renewal policy, next-boundary appointment scheduler and player command service:

1. Appoints the frozen-cycle successor.
2. Records six evidence-backed incumbent review dimensions (integrity/conduct remains unscored pending authoritative BP31 final findings) and an NPC intention to continue.
3. Advances the real runtime scheduler to the term's final tick; the NPC policy evaluates and records acceptance.
4. Advances to the exact exclusive boundary and verifies the same incumbent's next term was created automatically.
5. Binds the incumbent to an active player principal, advances to the next final tick, and confirms the player-facing `chief status` and `chief accept` commands expose and record the offer.
6. Verifies the player principal is the recorded decision actor and the real scheduler creates the next same-incumbent term at the boundary.

The workflow also retains the mandatory-retirement-to-successor appointment E2E, rejected-renewal succession E2E, graph dependency/rollback tests and concurrency fixtures. Full Python regression [46479036649](https://github.com/Joshuaogri/saltwater/actions/runs/46479036649) passed. No production Neon writes.

**Remaining before BP05 completion:** cross-blueprint operational reconciliation remains for downstream staffing/deployability and operational-command consumers; BP31 independence/final-finding interface; BP32 qualification evidence; BP34 financial authority boundaries; BP35/BP37 paused-clock and scheduled-event execution; BP38/BP44 audit and provenance consumers; and remaining BP42 read surfaces. BP05 remains PARTIAL.


## BP35/BP37 paused-clock Chief lifecycle verification — 2026-11-30

The focused disposable BP05 workflow [46480027092](https://github.com/Joshuaogri/saltwater/actions/runs/46480027092) passed the new paused-clock runtime/database test. The test uses the canonical runtime lifecycle transition to pause the game, verifies the world tick does not move, and confirms that BP05 term events, incumbent reviews, NPC intentions, NPC renewal evaluation, selection-cycle creation and interview assessment all reject writes while paused. The retirement tick coordinator also refuses to advance. The test then resumes the runtime and confirms it is running at the unchanged tick. Full Python regression [46480027291](https://github.com/Joshuaogri/saltwater/actions/runs/46480027291) passed. This closes the identified BP35/BP37 paused-clock execution gap for BP05 Chief lifecycle operations; no production Neon writes.

**Remaining before BP05 completion:** downstream staffing/deployability and operational-command consumers; BP31 independent professional-standards/final-finding interface; BP32 qualification evidence; BP34 financial authority boundaries; BP38/BP44 audit/provenance consumers; and remaining BP42 purpose-scoped read surfaces require explicit reconciliation. BP05 remains PARTIAL.


## BP42-scoped player Chief renewal boundary — 2026-11-30

Added migration `0074_bp05_player_renewal_command_boundary.sql` and proposal `0086_bp05_player_renewal_command_boundary.sql`. The SECURITY DEFINER `player_chief_renewal_offer(uuid)` reader exposes only a current-tick offer bound to the authenticated player's active principal. The `respond_to_player_chief_renewal(uuid,text)` command resolves the actor from `sw_player.identity_binding` and `sw_auth.principal`, locks the runtime row, checks the active offer, and writes through `record_chief_term_event`. Same-term replay returns the original `source_event_id` (canonical simulation event ID), not the separate Chief-term event row identifier. Both functions are executable by `sw_game_command` and unavailable to `sw_game_readonly`.

The player renewal runtime service no longer directly reads identity-binding, principal, Chief-term or lifecycle-event tables. The E2E verifies a different player cannot see or decide the offer, the bound player command accepts it, the principal is recorded as actor, and a same-term retry returns the same canonical event ID. Focused BP05 disposable workflow [46481840406](https://github.com/Joshuaogri/saltwater/actions/runs/46481840406) passed, as did Python regression [46481840451](https://github.com/Joshuaogri/saltwater/actions/runs/46481840451). No production Neon writes.

**Remaining before BP05 completion:** downstream staffing/deployability and operational-command consumers; BP31 independent professional-standards/final-finding interface; BP32 qualification evidence; BP34 financial authority boundaries; BP38/BP44 audit/provenance consumers; and the remaining BP42 purpose-scoped read surfaces require explicit reconciliation. BP05 remains PARTIAL.
