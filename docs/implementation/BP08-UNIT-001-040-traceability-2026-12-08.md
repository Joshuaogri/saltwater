# BP08 UNIT-001–UNIT-040 criterion-to-evidence matrix — 2026-12-08

**Authority:** Original BP08 specification, section 15. This matrix is an evidence inventory, not a pass report. "Implemented/tested slice" means the named source/test demonstrates part or all of the described behavior; it does not certify the full scenario or the complete disposable PostgreSQL chain. The disposable BP08 acceptance fixture can create 500 NPC personnel and 500 NPC career episodes for isolated tests, but the committed 500-candidate seed remains unmaterialised (no BP03 person IDs) and production has no opening personnel import. There are no approved rank/post allocations, 0 verified filled unit posts and no populated command incumbents. No staffing or deployment is invented to make a test pass.

## Opening personnel and post reconciliation

The BP05 establishment is 500 posts overall: 20 executive/command posts owned by BP05 and 480 unit posts in BP08. The 480 BP08 unit posts break down as 398 sworn/mixed posts and 82 civilian posts. The approved 500-person BP06 cohort breaks down as 418 sworn officers and 82 civilian employees. The category-consistent target is therefore 398 sworn appointments, 82 civilian appointments and 20 sworn reserve/unposted personnel. This reconciles all 500 people without creating posts or treating the BP05 executive posts as BP08 unit posts.

**Initial-opening allocation policy (no invented promotions):** Treat all 418 sworn officers as starting Constables and all 82 civilian employees at their approved civilian entry classifications. Place civilian employees only into the 82 civilian-designated posts for which their job classifications are valid. Place sworn Constables only into sworn/mixed posts whose position definitions explicitly permit Constable as the minimum substantive rank and whose capability requirements are met. The 20 remaining sworn officers are reserve/unposted. Posts requiring a substantive rank above Constable, an acting/command appointment, or an unverified BP32 qualification remain vacant at opening and are filled through normal gameplay progression. Therefore 398 sworn appointments is the maximum category allocation target, not permission to fill rank-incompatible posts; the initial actual filled-post count must be computed from authoritative position/rank/qualification data. The 480 authorised posts, 500 personnel and 20-person reserve reconcile arithmetically, but this does not prove 480 posts can all be occupied at opening.

**Materialisation remains blocked pending candidate-level evidence.** The committed 500-candidate seed has null person IDs and pending name reservations; the category allocation file assigns categories only. The disposable 500-person/500-career test fixture does not materialise the committed seed or establish production records. BP06 provisioner requires 500 existing BP03 person IDs. No opening substantive ranks are currently assigned. BP06's controlled initial-rank writer permits only Constable; higher ranks must follow BP07's policy-locked eligibility snapshot and manual promotion decision pathway. Several BP08 sworn/mixed positions require minimum substantive ranks above Constable, and specialist appointments additionally require verified BP32 qualifications. No candidate-to-post or reserve-person ID mapping is approved by this arithmetic alone. A deterministic seed-order assignment would be arbitrary and is expressly not treated as a valid allocation.

## Criterion matrix

