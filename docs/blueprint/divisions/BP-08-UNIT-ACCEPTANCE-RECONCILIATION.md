# BP-08 UNIT-001–UNIT-040 Evidence Reconciliation

**Snapshot:** 2026-12-05  
**Branch:** `main`  
**Authority:** `docs/blueprint/divisions/BP-08-UNITS-AND-DEPLOYMENT.md`  
**Purpose:** Prevent roster-specific tests from being mistaken for proof that all 40 original BP-08 acceptance scenarios pass.

## Status rules

- **Partial** — a named test proves a relevant slice, but not the complete scenario result.
- **Unverified** — no direct, scenario-level executable evidence has been established.
- A test being present in the disposable PostgreSQL workflow is not itself a pass. A successful current full workflow run is still required.
- Cross-blueprint ownership remains with the owning division. This matrix does not authorise duplicate BP-05/BP-06/BP-07/BP-09/BP-10/BP-11/BP-12/BP-32/BP-33/BP-37/BP-42 implementations.

## Scenario matrix

| Scenario | Evidence currently identified | State | Remaining proof |
|---|---|---|---|
| UNIT-001 valid unit creation and parent | `unit_deployment_acceptance.sql` checks the canonical 31-unit catalogue, stable component identity and city-state scope; it does not exercise a controlled create command or parent validation. | Partial | Create-path, parent reference and persisted hierarchy assertions. |
| UNIT-002 missing mandate/type | No direct acceptance assertion identified. | Unverified | Reject or preserve draft state; prove it cannot become operational. |
| UNIT-003 parent-child cycle | No direct acceptance assertion identified. | Unverified | Attempt a cycle and prove transaction-safe rejection. |
| UNIT-004 unit with no staff | `unit_deployment_acceptance.sql` proves all 31 units remain present, unavailable and not staffing/dispatch eligible with zero memberships. | Partial | Isolated lifecycle case for an arbitrary unstaffed unit and its status projection. |
| UNIT-005 unit with no commander | `bp08_unit_command_role_reconciliation_acceptance.sql` proves command-role posts remain vacant in the empty opening fixture and acting authority requires explicit references. | Partial | Exercise succession lookup when commander and approved successor are absent. |
| UNIT-006 approved establishment | `unit_deployment_acceptance.sql` and `bp08_temporal_post_ownership_acceptance.sql` reconcile 31 units and 480 authorised posts against BP-05 ownership. | Partial | Controlled establishment approval/version/effective-date lifecycle. |
| UNIT-007 over-establishment assignment | No direct over-capacity rejection test identified. | Unverified | Attempt overfill, then prove authorised temporary exception path and expiry. |
| UNIT-008 invalid BP-06 identity | NPC appointment writer checks authoritative personnel/career references, but no direct invalid-identity scenario assertion identified. | Partial | Execute invalid identity attempt and assert no membership or side effects. |
| UNIT-009 suspended employee | Appointment and roster eligibility readers consume personnel service state; no direct suspended-person scenario assertion identified in the reviewed tests. | Partial | Execute suspended-person posting/deployment rejection. |
| UNIT-010 two primary units | Effective membership and roster lifecycle tests exist; no direct overlapping-primary-membership rejection assertion identified. | Partial | Create conflicting intervals and prove atomic rejection. |
| UNIT-011 temporary attachment | No attachment-specific lifecycle implementation/test identified. | Unverified | Home membership retained; host, purpose, authority, scope and interval recorded. |
| UNIT-012 attachment expiry | No attachment expiry/return/extension acceptance identified. | Unverified | Expiry closes or requires authorised extension without silent continuation. |
| UNIT-013 primary transfer | Existing BP07 post transfer/vacating integration closes and creates effective memberships; no direct full UNIT-013 acceptance file identified. | Partial | Prove no unintended gap/overlap and preserve prior membership history. |
| UNIT-014 rename history | No direct unit rename acceptance identified. | Unverified | Same stable unit ID and effective-dated historical names. |
| UNIT-015 merger/split | No direct unit successor/merger acceptance identified. | Unverified | Successor links and explicit transfer/closure of memberships and tasks. |
| UNIT-016 acting commander | Command-role reconciliation reads separately authorised acting command and requires appointment, scope and authority references. | Partial | Exercise appointment, interval, expiry, reversion and handover lifecycle. |
| UNIT-017 absent commander/no successor | Command-role projection preserves vacancies; no direct decision-path test proving no inferred command. | Partial | Explicitly attempt tasking with no approved successor and prove denial/escalation. |
| UNIT-018 conflicted approver | No direct conflict-of-interest alternate routing acceptance identified. | Unverified | Prove conflicted authority cannot self-approve and alternate route is auditable. |
| UNIT-019 unauthorised deployment order | BP-11 authorised deployment tests exist, but no complete BP-08 issuer-authority scenario mapping has been established. | Unverified | Map and execute issuer-scope denial against BP-05 authority evidence. |
| UNIT-020 unqualified deployment | BP-08 qualification readiness tests exist; no full deployment block/supervision outcome mapped to this scenario. | Partial | Execute unqualified tasking and prove block or authorised supervision requirement. |
| UNIT-021 unavailable person | Roster candidate/assignment acceptance checks full-shift availability; this is roster assignment, not every deployment type. | Partial | Direct deployment attempt for unavailable/suspended/leave cases. |
| UNIT-022 duplicate deployment order | No direct BP-08 deployment-order idempotency test identified. | Unverified | Replay same order/idempotency key and prove one effective assignment. |
| UNIT-023 out-of-order deployment events | No direct deployment-event ordering/reconciliation test identified. | Unverified | Deliver reordered events and prove deterministic current state/history. |
| UNIT-024 deployment stood down | Roster assignment release/cancellation is tested; it does not prove operational stand-down and resource release. | Partial | BP-10/BP-11/BP-12 handoff confirms release before resources become available. |
| UNIT-025 incident commander changes | No direct BP-08/BP-12 command-change acceptance mapped. | Unverified | Change incident commander without changing home-unit membership. |
| UNIT-026 case support request | No direct BP-15/BP-16 case-support interface acceptance mapped. | Unverified | Record support allocation while preserving case ownership. |
| UNIT-027 exclusive geographic coverage conflict | No direct coverage-boundary conflict test identified. | Unverified | Reject overlapping exclusive responsibility or require a joint lead. |
| UNIT-028 boundary change history | No direct effective-dated geographic coverage test identified. | Unverified | Versioned boundary interval with immutable prior coverage. |
| UNIT-029 external location | No direct external-location jurisdiction guard test identified. | Unverified | Reject external operational jurisdiction while retaining liaison context. |
| UNIT-030 resource unavailable/readiness degraded | Readiness projections consume capability/resource inputs, but no direct resource-loss transition acceptance was identified in the reviewed tests. | Partial | Remove a required resource and prove only affected capability degrades. |
| UNIT-031 missing/stale readiness inputs | Roster coverage reader checks full-shift intervals; protected roster reader rejects stale tick/session. Neither proves every readiness input is labelled unknown/stale. | Partial | Missing/stale resource and qualification freshness cases. |
| UNIT-032 emergency surge and displaced risk | No direct surge authorisation/expiry/displaced-risk acceptance identified. | Unverified | Record authority, duration, review and displaced task risk. |
| UNIT-033 suspended unit | No direct unit suspension/active-task resolution acceptance identified. | Unverified | Block new tasking and explicitly resolve existing deployments. |
| UNIT-034 employee separation | Appointment/roster projections consume service state; no direct separation-triggered closure assertion identified. | Partial | Prove membership and deployment close at authoritative separation tick with history retained. |
| UNIT-035 population cap | Population cap is owned by BP-03; no direct BP-08 cross-boundary cap assertion mapped. | Unverified | Reuse BP-03 authoritative cap test; prove BP-08 cannot create personnel. |
| UNIT-036 player preference vs valid order | NPC appointment/roster writers explicitly exclude player-bound identities; no player-preference conflict scenario is tested. | Partial | Keep player agency distinct while proving valid organisational orders apply only through authorised rules. |
| UNIT-037 simulation paused | Roster plans/shifts use BP-37 ticks; no direct pause/resume assertion mapped to membership/deployment transitions. | Partial | Pause clock, advance wall time, prove no transition; resume and verify tick-based transition. |
| UNIT-038 unauthorised roster query | `bp08_protected_unit_roster_reader_acceptance.sql` tests BP-42 decision-scoped access, deny precedence, stale/invalid sessions and direct-table privilege boundaries. | Partial | Complete scenario-level audit assertion for every relevant denied query and ensure protected existence policy. |
| UNIT-039 dissolve unit with active deployments | No direct dissolution/active-deployment resolution acceptance identified. | Unverified | Require every active deployment to be completed, reassigned or cancelled before closure. |
| UNIT-040 deterministic projection rebuild | Unit readiness, establishment, command-role, roster and coverage projections each have focused acceptance files; no full rebuild/replay equivalence test identified. | Partial | Rebuild from canonical records/events and compare complete membership/readiness outputs and versions. |

