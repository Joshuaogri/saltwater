> **HISTORICAL CONSOLIDATED RECONCILIATION — superseded as BP ownership authority on 2026-12-01 by [SW-CANON-003](../blueprint/decisions/SW-CANON-003-restore-44-blueprint-framework.md).** This combined unit/deployment/resource evidence is retained and must be mapped to original BP08 Units and Deployment, BP09 Police Resources and any other owning division. The three-test consolidated result is not full division acceptance.

# BP07 — Consolidated Reconciliation (2026-11-30)

**Active division:** BP07 — Police Units, Deployment and Essential Resources  
**Consolidates:** former BP08 Units and Deployment; former BP09 Police Resources; only gameplay-essential interfaces from former BP30  
**Branch:** main  
**Status:** PARTIAL — all three consolidated core acceptance tests now pass; wider shift/duty and patrol gameplay remain incomplete.  
**Production Neon:** unchanged. No production migration, seed, import or write performed.

## 1. Scope applied

BP07 is deliberately limited to what makes police units operational in the single-player game:

- canonical units and their approved BP05 command/post relationships;
- personnel membership derived from BP06 personnel and career post appointments;
- unit staffing, command coverage and availability;
- planned duty/shift assignment only to the extent needed for gameplay;
- basic vehicles and equipment that affect operational readiness;
- deployment orders, acknowledgement, active status, relief and return;
- coherent historical records and no double-booking.

The former BP09 enterprise resource catalogue is not an active build target. Procurement, budgets, stores accounting, full maintenance management, facilities management, large asset taxonomies and cost reporting are excluded. Existing useful asset records and tests are retained.

## 2. Existing implementation and evidence found

### Unit and deployment foundation

`db/proposals/0026_bp08_unit_deployment.sql` defines:

- 31 canonical unit profiles tied to BP05 organisational component IDs;
- unit membership linked to BP06 personnel and career post appointments;
- unit status events;
- unit deployment and deployment-member records;
- establishment, current-status and readiness projections;
- a unit event vocabulary for proposed, authorised, issued, acknowledged, started, changed, completed and cancelled deployment states.

`db/proposals/0048_bp08_effective_unit_membership.sql` adds effective-interval overlap guards for primary membership and post membership. It makes successive membership possible without overlapping appointments.

`db/proposals/0070_bp08_temporal_post_ownership_readers.sql` changes the membership writer and unit establishment/readiness projections to resolve BP05 post ownership at the requested simulation tick.

### Resource readiness foundation

`db/proposals/0027_bp09_police_resource_readiness.sql` defines a focused operational resource layer:

- 15 resource models;
- 527 registered assets;
- 500 allocations;
- 39 unit resource requirements;
- a resource-readiness projection consumed by unit readiness;
- dispatch eligibility that requires unit activity, verified availability, minimum staffing and required resources.

The existing acceptance fixture records 50 vehicles, 500 allocated assets and resource readiness for seven dispatchable units. The fixtures explicitly leave all unit posts vacant and create no unit personnel memberships. These are opening resource fixtures, not proof that the units are staffed or deployable.

### Existing disposable acceptance evidence

- `tests/pkg001/unit_deployment_acceptance.sql`: verifies all 31 unit profiles and readiness rows, 480 unit-owned posts, 7 dispatchable catalogue entries, and correctly unavailable/unmanned opening units. It also verifies the career-post-to-unit-membership trigger exists.
- `tests/pkg001/resource_readiness_acceptance.sql`: verifies 15 models, 527 assets, 500 allocations, the 39 resource requirements and all seven resource-ready projections. It confirms that resource readiness does not override the lack of staff or unit availability.
- `tests/pkg001/bp08_temporal_post_ownership_acceptance.sql`: verifies establishment, readiness and membership creation use BP05's effective-dated post-owner resolver and that 480 posts reconcile to the 31 unit owners.
- `tests/pkg001/test_postgres_deployment_port.py` and related runtime files exist, but their presence alone is not evidence of a complete end-to-end deployment lifecycle.

These fixtures and source files are preserved. The inspection did not independently rerun the historical workflows, so no new pass is claimed.

## 3. Material gaps