| ID | Original scenario | Evidence status | Existing evidence / remaining boundary |
|---|---|---|---|
| UNIT-001 | Create valid unit with mandate and parent | **Partial** | The 31 canonical profiles are seeded and `0244` enforces meaningful type, mandate, prohibited-function and capability fields; hierarchy parent ownership remains BP05 and needs its own unit-boundary acceptance. |
| UNIT-002 | Create unit without mandate/type | **Implemented/tested slice** | `0244_bp08_unit_profile_integrity.sql` adds bounded non-empty checks for type, mandate, prohibited functions and capability codes; `bp08_unit_profile_integrity_acceptance.sql` verifies all 31 canonical profiles and constraints. |
| UNIT-003 | Parent-child cycle | **Implemented/tested slice** | BP05 `apply_organisation_component_change` has recursive ancestor-cycle rejection and reporting-relationship cycle guards. The new multi-node cycle case in `bp05_structure_change_acceptance.sql` attempts the reverse edge and asserts atomic rejection. |
| UNIT-004 | Unit has no staff | **Implemented/tested slice** | `unit_deployment_acceptance.sql` verifies 480 posts vacant, 0 filled, 31 unavailable and 0 staffing/dispatch eligible. |
| UNIT-005 | Unit has no commander | **Implemented/tested slice** | `bp08_unit_command_role_reconciliation_acceptance.sql` verifies 65 command posts (20 Branch Head, 45 Unit Supervisor) remain unfilled in the empty opening fixture. |
| UNIT-006 | Create approved establishment | **Implemented/tested slice** | `unit_deployment_acceptance.sql` reconciles 31 units and 480 authorised posts; `bp08_temporal_post_ownership_acceptance.sql` verifies effective ownership. |
| UNIT-007 | Assign beyond establishment | **Partial** | Controlled NPC appointment and post occupancy guards exist; a complete authorised temporary over-strength exception scenario is not evidenced. |
| UNIT-008 | Assign person without valid BP-06 identity | **Implemented/tested slice** | `bp08_npc_appointment_writer_acceptance.sql` inspects identity/service/career guards; full negative transaction case remains to be confirmed in the integrated run. |
| UNIT-009 | Assign suspended employee | **Partial** | Appointment and roster eligibility consume authoritative service status; a dedicated suspended-person unit-post scenario is not identified. |
| UNIT-010 | Assign person to two primary units | **Partial** | Effective-dated membership and post transfer protections exist; full cross-unit primary membership concurrency case is not identified. |
| UNIT-011 | Add temporary attachment | **Partial** | `0242` creates dual-authorised NPC attachments, retains home posting, checks host supervision and records immutable history; positive-path authority fixture remains open. |
| UNIT-012 | Attachment expires | **Runtime duration-invariant test added; full lifecycle still partial** | `0242` provides one extension, return and BP37-tick expiry. Proposal `0245` reads `ticks_per_day` from the active BP37 configuration and enforces 30 days initially, one extension of up to 30 additional days, and a 60-day total cap. A new disposable runtime test now inserts a valid-FK attachment row, accepts exactly one 30-day extension, and rejects overlength initial duration, a second extension, and a forged initial extension count. This isolates the table trigger; it does not yet prove the authorised create/extend/expiry command lifecycle end to end. |
| UNIT-013 | Transfer primary unit | **Implemented/tested slice** | BP07 post-vacate/transfer acceptance and BP08 effective post-owner readers cover career-post membership handover; broader manual transfer workflow remains to be reconciled. |
| UNIT-014 | Unit rename | **Implemented/tested slice** | BP05 `bp05_structure_change_acceptance.sql` verifies effective-dated rename, historical snapshot preservation, idempotent replay and conflicting-key rejection. BP08 keeps the same stable unit ID. |
| UNIT-015 | Unit merger/split | **Implemented/tested slice** | BP05 explicitly rejects `component_merged`/`component_split` in its single-component writer; the new BP05 acceptance test proves both fail closed. Actual atomic merger/split remains intentionally unsupported until a separately approved multi-component migration plan preserves posts, memberships, deployments, coverage and history. |
| UNIT-016 | Acting commander appointed | **Implemented/tested slice** | Command-role reader consumes BP05 acting appointment, scope and authority; BP05 succession/acting-command acceptance is a supporting owner test. |
| UNIT-017 | Commander absent with no approved successor | **Partial** | Vacant command posts are not filled by inference; dedicated BP08 blocked-tasking acceptance is not identified. |
| UNIT-018 | Conflicted approval authority | **Partial** | BP05 succession and authority interfaces exist; complete BP08 conflict-routing acceptance is not identified. |
| UNIT-019 | Deployment order lacks issuer authority | **Partial** | `0241` requires actor and authority reference to match a current BP05 command appointment; positive-path command fixture remains open. |
| UNIT-020 | Deploy person without required qualification | **Partial** | `0241` requires effective unit capability policy and verified qualifications for selected crew; positive/negative deployment fixture remains open. |
| UNIT-021 | Deploy unavailable person | **Partial** | `0241` requires active NPC service and effective primary post membership; dispatchable units must be verified available. Full BP33/resource outage scenario remains open. |
| UNIT-022 | Duplicate deployment order | **Partial** | `0241` stores a request fingerprint and supports exact idempotent order replay; integrated concurrent replay test remains open. |
| UNIT-023 | Out-of-order deployment events | **Partial** | `0241` locks the order, requires expected prior status and permits only explicit legal transitions; integrated concurrency/replay test remains open. |
| UNIT-024 | Deployment is stood down | **Partial** | `0241` supports stand-down, completion, cancellation and expiry, records immutable events and releases crew; positive-path transition test remains open. |
| UNIT-025 | Incident commander changes | **Partial** | BP12/BP10 handover interfaces exist; BP08 deployment accountability update and retention test is not identified. |
| UNIT-026 | Case support is requested | **Partial** | `0241` supports the `case_support` order type; authoritative case-reference validation and BP13 handover acceptance remain open. |
| UNIT-027 | Two units claim exclusive coverage | **Partial** | `0242` serializes BP02-area writes and permits one active primary responsibility interval; support is explicit. Positive conflict/concurrency test remains open. |
| UNIT-028 | Coverage boundary changes | **Partial** | `0242` stores BP02 area reference, boundary-version label and effective-tick history; binding the version to BP02 source geometry still needs acceptance. |
| UNIT-029 | External location task | **Implemented/tested slice** | `0026_bp08_unit_deployment.sql` constrains deployment geographic scope to `SALTWATER_CITY_STATE`; complete external task rejection test not identified. |
| UNIT-030 | Unit resource becomes unavailable | **Partial** | BP09 resource/readiness and BP11 interfaces exist; integrated unit readiness degradation scenario not identified. |
| UNIT-031 | Readiness data missing/stale | **Implemented/tested slice** | `bp08_capability_qualification_readiness_acceptance.sql` verifies unknown and gap states when qualification policy/evidence is absent; stale multi-source freshness aggregation remains open. |
| UNIT-032 | Emergency surge deployment | **Partial** | `0241` includes an emergency-redeployment order type and command/crew/readiness gates; explicit displaced-task, risk assessment and timed review workflow remain open. |
| UNIT-033 | Unit suspended | **Partial** | `0243` adds command-authorised suspend/reactivate lifecycle and operational status writers; active-task handling needs positive-path acceptance. |
| UNIT-034 | Employee separates | **Implemented/tested slice** | BP07 retirement/service closure tests close BP08 membership at the effective tick; full deployment closure across separation remains unverified. |
| UNIT-035 | Population cap reached | **Implemented/tested slice** | BP06 population-cap acceptance is the authoritative cross-owner gate; BP08 cannot create people. |
| UNIT-036 | Player preference conflicts with organisational order | **Partial** | Adopted policy states player preference cannot silently override an authorised organisational/incident order; a conflicting instruction must be refused or issued as a separately authorised replacement order. Runtime conflict acceptance remains open. |
| UNIT-037 | Simulation paused | **Partial** | BP37 tick/pause guards are used by roster writers; full membership/attachment/deployment transition freeze test remains open. |
| UNIT-038 | Unauthorised roster query | **Implemented/tested slice** | `bp08_protected_unit_roster_reader_acceptance.sql` verifies BP42-protected roster reader controls. |
| UNIT-039 | Unit dissolved with active deployments | **Partial** | `0243` blocks closure while deployments, attachments, coverage, filled posts or authorised rosters remain; positive blocker-resolution test remains open. |
| UNIT-040 | Rebuild membership/readiness projections | **Implemented/tested slice** | Membership/readiness are view-backed over effective-dated career/post sources, not mutable caches; BP07/BP08 transfer acceptance checks deterministic repeated reads at a fixed tick. Full cross-ledger replay remains outside the current acceptance. |