## Existing evidence files

- `tests/pkg001/unit_deployment_acceptance.sql`
- `tests/pkg001/bp08_temporal_post_ownership_acceptance.sql`
- `tests/pkg001/bp08_npc_appointment_writer_acceptance.sql`
- `tests/pkg001/bp08_unit_command_role_reconciliation_acceptance.sql`
- `tests/pkg001/bp08_unit_post_staffing_reconciliation_acceptance.sql`
- `tests/pkg001/bp08_vacancy_rank_fit_candidates_acceptance.sql`
- `tests/pkg001/bp08_vacancy_qualification_candidates_acceptance.sql`
- `tests/pkg001/bp08_protected_unit_roster_reader_acceptance.sql`
- `tests/pkg001/bp08_roster_planning_foundation_acceptance.sql`
- `tests/pkg001/bp08_roster_slot_npc_candidate_readiness_acceptance.sql`
- `tests/pkg001/bp08_bp33_roster_availability_acceptance.sql`
- `tests/pkg001/bp08_bp33_roster_attendance_evidence_acceptance.sql`
- `tests/pkg001/bp08_completed_shift_attendance_reconciliation_acceptance.sql`
- `tests/pkg001/bp08_bp33_full_shift_work_rest_readiness_acceptance.sql`
- `tests/pkg001/bp08_exact_work_rest_policy_binding_acceptance.sql`
- `tests/pkg001/bp08_full_shift_leave_coverage_acceptance.sql`
- `tests/pkg001/bp08_consolidated_roster_eligibility_acceptance.sql`
- `tests/pkg001/bp08_upcoming_shift_candidate_coverage_acceptance.sql`
- `tests/pkg001/bp08_controlled_npc_roster_assignment_acceptance.sql`
- `tests/pkg001/bp08_roster_assignment_lifecycle_acceptance.sql`
- `tests/pkg001/bp08_roster_plan_lifecycle_acceptance.sql`
- `tests/pkg001/bp08_director_roster_publication_acceptance.sql`
- `tests/pkg001/bp08_roster_coverage_shortfall_reader_acceptance.sql`
- `tests/pkg001/bp08_assignment_attendance_reconciliation_acceptance.sql`
- `tests/pkg001/bp08_capability_qualification_readiness_acceptance.sql`
- `tests/pkg001/bp08_capability_dispatch_readiness_acceptance.sql`

## Immediate implementation boundary

Do not create a second unit, membership, roster or deployment subsystem. The next implementation work is limited to closing the uncovered original scenarios against the existing canonical records and owning cross-blueprint interfaces. In particular, geographic coverage and temporary attachment need policy-backed references before their lifecycle can be completed. Full BP-08 status remains **PARTIAL** until all 40 scenarios have direct evidence and the full disposable PostgreSQL workflow succeeds on the resulting commit.