1. **Staffed unit gameplay:** no inspected acceptance evidence demonstrates a complete playable path from eligible BP06 personnel and BP07 substantive appointments into staffed BP07 units, including command/supervisory coverage and a usable shift/duty assignment.
2. **Deployment integration:** the schema contains deployment and deployment-member records, but the inspected evidence does not demonstrate the full player/NPC path that selects eligible personnel, checks the unit's live availability and resource readiness, authorises and issues a deployment, and prevents conflicting assignments.
3. **Deployment continuity:** now verified for the consolidated core path, including acknowledgement, status progression, return/closure, crew double-booking rejection and exclusive vehicle reservation/release. Wider relief and patrol shift workflows remain outside this acceptance slice.
4. **Readiness temporal correctness:** the final gameplay path must use the current simulation tick and effective personnel, post, membership, attendance and resource states. A future or expired assignment must not count as present operational staffing.

These are focused gameplay gaps, not a reason to rebuild the unit catalogue or resource subsystem.

## 4. Three consolidated BP07 acceptance tests

| ID | Acceptance test | Status | Reason |
|---|---|---|---|
| BP07-AT-01 | Deployable unit gameplay: a canonical unit has eligible staff, command/supervision, required basic resources and verified availability, and becomes deployable. | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 22, creates and deploys a two-person supervised Patrol crew with required resources and verified availability. |
| BP07-AT-02 | BP06/BP05 integration: only eligible personnel and a unit that is available and appropriately equipped can be assigned/deployed; unavailable, unstaffed or ineligible combinations are rejected. | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25, verifies rank/post/personnel/membership/resource integration and rejects unavailable Traffic, understrength Patrol and crew double-booking. |
| BP07-AT-03 | Deployment continuity: issue, acknowledgement, operational status, relief/return and closure form one coherent history without double-booking officers or vehicles. | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25, verifies deployment lifecycle and crew release; step 22 verifies vehicle assignment, replay, competing-deployment rejection, terminal release and reuse. |

No test is marked passed merely because its schema, view, trigger or partial fixture exists.

## 5. Ownership boundaries

- BP05 owns approved organisational components, command positions and authority.
- BP06 owns personnel identity and service state.
- BP07 consumes substantive career/post appointment and rank eligibility outcomes.
- BP07 owns unit membership, staffing projections, police duty assignment and deployment.
- BP07 owns only the essential resource availability records required to decide whether an operational unit can deploy.
- BP08 owns call-taking, dispatch workflow, patrol/field activity and incident command/chronology.
- BP14 owns simulation time and NPC behaviour services.
- BP15 owns player-facing records, save/load and continuity.

No duplicated command, HR, finance, procurement, dispatch or asset-management system is to be created inside BP07.

## 6. Next implementation order

1. Connect existing BP06 personnel and BP07 career/post records to effective-dated unit membership and current-tick staffing projections.
2. Establish one realistic NPC unit staffing/availability scenario using existing authorised posts; do not fabricate substantive ranks or fill all 480 vacancies.
3. Complete one deployment vertical slice with eligibility, authority, resource-readiness, acknowledgement, status and return/closure.
4. Add only the minimum conflict guards needed to prevent one officer or serialized vehicle being assigned to incompatible simultaneous deployments.
5. Run the three consolidated tests on disposable PostgreSQL and record exact workflow/commit evidence.

## 8. Deployment crew temporal-eligibility correction (2026-11-30)

Inspection of `sw_police.create_authorised_unit_deployment` found that its crew-selection query previously required `actual_end_tick IS NULL` but did not require the membership to have started by the deployment tick, remain within its planned interval, or still belong to the requested unit under BP05's effective-dated post-ownership ledger. It also did not prevent the same membership from being assigned to another live deployment.

Corrected `db/proposals/0032_bp11_authorised_deployment_creation.sql` so crew validation now requires:

- `effective_from_tick <= p_effective_tick`;
- planned and actual end ticks to include the deployment tick;
- BP05 post ownership at the deployment tick to resolve to the requested unit;
- no unreleased membership assignment in another live deployment.

Extended `tests/pkg001/bp11_deployment_creation_acceptance.sql` to guard these temporal and conflict predicates, and updated `.github/workflows/pkg001-disposable-postgres.yml` so changes to this proposal and acceptance file trigger the disposable PostgreSQL workflow.

Commits:
- `f7fa061f51832b04f76d698216dcbc2af526de60` — enforce effective-time crew eligibility.
- `9fb89830dd514afb789df5ad68b298319ad03246` — add deployment crew guard acceptance assertions.
- `422d16b6cc2a4ad91719504a36a3cca0f2887312` — ensure the disposable PostgreSQL workflow runs for these changes.