## Existing BP08 acceptance files wired in the disposable workflow

- `tests/pkg001/bp08_geographic_responsibility_attachment_acceptance.sql`
- `tests/pkg001/bp08_controlled_unit_deployment_order_acceptance.sql`
- `tests/pkg001/bp08_unit_status_and_dissolution_acceptance.sql`
- `tests/pkg001/bp08_unit_profile_integrity_acceptance.sql`

- `db/proposals/0242_bp08_geographic_attachment_lifecycle.sql` — BP02-linked primary/support geographic responsibility, dual-authorised temporary NPC attachment, one-time extension, return and append-only history.
- `db/proposals/0241_bp08_controlled_unit_deployment_orders.sql` — controlled non-incident task order creation and lifecycle, command/crew/capability/coverage checks, request fingerprint and idempotent transitions.
- `db/proposals/0243_bp08_unit_status_and_dissolution_controls.sql` — command-authorised unit status, suspension/reactivation and dissolution blockers.
- `db/proposals/0244_bp08_unit_profile_integrity.sql` — non-empty bounded unit type, mandate, prohibited-function and capability constraints.

- `tests/pkg001/unit_deployment_acceptance.sql` — catalogue, 31-unit/480-post establishment, empty staffing, unavailable/readiness baseline.
- `tests/pkg001/bp08_npc_appointment_writer_acceptance.sql` — controlled NPC appointment writer security and career-post membership integration.
- `tests/pkg001/bp08_unit_command_role_reconciliation_acceptance.sql` — command-role projection and vacant opening command posts.
- `tests/pkg001/bp08_unit_post_staffing_reconciliation_acceptance.sql` — post-level staffing classification.
- `tests/pkg001/bp08_vacancy_rank_fit_candidates_acceptance.sql` — substantive rank-fit projection.
- `tests/pkg001/bp08_vacancy_qualification_candidates_acceptance.sql` — qualification-fit projection.
- `tests/pkg001/bp08_protected_unit_roster_reader_acceptance.sql` — BP42 protected roster read access.
- `tests/pkg001/bp08_temporal_post_ownership_acceptance.sql` — 31 units/480 posts reconcile to BP05 effective-dated ownership.
- `tests/pkg001/bp08_capability_qualification_readiness_acceptance.sql` and `bp08_capability_dispatch_readiness_acceptance.sql` — unknown/gap qualification states block readiness.
- Roster and BP33 integration tests: `bp08_roster_planning_foundation_acceptance.sql`, `bp08_roster_slot_npc_candidate_readiness_acceptance.sql`, `bp08_bp33_roster_availability_acceptance.sql`, `bp08_bp33_roster_attendance_evidence_acceptance.sql`, `bp08_completed_shift_attendance_reconciliation_acceptance.sql`, `bp08_bp33_full_shift_work_rest_readiness_acceptance.sql`, `bp08_exact_work_rest_policy_binding_acceptance.sql`, `bp08_full_shift_leave_coverage_acceptance.sql`, `bp08_consolidated_roster_eligibility_acceptance.sql`, `bp08_upcoming_shift_candidate_coverage_acceptance.sql`, `bp08_controlled_npc_roster_assignment_acceptance.sql`, `bp08_roster_assignment_lifecycle_acceptance.sql`, `bp08_roster_plan_lifecycle_acceptance.sql`, `bp08_director_roster_publication_acceptance.sql`, `bp08_roster_coverage_shortfall_reader_acceptance.sql`, and `bp08_assignment_attendance_reconciliation_acceptance.sql`.

