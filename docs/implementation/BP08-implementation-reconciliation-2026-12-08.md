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

The original BP08 empty-opening fixture still correctly has 480 vacant posts, no fabricated incumbents and no verified operational unit availability. Separately, the BP03 Opening Identity Registry Acceptance workflow passed in disposable PostgreSQL on 2026-12-08: [run #48046394687](https://github.com/Joshuaogri/saltwater/actions/runs/48046394687). It materialised 500 canonical BP03 identities, provisioned 500 BP06 personnel dossiers (418 sworn, 82 civilian), and opened 500 BP07 NPC career episodes. Its explicit result is 0 substantive rank assignments, 0 post appointments and 0 BP08 unit memberships. This is a successful disposable end-to-end identity/personnel/career chain, not a production Neon import or an opening staffing allocation.

### Opening establishment arithmetic (reconciled)

The canonical BP05 position catalogue contains 500 authorised posts in total. Its first 20 posts are the executive/command establishment (1 Chief, 1 Deputy Chief, 2 Assistant Chiefs, 4 Commanders and 12 Division Directors); these are not part of BP08's 480 unit-post establishment. The remaining 480 BP08 posts comprise **398 sworn/mixed posts and 82 civilian posts**. The approved BP06 opening cohort contains **418 sworn officers and 82 civilian employees**. Therefore the only category-consistent opening allocation is **398 sworn to BP08 sworn/mixed posts, 82 civilian to BP08 civilian posts, and 20 sworn retained as reserve/unposted**. No civilian reserve is required.

This is an establishment arithmetic decision, not evidence that named personnel have been matched to posts. The opening-level policy is now explicit: all 418 sworn officers enter at Constable; all 82 civilian employees use their approved civilian entry classifications. Civilian employees may be appointed only to civilian posts compatible with their classification. Constables may be appointed only to sworn/mixed posts whose position definition permits Constable and whose capability requirements are met. Twenty sworn officers remain reserve/unposted. Posts requiring a higher substantive rank, an acting/command appointment or a specialist qualification remain vacant until normal gameplay progression supplies a valid candidate. The BP05 position catalogue now gives a tested rank/qualification boundary: 288 unit posts have rank ranges that include Constable. Of those, 48 have explicit qualification requirements for which the opening cohort has no verified awards; the remaining 240 have no position-specific qualification policy recorded and are therefore `not_configured`, not a verified pass. A further 110 sworn/mixed posts require a rank above Constable. Consequently no sworn post is yet proven fully appointable: the 240 need an explicit qualification-policy decision, the 48 need verified qualification evidence, and the 110 require normal progression. The 82 civilian posts map to six job families: 20 call handlers, 20 dispatchers, 25 intelligence analysts, 5 recruitment officers, 7 resource officers and 5 records officers. Proposal `0246` stores those position requirements and blocks a civilian appointment unless the person has the matching effective classification. It deliberately seeds no person-specific civilian classifications. All 418 sworn NPCs now receive initial Constable rank in disposable PostgreSQL; no personnel-to-post or reserve-person mapping is yet materialised.

## New implementation on GitHub main

| Proposal | Implemented scope |
|---|---|
| `0246_bp08_civilian_post_classification_gate.sql` | Six position-specific civilian job families; effective-dated personnel classification records; NPC-only classification writer with BP06/BP33 authority provenance; immutable source-event-linked history; civilian post appointment guard that rejects missing or mismatched classification. No individual classification assignments are seeded. Structural acceptance reconciles all 82 civilian unit posts and the rank/qualification boundaries; a rolled-back runtime acceptance proves matching classifications permit appointment and mismatches fail closed. |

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

These tests check installed functions, ACLs, authority/cross-owner contracts, append-only history and empty-opening safeguards. They do not yet substitute for positive-path end-to-end fixtures for every original UNIT scenario.

## Remaining closure blockers

1. **Opening staffing:** the BP03→BP06→BP07→BP08 disposable cohort passed (500 identities, 500 dossiers, 500 career episodes, 418 initial Constable ranks). It produced 0 post appointments and 0 BP08 memberships. The tested position boundary is 288 Constable-rank-fit posts, of which 240 have no qualification policy recorded and 48 have explicit unverified qualification requirements; 110 posts require a higher rank. The 82 civilian posts have mapped job families but no individual employee classifications. Candidate-to-post matching, 20 reserve IDs and civilian classification assignments are not materialised.
2. **Opening roster:** no approved/published opening roster or staffed shift coverage is materialised. Existing roster plan, shift, slot, attendance and assignment systems do not prove opening coverage.
3. **Geographic data:** the writer now supports effective-dated BP02 primary/support responsibility and rejects overlapping primary claims, but no approved opening area-to-unit assignments or verified BP02 boundary-version inputs have been materialised.
4. **Attachment duration:** proposal `0245` now reads `ticks_per_day` from the active BP37 temporal configuration and enforces a maximum 30-day initial attachment, one extension of up to 30 additional days, and a 60-day total. Structural acceptance passed in run #2460. A direct runtime trigger test was added; run #2467 exposed an assertion-message mismatch and the test was corrected. Run #2469 is validating the corrected test. The authorised create/extend/return/expiry command lifecycle still needs positive-path end-to-end acceptance.
5. **Integrated UNIT acceptance:** complete positive and negative coverage for all 40 original scenarios, including concurrency, paused simulation, effective-time history, permissions, cross-owner boundaries and projection rebuild, remains outstanding.
6. **Final CI evidence:** full PKG-001 disposable PostgreSQL run [#2458](https://github.com/Joshuaogri/saltwater/actions/runs/48041390346) passed on the latest initial-opening policy reconciliation commit [01f42b3](https://github.com/Joshuaogri/saltwater/commit/01f42b359afcfb5bfd6eb050db65fefc50ec0f4f). The run includes geographic/attachment, deployment-order, unit-status/dissolution, unit-profile integrity, effective BP07/BP08 staffing-readiness, NPC post appointment/concurrency/transfer and BP05 fail-closed merger/split boundary acceptance. This proves the currently wired chain, not all 40 original UNIT scenarios, atomic merger/split capability or opening operating data.

## Completion rule

Do not mark BP08 COMPLETE until the 40 original UNIT scenarios have a criterion-to-test map, all material opening inputs are either approved and materialised or explicitly excluded by an approved specification change, and the full disposable PostgreSQL chain passes after the final code changes.

## Latest runtime-test update

The BP37 duration trigger's direct runtime acceptance is now included in the PKG-001 workflow. The first attempt correctly reached the trigger's single-extension rejection but expected the wrong error text; the assertion was corrected to match the canonical guard message. See [run #2467](https://github.com/Joshuaogri/saltwater/actions/runs/48043344707) (failed test assertion) and [run #2469](https://github.com/Joshuaogri/saltwater/actions/runs/48043954758) (corrected full run passed). The runtime duration invariant is now verified in disposable PostgreSQL; the full authorised attachment lifecycle remains open.

## Production boundary

No production Neon schema change, migration, seed, import, roster assignment or other write was performed. All implementation and testing changes described here are GitHub source changes and disposable-CI work only.


## Candidate-source and provisioning audit

The candidate data pipeline has now been checked against the BP06 writer contract:

- `data/people/saltwater-opening-police-person-seed-v1.json` contains 500 deterministic candidate references, but its own metadata states `CANDIDATES_ONLY_NO_BP03_PERSON_ROWS_CREATED`; each record has `person_id: null`, `personnel_category: null`, and pending authoritative name reservation.
- `data/people/saltwater-opening-police-person-category-allocation-v1.json` assigns 418 candidate references to sworn and 82 to civilian categories. Its assignment is category-only, not a person-to-post, rank, unit, supervisor or duty assignment.
- BP06 proposal `0033` requires exactly 500 already-existing BP03 `person_id` values and category values, all living/included and not the human-player identity. Its controlled writer does not create BP03 people, ranks, BP07 careers, BP08 memberships or post appointments.
- The BP06 provisioning runtime now passes the required third `authorised_by_principal_id` argument explicitly and refuses to proceed without `OPENING_COHORT_AUTHORISED_BY_PRINCIPAL_ID`. The focused fast-investigation workflow passed all 30 jobs in [run #2427](https://github.com/Joshuaogri/saltwater/actions/runs/48045743062).
- The BP03 Opening Identity Registry Acceptance workflow was corrected on `main` to provide its disposable `DATABASE_URL` and create an explicit active test principal before invoking the BP06 provisioner (commit `2eb696c`). It now also runs automatically on relevant `main` pushes. The resulting [run #48046394687](https://github.com/Joshuaogri/saltwater/actions/runs/48046394687) passed every step: 500 identities validated/materialised, idempotent replay verified, 500 BP06 dossiers provisioned, and 500 BP07 NPC career episodes opened. Its runtime output explicitly confirms `rank_assignments: 0`, `post_appointments: 0`, and `bp08_unit_memberships_created: 0`; production import remains unauthorised. This proves the disposable BP03→BP06→BP07 identity/personnel/career chain, but it does not allocate posts or reserves.

The initial rank-assignment stage now passes with idempotent replay in disposable PostgreSQL run [#48050305676](https://github.com/Joshuaogri/saltwater/actions/runs/48050305676), assigning Constable to all 418 sworn NPCs without creating persistent post appointments. The same run executes the civilian classification positive/mismatch acceptance inside a transaction and rolls it back: matching classification succeeds; mismatched classification is rejected; Patrol without an explicit qualification policy is blocked; Investigator without a verified award is blocked. Next, resolve the 240 rank-fit posts' missing qualification-policy status, obtain verified awards for the 48 qualification-controlled posts, and create person-specific BP06/BP33 civilian classification records for the 82 civilian employees. Then run a controlled candidate-to-post and reserve allocation using actual IDs and approved criteria. Only then can BP07 `appoint_npc_to_authorised_post` create memberships. No arbitrary seed-order assignment or production import is authorised.