This is a focused correctness fix, not proof of the full staffed-unit/deployment vertical slice.
The first CI run triggered by this correction was `46525015552` and failed before reaching BP11 deployment acceptance: the pre-existing BP05 positive-path step references `sw_police.chief_term`, which is absent in the disposable workflow schema (`bp05_command_succession_positive_path_acceptance.sql:1115`). BP11 deployment acceptance was therefore skipped. This is an unrelated BP05 workflow/schema-order blocker; it is recorded here without changing BP05 scope or claiming the new BP07 guard assertions passed.
 The new CI execution is pending; BP07-AT-01/02/03 remain Not run until positive and negative gameplay paths and full deployment continuity are reproducibly exercised. No production Neon changes were made.

## 7. Integrity and change record

- Existing proposals, code, tests and historical evidence are retained.
- No new resource catalogue or bulk personnel assignment is authorised by this reconciliation.
- No production Neon write/import/migration was performed.
- BP01–BP06 are not reopened by this BP07 reconciliation.


## 9. Controlled NPC post-vacating lifecycle (2026-12-01)

Proposal `0091_bp07_controlled_npc_post_vacating.sql` adds `sw_police.vacate_npc_authorised_post(...)`, a command-role writer for an established, active NPC career. It requires an unbound NPC identity, an active primary BP06 service engagement, a currently occupied open appointment, complete authority/provenance and a running player-present simulation. Vacating takes effect exactly one tick after the current world tick.

The writer appends a `CAREER_POST_VACATED` simulation event and immutable BP07 `post_vacated` career event. It does not mutate the original `career_post_appointment`, end the career or alter substantive rank. The linked BP08 unit membership closes at the preceding tick because membership intervals are inclusive. The effective-dated current-post and establishment readers resolve the vacancy at the correct tick. The proposal is deliberately applied after BP07 retirement proposal 0053 in the disposable workflow because 0053 also defines the post-occupancy reader; applying 0091 earlier would allow the later replacement to overwrite the new vacancy predicate.

Acceptance file: `tests/pkg001/bp07_npc_post_vacate_acceptance.sql`. It verifies exact replay, one event only, preservation of the immutable appointment and substantive rank, no early vacancy, vacancy at the effective boundary, membership closure and rejection of a second vacating attempt.