## Closure blockers

1. Opening 500-person cohort has no approved rank/post allocation. The 480 posts remain vacant; the 20-person reserve is unposted and cannot be roster capacity.
2. No approved/published opening roster or staffed shift coverage is materialised.
3. No approved BP02 area-to-unit coverage assignments or verified boundary-version bindings are materialised.
4. BP37-backed attachment duration guard now exists and reads the active calendar; the new runtime trigger test must pass before treating the duration invariant as verified. Authorised attachment creation, extension, return and automatic expiry still need end-to-end positive-path acceptance.
5. New writers have contract/ACL/empty-opening acceptance, but positive-path fixtures for authorised coverage, dual-authorised attachments, qualified crew deployment, legal transitions, status changes and dissolution blockers remain open.
6. UNIT-001–UNIT-040 still needs full integrated acceptance, including concurrency, paused simulation, cross-owner boundaries and deterministic history/projection checks.

## CI state

The full PKG-001 disposable PostgreSQL chain passed in [run #2460](https://github.com/Joshuaogri/saltwater/actions/runs/48042546384), commit [95962589](https://github.com/Joshuaogri/saltwater/commit/95962589c3094f0c0d821857c95dc595b2070039). It includes the BP37-backed duration guard's structural acceptance, but predates the newly added direct runtime-trigger acceptance. The next run must pass before that runtime invariant is treated as verified. These successful full workflow runs do not prove all 40 original UNIT scenarios have positive-path coverage or that opening personnel/roster/geography data has been materialised.

**Status:** BP08 remains PARTIAL. Do not convert this matrix into a percentage or mark the blueprint complete until all 40 scenarios have reproducible passing evidence and the approved operating inputs are present.
