# BP08 implementation reconciliation — 2026-12-08

**Decision:** BP08 remains PARTIAL. The new controlled components are implemented on GitHub `main`, but the original UNIT-001–UNIT-040 catalogue is not yet fully closed or fully proven.

**Scope authority:** `docs/blueprint/divisions/BP-08-UNITS-AND-DEPLOYMENT.md`, especially UNIT-001–UNIT-040.

## Existing implementation retained

- 31 canonical unit profiles and 480 authorised posts.
- Effective-dated career/post membership and post ownership reconciliation.
- Unit command-role projection using BP05 substantive and acting authority.
- Capability/qualification readiness using BP32 evidence.
- Versioned roster plans, shifts, slots, controlled NPC assignment, lifecycle, BP33 attendance/leave/work-rest and coverage shortfall.
- Protected roster read access through BP42.
- BP11/BP12 incident deployment and dispatch lifecycle integration.

The PKG-001 foundation-only fixture still correctly starts with 480 vacant posts and no fabricated incumbents. Separately, the BP03 Opening Identity Registry Acceptance workflow passed in disposable PostgreSQL in [run #48053744844](https://github.com/Joshuaogri/saltwater/actions/runs/48053744844). It materialised 500 canonical identities, 500 BP06 personnel dossiers and 500 BP07 career episodes; assigned 418 Constable ranks; then materialised the opening staffing allocation: 200 sworn and 82 civilian appointments, 282 primary unit memberships, 20 reserves and 198 progression-pool officers. It leaves 198 unit posts vacant for documented rank/qualification reasons. This is a successful disposable opening staffing allocation, not a production Neon import or write.

### Opening establishment arithmetic (reconciled)

The canonical BP05 position catalogue contains 500 authorised posts in total. Its first 20 posts are the executive/command establishment (1 Chief, 1 Deputy Chief, 2 Assistant Chiefs, 4 Commanders and 12 Division Directors); these are not part of BP08's 480 unit-post establishment. The remaining 480 BP08 posts comprise **398 sworn/mixed posts and 82 civilian posts**. The approved BP06 opening cohort contains **418 sworn officers and 82 civilian employees**. The verified initial allocation is **200 sworn appointments, 82 civilian appointments, 20 sworn reserves and 198 sworn progression-pool officers**. The 198 unfilled posts reconcile to 40 mixed specialist-policy gaps, 48 Investigator qualification gaps and 110 higher-rank posts. No civilian reserve is required.

The opening-level policy is now explicit: all 418 sworn officers enter at Constable; all 82 civilian employees use their approved civilian entry classifications. The 200 basic sworn entry posts (Patrol 150, Traffic 20, Port 15, Public Order 15) have an explicit no-additional-BP32-qualification policy; operational capability and deployment-readiness checks remain separate. The 40 mixed Safeguarding/Training/Custody posts remain `not_configured` pending specialist policy; 48 Investigator posts require verified investigative-practice qualification; 110 posts require higher substantive rank. The 82 civilian posts map to six entry families (Call Handler 20, Dispatcher 20, Intelligence Analyst 25, Recruitment Officer 5, Resource Officer 7, Records Officer 5) and require a matching effective classification. The controlled SHA-256 lottery allocates 200 sworn and 82 civilian NPCs to posts, 20 of the remaining sworn NPCs to reserve and 198 to the progression pool. The resulting 282 appointments and memberships leave 198 posts vacant. The mapping is reproducible and uses no personal attributes or candidate sequence order.

## New implementation on GitHub main

| Proposal | Implemented scope |
|---|---|
| `0246_bp08_civilian_post_classification_gate.sql` | Six position-specific civilian job families; effective-dated personnel classification records; NPC-only classification writer with BP06/BP33 authority provenance; immutable source-event-linked history; civilian post appointment guard that rejects missing or mismatched classification. The opening allocator uses the controlled writer to create 82 person-specific classifications in disposable PostgreSQL. |
| `0247_bp08_position_qualification_policy_gate.sql` | Immutable explicit position policy: 4 basic sworn entry families and 6 civilian entry families are `not_required` for additional BP32 qualification; civilians still require matching classification; Investigator is `required`; mixed specialist and higher-rank positions remain fail-closed. |
| `0248_bp08_opening_personnel_allocation_ledger.sql` | Immutable allocation ledger for every member of the 500-person opening cohort, recording 282 unit-post assignments, 20 reserve and 198 progression-pool dispositions with lottery provenance and idempotency keys. |

| Proposal | Implemented scope |
|---|---|
| `0242_bp08_geographic_attachment_lifecycle.sql` | BP02-resolved primary/support geographic responsibility; BP05 command-authority reference checks; effective-tick history; dual home/host approval for NPC temporary attachment; host supervisor must be an active NPC primary member; home post remains intact; one-time extension; return; BP37-tick expiry processor; idempotent attachment creation/extension/return |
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

These tests check installed functions, ACLs, authority/cross-owner contracts, append-only history, empty-opening safeguards and selected runtime paths. The new paused-writer test rejects four classes of BP08 state change while paused and confirms no partial rows. They do not yet substitute for positive-path end-to-end fixtures for every original UNIT scenario.

## Remaining closure blockers

1. **Opening staffing:** the BP03→BP06→BP07→BP08 disposable cohort now passes with 500 identities, 500 dossiers, 500 career episodes, 418 Constable ranks and a 500-row allocation ledger. It creates 200 sworn and 82 civilian appointments/memberships, 20 reserve records and 198 progression-pool records. The remaining 198 vacancies reconcile to 40 mixed specialist-policy gaps, 48 Investigator qualification gaps and 110 higher-rank posts.
2. **Opening roster:** no approved/published opening roster or staffed shift coverage is materialised. Existing roster plan, shift, slot, attendance and assignment systems do not prove opening coverage.
3. **Geographic data:** the writer now supports effective-dated BP02 primary/support responsibility and rejects overlapping primary claims, but no approved opening area-to-unit assignments or verified BP02 boundary-version inputs have been materialised.
4. **Attachment lifecycle and duration:** proposal `0245` reads `ticks_per_day` from the active BP37 temporal configuration and enforces a maximum 30-day initial attachment, one extension of up to 30 additional days, and a 60-day total. Structural and direct runtime trigger acceptance passed in full PKG-001 run [#48063098335](https://github.com/Joshuaogri/saltwater/actions/runs/48063098335). The standalone BP05/BP07 positive-path fixture now proves dual-authorised create, idempotent replay, one extension, return and scheduled expiry in [run #48067972878](https://github.com/Joshuaogri/saltwater/actions/runs/48067972878). The expiry processor was tightened to require the exact current BP37 tick; the test rejects early/future execution and proves due expiry is idempotent.
5. **Integrated UNIT acceptance:** complete positive and negative coverage for all 40 original scenarios remains outstanding. UNIT-011/012 now have positive attachment lifecycle evidence; UNIT-017 proves that an uncommanded Patrol unit cannot be tasked; UNIT-022 proves exact proposal replay; UNIT-023 proves out-of-order transition rejection; UNIT-024 proves stand-down releases crew and replays idempotently; UNIT-033 proves idempotent operational-status change, authorised suspension and rejection of new tasking; UNIT-037 has a passing runtime slice for paused coverage, attachment creation, status and lifecycle writes, plus paused deployment rejection. The status/lifecycle writers' event correlation arguments were corrected to pass a UUID (rather than a text unit ID) to the canonical event writer. Roster publication/assignment and every time-based membership/attachment transition still need explicit pause-boundary coverage. Remaining open scenarios include positive-path geographic coverage and deployment, draining already-active work on suspension, broader concurrency, effective-time history, permissions, cross-owner boundaries and projection rebuild.
6. **Final CI evidence:** latest full PKG-001 disposable PostgreSQL run [#48067973102](https://github.com/Joshuaogri/saltwater/actions/runs/48067973102) passed with 108 successful steps and zero failures. It includes the BP08 UNIT-001 active BP05 division-parent check, UNIT-007 unauthorised over-strength rejection, UNIT-017 no-commander tasking rejection, UNIT-037 paused-writer freeze acceptance, BP37 attachment-duration runtime guard, opening cohort/staffing and cross-blueprint integrations. The separate BP05/BP07 positive-path run [#48067972878](https://github.com/Joshuaogri/saltwater/actions/runs/48067972878) passed with 57 steps and zero failures, including the new BP08 attachment lifecycle integration. This proves the currently wired chain, not all 40 original UNIT scenarios, atomic merger/split capability or production opening operating data.

## Completion rule

Do not mark BP08 COMPLETE until the 40 original UNIT scenarios have a criterion-to-test map, all material opening inputs are either approved and materialised or explicitly excluded by an approved specification change, and the full disposable PostgreSQL chain passes after the final code changes.

## Latest runtime-test update

The BP37 duration trigger's direct runtime acceptance is included in PKG-001 and passed in [run #48063098335](https://github.com/Joshuaogri/saltwater/actions/runs/48063098335). UNIT-037 paused-writer runtime acceptance subsequently passed in full run [#48063684327](https://github.com/Joshuaogri/saltwater/actions/runs/48063684327). Both are disposable PostgreSQL evidence; the full authorised attachment lifecycle and remaining pause-sensitive roster/membership operations remain open.

## Production boundary

No production Neon schema change, migration, seed, import, roster assignment or other write was performed. All implementation and testing changes described here are GitHub source changes and disposable-CI work only.


## Candidate-source and provisioning audit

The candidate data pipeline has now been checked against the BP06 writer contract:

- `data/people/saltwater-opening-police-person-seed-v1.json` contains 500 deterministic candidate references, but its own metadata states `CANDIDATES_ONLY_NO_BP03_PERSON_ROWS_CREATED`; each record has `person_id: null`, `personnel_category: null`, and pending authoritative name reservation.
- `data/people/saltwater-opening-police-person-category-allocation-v1.json` assigns 418 candidate references to sworn and 82 to civilian categories only.
- `data/people/saltwater-opening-police-initial-staffing-allocation-v1.json` maps all 500 candidate references to 282 unit posts, 20 reserve and 198 progression-pool dispositions using a reproducible SHA-256 lottery; it is explicitly disposable-only.
- BP06 proposal `0033` requires exactly 500 already-existing BP03 `person_id` values and category values, all living/included and not the human-player identity. Its controlled writer does not create BP03 people, ranks, BP07 careers, BP08 memberships or post appointments.
- The BP06 provisioning runtime now passes the required third `authorised_by_principal_id` argument explicitly and refuses to proceed without `OPENING_COHORT_AUTHORISED_BY_PRINCIPAL_ID`. The focused fast-investigation workflow passed all 30 jobs in [run #2427](https://github.com/Joshuaogri/saltwater/actions/runs/48045743062).
- The BP03 Opening Identity Registry Acceptance workflow was corrected on `main` to provide its disposable `DATABASE_URL` and create an explicit active test principal before invoking the BP06 provisioner (commit `2eb696c`). It now also runs automatically on relevant `main` pushes. The resulting [run #48046394687](https://github.com/Joshuaogri/saltwater/actions/runs/48046394687) passed every step: 500 identities validated/materialised, idempotent replay verified, 500 BP06 dossiers provisioned, and 500 BP07 NPC career episodes opened. Its runtime output explicitly confirms `rank_assignments: 0`, `post_appointments: 0`, and `bp08_unit_memberships_created: 0`; production import remains unauthorised. This proves the disposable BP03→BP06→BP07 identity/personnel/career chain, but it does not allocate posts or reserves.

The opening staffing stage now passes with idempotent replay in disposable PostgreSQL run [#48053744844](https://github.com/Joshuaogri/saltwater/actions/runs/48053744844). It assigns all 418 Constables, creates 82 matching civilian classifications, appoints 200 sworn and 82 civilian NPCs, creates 282 primary unit memberships, and records 20 reserves plus 198 progression-pool officers. It leaves 40 mixed specialist posts, 48 Investigator posts and 110 higher-rank posts vacant. The allocator uses SHA-256 salts and verifies its mapping before writing; it runs twice successfully. Production Neon remains untouched.

**Latest integrated validation:** Full PKG-001 run [#48063098335](https://github.com/Joshuaogri/saltwater/actions/runs/48063098335) completed successfully with 107 steps and zero failures. It includes the BP08 UNIT-001 active BP05 division-parent check and BP37 attachment-duration runtime acceptance. This does not close the remaining UNIT scenarios or represent a production Neon deployment.