Evidence:
- Focused BP05 disposable workflow [46619862815](https://github.com/Joshuaogri/saltwater/actions/runs/46619862815) — **passed**, including the new post-vacating acceptance step.
- Python regression [46619467617](https://github.com/Joshuaogri/saltwater/actions/runs/46619467617) — **passed**.

This closes the controlled NPC post-vacating primitive only. It does not provide autonomous NPC progression, transfer destination selection, complete staffing of a unit, duty/shift assignment, or the full deployment/return lifecycle. BP07-AT-01/02/03 therefore remain **Not run**. No production Neon change was made.


## 10. Controlled NPC inter-unit transfer (2026-12-01)

Proposal `0092_bp07_controlled_npc_post_transfer.sql` adds `sw_police.transfer_npc_between_authorised_posts(...)`. The writer requires an active, established, unbound NPC career with a currently effective source appointment, a different authorised destination, a running/player-present runtime, a next-tick effective date and complete authority/provenance. It locks source and destination posts in stable identifier order, then calls the controlled post-vacating and appointment writers inside one transaction. Exact replay returns the original destination appointment; conflicting or incomplete replay is rejected.

The source vacancy and destination appointment share one effective tick. The transfer appends a distinct `CAREER_POST_TRANSFERRED` event, plus the existing vacancy and appointment career events. It does not edit or close the immutable source appointment row, end the career, or alter substantive rank. The BP08 membership trigger closes the old unit membership at the preceding inclusive tick and creates the new primary membership at the transfer tick. The test moves a Constable-level NPC from Patrol to Traffic, verifies the distinct unit IDs and both membership histories, and proves that the old Patrol post can subsequently be occupied by another NPC.

Proposal 0092 also resolves a historical occupancy constraint: the open-row unique index on post appointments would have prevented reuse of an immutable appointment row after an append-only vacancy event. It is replaced by a post-row-locking effective-time occupancy guard. The post-appointment history trigger now validates occupancy at the appointment's effective tick, so a successor can occupy a vacated post without mutating the predecessor's history. The current-post view exposes the appointment identity needed for source validation.

Acceptance file: `tests/pkg001/bp07_npc_post_transfer_acceptance.sql`.

Evidence:
- Focused BP05 disposable workflow [46621229550](https://github.com/Joshuaogri/saltwater/actions/runs/46621229550) — **passed**. Steps 37–41 all passed, including NPC fixture preparation, concurrent NPC appointment retries/competing claims, immutable rank transition, post-vacating, and the new inter-unit transfer/successor-reoccupation acceptance.
- This is disposable PostgreSQL acceptance only. Production Neon was not modified.

This completes the controlled post-to-post NPC transfer primitive, not the whole staffed/deployable unit lifecycle. Duty roster and shift assignment, autonomous NPC career progression, unit resource readiness and operational deployment/return remain separate work.


## 11. Effective-tick unit readiness and rank-qualified supervision (2026-12-01)

Proposal `0093_bp07_effective_unit_supervisory_readiness.sql` replaces the readiness projections so they answer from the current simulation tick rather than treating open-ended rows as automatically current.

- Unit status selects only the latest status event effective at or before the current world tick.
- Resource readiness counts only active allocations whose effective interval includes the current tick, with assets currently allocated and serviceable.
- Crew readiness checks membership start, planned end and actual end ticks; active/probationary BP06 service; and effective BP05 post ownership.
- Memberships are resolved through the effective post-owner ledger, not the immutable/stale `unit_membership.unit_id` captured when the appointment was first made. This preserves the existing BP05 reorganisation contract.
- Primary, attachment and temporary-task-group memberships can contribute to the operational crew count; liaison-only membership does not.
- Rank-qualified supervisory presence is calculated from the current substantive career rank and rank group. A dispatchable unit requires at least one member at supervisory, management or executive rank as well as its minimum crew.
- The readiness projection exposes the evaluated `readiness_tick`, `supervisory_members` and `supervision_eligible` values, and returns a specific reason when a unit is not ready.

The acceptance runs after the NPC transfer acceptance. It verifies that the one-member, Constable-only Patrol and Traffic fixtures remain non-deployable, with no false supervisory coverage. This test is a negative readiness gate, not yet the positive staffed-unit deployment scenario; that requires a controlled supervisor appointment, an explicit available status, a ready resource pool and the deployment lifecycle.

Acceptance file: `tests/pkg001/bp07_effective_unit_supervisory_readiness_acceptance.sql`.

Evidence: focused BP05 disposable workflow [46622867442](https://github.com/Joshuaogri/saltwater/actions/runs/46622867442) — **passed**, all 45 steps, including the BP05 coordinated reorganisation regression and the new BP07 effective-readiness acceptance. No production Neon changes were made.


## 12. Positive Patrol supervisory readiness (2026-12-01)

The new disposable acceptance uses the Sergeant rank established by the BP07 rank-transition fixture, appoints that NPC through the controlled authorised-post writer to a vacant Patrol Unit Supervisor post, and verifies the BP08 membership created by the existing trigger. An explicit effective-tick available status is recorded. Patrol readiness must report two active members, one substantive rank-qualified supervisor, staffing and supervision eligibility, serviceable/effective resource readiness, dispatch eligibility and the ready reason. Traffic remains non-dispatchable with one Constable, no supervisor and no verified available status.

Acceptance: tests/pkg001/bp07_positive_patrol_supervisory_readiness_acceptance.sql.

Evidence: focused BP05 disposable workflow [46624601512](https://github.com/Joshuaogri/saltwater/actions/runs/46624601512) passed all 45 steps, including positive Patrol readiness, effective-tick negative readiness and BP05 coordinated reorganisation regression. This verifies the positive readiness gate, not yet BP07 gameplay acceptance across the BP11 creation writer.

## 14. Positive Patrol authorised creation-to-return integration (2026-12-01)

The PKG-001 BP10 acceptance now uses the canonical Patrol unit with a two-person minimum crew: one Constable and one Sergeant appointed to the authorised Unit Supervisor post. The test records effective availability and requires BP07 readiness to confirm two active members, one rank-qualified supervisor, eligible staffing and supervision, serviceable/effective resources and dispatch eligibility before BP11 creation is attempted.

The BP11 authorised creation writer is now exercised against that ready unit and an assessed BP12 incident. Acceptance verifies:
- unavailable Traffic is rejected;
- an understrength Patrol crew is rejected;
- the authorised creation writer creates the deployment and assigns the full crew;
- exact creation replay returns the same deployment and source event without duplicate authorisation history;
- a second active deployment cannot reserve the same Patrol crew;
- issue, acknowledgement, mobilisation, operational start and completion/return are recorded;
- acknowledgement is mirrored into the BP12 operational timeline with provenance;
- crew memberships are released on return and Patrol availability is restored.

The disposable acceptance remains rollback-only. Proposal `0093_bp07_effective_unit_supervisory_readiness.sql` is now applied in PKG-001 after the BP05 temporal post-ownership reader. Proposal `0032_bp11_authorised_deployment_creation.sql` also qualifies its unit-profile and readiness lookups to avoid PL/pgSQL output-column ambiguity discovered by this integration.

Evidence: PKG-001 run [46630478276](https://github.com/Joshuaogri/saltwater/actions/runs/46630478276), step 21 passed with the positive and negative integration assertions. At the time of this reconciliation, the full workflow is still completing the BP04 20,000-name reservation step; no overall workflow pass is claimed. No production Neon change was made.

**Acceptance status:** BP07-AT-01 and BP07-AT-02 now Pass. BP07-AT-03 remains Not run because the current deployment lifecycle does not yet assign/reserve a vehicle against a deployment or prove vehicle double-booking prevention. Crew reservation, release and double-booking rejection are verified. BP07 remains PARTIAL; no blanket staffing or 480-post fill has been fabricated.

## 13. BP11 deployment/unit-state synchronisation and lifecycle E2E (2026-12-01)

Proposal 0094_bp11_deployment_unit_state_synchronisation.sql replaces the BP11 transition writer while preserving its status transition contract and BP12 acknowledgement mirror. An issued order changes the BP08 unit state to committed; mobilisation changes it to deployed. Completion, cancellation, stand-down, rejection and reassignment release every unreleased deployment-member assignment. The unit returns to available only when its latest state is still deployment-controlled (committed or deployed), so a separate out-of-service, training or administrative status is not overwritten. The writer remains invoker-scoped and exact idempotent replay returns the original event without duplicating status or release records.

The PKG-001 workflow applies proposal 0094 after the existing BP11 writers and runs a dedicated writer acceptance. The BP10 field-activity acceptance now also runs a BP11 lifecycle scenario through issue, acknowledgement, mobilisation, operational start and completion/return, verifies exact issue replay, BP12 dispatch acknowledgement provenance, crew release and restored unit availability. The disposable crew fixture now records a substantive Constable rank before post appointment and selects posts whose authorised rank range includes Constable.

Evidence: PKG-001 workflow [46625595699](https://github.com/Joshuaogri/saltwater/actions/runs/46625595699) passed the BP11 state-synchronisation acceptance and the combined BP10/BP11/BP12 end-to-end acceptance step. The full workflow was still running at the time of this update; its overall conclusion is not represented as passed. No production Neon change was made.

BP07-AT-01/02/03 remain Not run: the positive unit-readiness test and deployment lifecycle test are now evidenced as separate vertical slices, but the BP11 authorised creation writer has not yet been exercised in the same end-to-end path from a positively ready unit through final return. No blanket unit staffing or 480-post fill has been fabricated.

## 5. Positive deployment and exclusive vehicle reservation verified (2026-12-01)

The current PKG-001 disposable PostgreSQL run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128) passed the BP07 integrated steps:
- Step 19: BP11 exclusive deployment vehicle reservation and release.
- Step 22: BP10 field activity, BP11 authorised deployment lifecycle and BP12 arrival bridge.

Proposal `0095_bp11_deployment_vehicle_reservation.sql` adds a minimal deployment-resource reservation ledger and append-only event history. The controlled assignment writer accepts only an authorised deployment and a serviceable vehicle actively allocated to the same unit. A partial unique index prevents one vehicle from being reserved by two unreleased deployments. Assignment replay returns the original assignment/event. A terminal deployment event releases the reservation atomically, without releasing the vehicle from its unit pool. Acceptance proves a competing deployment cannot double-book the vehicle and that the returned vehicle can be assigned to a subsequent deployment.

Together with the positive Patrol readiness and deployment-to-return evidence, BP07-AT-01, AT-02 and AT-03 are now Pass. BP07 remains PARTIAL as a wider division: shift/duty assignment, patrol beat/coverage and broader NPC patrol gameplay remain incomplete. The full PKG-001 workflow is still running later BP04/NPC-dispatch checks at this snapshot; no overall workflow pass is claimed. Production Neon remains unchanged.


## 6. Latest integrated verification (2026-12-01)

The corrected BP12 exact-replay fixture and BP10 primary-location assertion now pass in PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128). Step 22 passes exclusive deployment vehicle reservation/release; step 25 passes the positive Patrol, BP11 authorised deployment lifecycle, BP10 field activity and BP12 arrival/resolution bridge. BP07-AT-01/02/03 are therefore Pass. The run is still executing the separate BP04 20,000-name acceptance at this snapshot, so no overall PKG-001 pass is claimed. Production Neon remains unchanged.
