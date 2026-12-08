# BP08 implementation reconciliation — 2026-12-08

**Decision:** BP08 remains PARTIAL. Do not mark complete and do not begin BP09 on the assumption that BP08 is closed.

**Scope authority:** `docs/blueprint/divisions/BP-08-UNITS-AND-DEPLOYMENT.md`, especially UNIT-001–UNIT-040. Historical BP01–BP15 consolidated material is supplementary only.

## Existing implementation retained

| Capability | Source evidence | Audit result |
|---|---|---|
| Canonical unit catalogue | `db/proposals/0026_bp08_unit_deployment.sql` | 31 unit profiles are seeded |
| Establishment | `unit_establishment` view and BP05 authorised-post ownership | 480 authorised posts reconcile across 31 units in `tests/pkg001/bp08_temporal_post_ownership_acceptance.sql` |
| Career/post membership | `db/proposals/0026_bp08_unit_deployment.sql`, `0048_bp08_effective_unit_membership.sql` | Effective-dated membership and post-appointment integration exists |
| Staffing reconciliation | `db/proposals/0124_bp08_unit_post_staffing_reconciliation.sql` | Read-only post-level occupancy projection exists; it does not allocate opening personnel |
| Capability/qualification readiness | `0119_bp08_unit_capability_qualification_readiness.sql`, `0120_bp08_capability_qualification_dispatch_readiness.sql` | Readiness integration exists |
| Roster planning | `0127_bp08_roster_planning_foundation.sql` | Versioned plans, shifts and coverage slots exist |
| NPC assignment | `0128`, `0137`, `0139` | Candidate eligibility and controlled NPC assignment exist |
| Roster lifecycle | `0140_bp08_roster_assignment_lifecycle.sql` | Audited cancellation/release exists |
| Attendance/work-rest/leave | `0130`, `0133`, `0135`, `0136`, `0142` | BP33 evidence and eligibility reconciliation exist |
| Coverage shortfall | `0153_bp08_roster_coverage_shortfall_reader.sql` | Read-only future/current coverage shortfall reader exists |
| Deployment data model | `unit_deployment`, `unit_deployment_member`, `unit_deployment_event` in `0026` | Tables, status vocabulary and append-only event history exist; these do not prove controlled order writers or a complete lifecycle |
| Geographic remit | `unit_profile.geographic_scope` in `0026` | City-state-wide scope guard exists; no verified unit beat/sector/facility coverage ownership lifecycle is established by this evidence |

## Blocking completion gaps

1. **Opening staffing decision and controlled materialisation:** reconcile the 500 opening police NPC cohort against the 480 authorised posts, eligibility, substantive rank, qualifications, command succession and BP07 appointments. The 20-person difference must remain explicitly unposted/reserve/other only if an approved policy and records support that treatment. Do not fabricate assignments or ranks.
2. **Roster publication and usable opening schedule:** prove a coherent authorised and published roster for the opening cohort, with realistic shift coverage, command approval and attendance/leave/work-rest controls. Existing plan/shift/slot and assignment primitives are not proof of an approved opening roster.
3. **Geographic responsibility:** implement or identify canonical BP02-linked unit coverage records with effective dates, one primary responsible unit per governed function/time, backup/joint-lead rules, boundary versioning and restoration of temporary coverage. A citywide string is not a beat/sector coverage model.
4. **Temporary attachment/task-group lifecycle:** prove controlled creation, authorisation, scope, host/home-unit accountability, expiry, extension, return and historical preservation. Membership type values alone are not a complete lifecycle.
5. **Deployment-order lifecycle:** provide controlled, authority-checked, idempotent writers for proposal, approval, issue, acknowledgement, mobilisation, activation, pause, reassignment, stand-down, completion, cancellation, expiry and rejection; validate person/unit/resource/qualification/roster/geographic constraints; preserve event history and cross-system notifications. Existing deployment tables and event types alone are insufficient.
6. **Integrated acceptance:** map UNIT-001–UNIT-040 to compact integrated tests covering positive and negative paths, concurrency/idempotency, effective-time history, permission boundaries, cross-owner interactions, deterministic projection rebuild and paused simulation. The current workflow's explicit BP08 test is `bp08_temporal_post_ownership_acceptance.sql`; related BP11 and BP05 tests are interface evidence, not a complete 40-scenario BP08 acceptance run.
7. **CI proof:** add the complete BP08 acceptance to a disposable PostgreSQL workflow, run it on `main`, fix all failures and retain the successful run URL/commit as evidence. Production Neon must remain untouched unless separately authorised with upload size.

## Required acceptance boundary

BP08 can be marked COMPLETE only after the original UNIT-001–UNIT-040 catalogue has a criterion-to-test map, the opening staffing/roster/geography/attachment/deployment gaps above are closed or explicitly excluded by an approved specification change, and a reproducible integrated disposable PostgreSQL run passes. A dashboard label or schema presence is not sufficient.

## Production boundary

This reconciliation is GitHub documentation only. It does not deploy proposals or migrations, seed opening personnel, publish rosters or write to production Neon.
