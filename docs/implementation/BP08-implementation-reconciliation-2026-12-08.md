# BP08 implementation reconciliation — 2026-12-08

**Decision:** BP08 is **COMPLETE at the original UNIT-001–UNIT-040 acceptance boundary**. The final integrated disposable PostgreSQL run [#48157754172](https://github.com/Joshuaogri/saltwater/actions/runs/48157754172) passed 113 steps, had 2 conditional skips and 0 failures. The approved opening baseline is 370 filled posts, 110 rank-gated vacancies and 20 unposted reserves. Production Neon remains untouched.

**Scope authority:** `docs/blueprint/divisions/BP-08-UNITS-AND-DEPLOYMENT.md`, especially UNIT-001–UNIT-040.

## Existing implementation retained

- 31 canonical unit profiles and 480 authorised posts.
- Effective-dated career/post membership and post ownership reconciliation.
- Unit command-role projection using BP05 substantive and acting authority.
- Capability/qualification readiness using BP32 evidence.
- Versioned roster plans, shifts, slots, controlled NPC assignment, lifecycle, BP33 attendance/leave/work-rest and coverage shortfall.
- Protected roster read access through BP42.
- BP11/BP12 incident deployment and dispatch lifecycle integration.

The BP05 catalogue contains 500 authorised posts: 20 executive/command posts owned by BP05 and 480 unit posts owned by BP08. The approved 500-person BP06 cohort comprises 418 sworn NPCs and 82 civilian NPCs. The authoritative opening allocation is **370 filled unit posts (288 sworn, 82 civilian), 110 rank-gated vacancies and 20 unposted sworn reserves**. All 418 sworn NPCs retain substantive Constable rank. The NPC Director automatically published 14 opening rosters covering all 370 filled posts; the 17 units with no filled posts have no fabricated rosters. The opening geography run verifies 236 responsibility assignments across 31 units and 8 districts.

The earlier 282-filled/198-vacant allocation is historical and superseded. The current allocation, roster and geography baseline passed in disposable PostgreSQL [run #48146117308](https://github.com/Joshuaogri/saltwater/actions/runs/48146117308). The final BP08 integrated acceptance passed in [run #48157754172](https://github.com/Joshuaogri/saltwater/actions/runs/48157754172), with 113 successful steps, 2 conditional skips and zero failures. Neither run writes to production Neon.

## New implementation on GitHub main

| Proposal | Implemented scope |
|---|---|
| `0246_bp08_civilian_post_classification_gate.sql` | Six position-specific civilian job families; effective-dated personnel classification records; NPC-only classification writer with BP06/BP33 authority provenance; immutable source-event-linked history; civilian post appointment guard that rejects missing or mismatched classification. The opening allocator uses the controlled writer to create 82 person-specific classifications in disposable PostgreSQL. |
| `0247_bp08_position_qualification_policy_gate.sql` | Immutable explicit position policy: 4 basic sworn entry families and 6 civilian entry families are `not_required` for additional BP32 qualification; civilians still require matching classification; Investigator is `required`; mixed specialist and higher-rank positions remain fail-closed. |
| `0248_bp08_opening_personnel_allocation_ledger.sql` | Immutable allocation ledger for every member of the 500-person opening cohort, recording the approved 370 filled unit-post assignments, 20 reserve and 110 progression-pool dispositions with lottery provenance and idempotency keys. |

| Proposal | Implemented scope |
|---|---|
| `0242_bp08_geographic_attachment_lifecycle.sql` | BP02-resolved primary/support geographic responsibility; BP05 command-authority reference checks; effective-tick history; dual home/host approval for NPC temporary attachment; host supervisor must be an active NPC primary member; home post remains intact; one-time extension; return; BP37-tick expiry processor; idempotent attachment creation/extension/return |
| `0245_bp08_bp37_attachment_duration_guard.sql` | Enforces the approved 30-simulation-day initial attachment, one extension of up to 30 additional days, and 60-day absolute maximum using BP37's active ticks-per-day configuration. |
| `0241_bp08_controlled_unit_deployment_orders.sql` | Non-incident unit task orders; BP05 command authority; active NPC primary crew; BP05 post ownership; minimum crew; explicit capability policy and qualified crew evidence; BP02 location/primary beat coverage; request fingerprint; legal status transitions; idempotent event replay; crew release; BP11/BP12 incident ownership preserved |
| `0243_bp08_unit_status_and_dissolution_controls.sql` | Command-authorised operational status; suspend/reactivate/close unit lifecycle; append-only lifecycle history; dissolution blocked by active deployments, attachments, geographic coverage, filled posts or authorised rosters |
| `0244_bp08_unit_profile_integrity.sql` | Non-empty bounded unit type, mandate, prohibited-function boundary and capability catalogue constraints |

New disposable acceptance files:
- `bp08_geographic_responsibility_attachment_acceptance.sql`
- `bp08_controlled_unit_deployment_order_acceptance.sql`
- `bp08_unit_status_and_dissolution_acceptance.sql`
- `bp08_paused_writer_freeze_acceptance.sql` — UNIT-037 runtime test for coverage, temporary attachment, operational status and unit lifecycle writers.
- BP05/BP07 `bp05_command_succession_positive_path_acceptance.sql` now attempts an appointment to an unregistered extra post and proves UNIT-007 rejection without changing establishment count or leaving an event/appointment. It also supplies two independently authorised unit command fixtures and proves BP08 attachment create/replay, one extension, home-unit return, BP37 expiry and idempotent expiry for UNIT-011/012.
- The standalone BP05 disposable workflow now installs BP06 qualification requirements before BP08's fail-closed qualification-policy gate; BP07 retirement and Patrol-supervisor fixtures declare their own disposable-only qualification policies. The standalone BP05 acceptance passed in [run #48065692583](https://github.com/Joshuaogri/saltwater/actions/runs/48065692583) with 57 successful steps and zero failures.
- `bp08_controlled_unit_deployment_order_acceptance.sql` explicitly confirms Patrol has no substantive or acting commander in the empty opening fixture and rejects tasking without BP05 command authority (UNIT-017).

The acceptance set checks installed functions, ACLs, authority/cross-owner contracts, append-only history, empty-opening safeguards and populated positive/negative runtime paths. The final integrated run verifies the original UNIT-001–UNIT-040 scenario boundary, including the previously outstanding deployment, geography, separation, dissolution, concurrency, external-task, readiness and replay checks.

## Final acceptance and closure evidence

The remaining BP08 acceptance areas are closed in the final integrated disposable run [#48157754172](https://github.com/Joshuaogri/saltwater/actions/runs/48157754172), commit `67fdc670aafe3f75cd4c4b3d1f7b873d2d1f23bf`:

1. **Deployment eligibility (UNIT-020/021):** populated tests reject an unqualified Patrol member and an NPC on authoritative leave status; neither rejection leaves an order, event or crew row.
2. **Live geography revision (UNIT-028):** an active beat deployment spans the BP02 SW-GEO-V1 to SW-GEO-V2 boundary change, records invalidation and reapproval, and preserves the historical boundary trail.
3. **Service separation (UNIT-034):** BP06 separation closes the NPC's BP07 career and BP08 automatically stands down the now-understrength deployment, releases its crew and preserves idempotent closure history.
4. **Unit dissolution (UNIT-039):** closure is first rejected while dependencies remain; after coverage and the final occupied command post are cleared, the parent division commander closes the unit and the test verifies no active dependencies remain.
5. **Concurrency and external tasking (UNIT-022/023/027/029):** deployment proposals and transitions are protected by unit/order row and advisory locks, stale transitions are rejected, exact retries remain idempotent, primary geographic coverage is serialised by canonical area, and external Saltwater tasking is rejected without partial records.
6. **Resource readiness and freshness (UNIT-030/031):** unserviceable required BP09 resources degrade both BP09 and BP08 readiness; unknown/gap qualification states block dispatch; the canonical readiness views consume current BP06/BP07/BP09/BP32 sources and resolve at the current BP37 tick.
7. **Cross-ledger replay (UNIT-040):** repeated same-tick snapshots across membership, deployment, geography, attachment, status, lifecycle, resource events and readiness projections produce identical digests.

The earlier BP08 scenarios retain their existing owner acceptance evidence. The final run passed 113 steps, skipped only 2 conditional checks, and had zero failures. BP08 is therefore complete at the original UNIT-001–UNIT-040 scenario boundary. "Complete" means the documented scenarios are verified, including safe fail-closed outcomes for operations that are intentionally unsupported; it does not claim that merger/split or multi-component reparenting is available.

## Completion decision

**BP08 COMPLETE.** All 40 original UNIT scenarios are reconciled to evidence. Opening staffing, NPC Director rosters and geographic responsibilities use the approved 370/110/20 baseline. No additional BP08 subsystem or production deployment is required to close this blueprint.

## Production boundary

No production Neon schema change, migration, seed, import, roster assignment or other write was performed. All implementation and testing changes described here are GitHub source changes and disposable-CI work only.


## Historical candidate-source and provisioning audit

The older 282-filled/198-vacant figures in this historical audit are superseded by the approved 370-filled/110-rank-gated/20-reserve baseline stated above. They are retained only as change history and are not current operating figures.

The candidate data pipeline has now been checked against the BP06 writer contract:

- `data/people/saltwater-opening-police-person-seed-v1.json` contains 500 deterministic candidate references, but its own metadata states `CANDIDATES_ONLY_NO_BP03_PERSON_ROWS_CREATED`; each record has `person_id: null`, `personnel_category: null`, and pending authoritative name reservation.
- `data/people/saltwater-opening-police-person-category-allocation-v1.json` assigns 418 candidate references to sworn and 82 to civilian categories only.
- `data/people/saltwater-opening-police-initial-staffing-allocation-v1.json` maps all 500 candidate references to 282 unit posts, 20 reserve and 198 progression-pool dispositions using a reproducible SHA-256 lottery; it is explicitly disposable-only.
- BP06 proposal `0033` requires exactly 500 already-existing BP03 `person_id` values and category values, all living/included and not the human-player identity. Its controlled writer does not create BP03 people, ranks, BP07 careers, BP08 memberships or post appointments.
- The BP06 provisioning runtime now passes the required third `authorised_by_principal_id` argument explicitly and refuses to proceed without `OPENING_COHORT_AUTHORISED_BY_PRINCIPAL_ID`. The focused fast-investigation workflow passed all 30 jobs in [run #2427](https://github.com/Joshuaogri/saltwater/actions/runs/48045743062).
- The BP03 Opening Identity Registry Acceptance workflow was corrected on `main` to provide its disposable `DATABASE_URL` and create an explicit active test principal before invoking the BP06 provisioner (commit `2eb696c`). It now also runs automatically on relevant `main` pushes. The resulting [run #48046394687](https://github.com/Joshuaogri/saltwater/actions/runs/48046394687) passed every step: 500 identities validated/materialised, idempotent replay verified, 500 BP06 dossiers provisioned, and 500 BP07 NPC career episodes opened. Its runtime output explicitly confirms `rank_assignments: 0`, `post_appointments: 0`, and `bp08_unit_memberships_created: 0`; production import remains unauthorised. This proves the disposable BP03→BP06→BP07 identity/personnel/career chain, but it does not allocate posts or reserves.

The opening staffing stage now passes with idempotent replay in disposable PostgreSQL run [#48053744844](https://github.com/Joshuaogri/saltwater/actions/runs/48053744844). It assigns all 418 Constables, creates 82 matching civilian classifications, appoints 200 sworn and 82 civilian NPCs, creates 282 primary unit memberships, and records 20 reserves plus 198 progression-pool officers. It leaves 40 mixed specialist posts, 48 Investigator posts and 110 higher-rank posts vacant. The allocator uses SHA-256 salts and verifies its mapping before writing; it runs twice successfully. Production Neon remains untouched.

**Latest integrated validation:** Full PKG-001 run [#48063098335](https://github.com/Joshuaogri/saltwater/actions/runs/48063098335) completed successfully with 107 steps and zero failures. It includes the BP08 UNIT-001 active BP05 division-parent check and BP37 attachment-duration runtime acceptance. This does not close the remaining UNIT scenarios or represent a production Neon deployment.
