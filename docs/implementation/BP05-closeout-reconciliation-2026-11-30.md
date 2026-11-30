# BP-05 closeout reconciliation

**Date:** 2026-11-30  
**Branch:** `main`  
**Purpose:** close BP-05 without adding new architecture or duplicating systems owned by other blueprint divisions.

## Verified BP-05 implementation

The current source and passing disposable acceptance establish the following:

- **Institutional baseline:** one police service, four command portfolios, 12 divisions, 31 units, 48 components, 47 initial reporting links, nine ranks, 24 position definitions and 500 authorised posts.
- **Structural controls:** temporal hierarchy/reporting, function ownership, cycle/overlap rejection, append-only change history and controlled coordinated reorganisation.
- **Command continuity:** ordinary command succession, acting authority, handover, effective-tick dispatch, historical authority resolution and reorganisation rollback/concurrency.
- **Chief lifecycle:** service-year cohort selection, top-three substantive-rank shortlist, interview persistence, authenticated player decisions, evidence-backed NPC renewal, accepted renewal lineage, rejected-renewal succession and mandatory-retirement succession.
- **Cross-blueprint readers already verified:** BP03 historical population life/scope; BP06 personnel reporting; BP08 post ownership; BP09 resource readiness; BP35/BP37 paused-clock handling; BP42 scoped permission and player renewal boundary.

Evidence:
- Focused BP-05 architecture workflow: [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407) — passed.
- Full Python regression: [46483169514](https://github.com/Joshuaogri/saltwater/actions/runs/46483169514) — passed.
- Historical population and graph dependency verification: [46477932627](https://github.com/Joshuaogri/saltwater/actions/runs/46477932627) — passed.
- Authenticated player/NPC Chief lifecycle E2E: [46479036642](https://github.com/Joshuaogri/saltwater/actions/runs/46479036642) — passed.
- Paused-clock lifecycle acceptance: [46480027092](https://github.com/Joshuaogri/saltwater/actions/runs/46480027092) — passed.
- BP42 player renewal boundary: [46481840406](https://github.com/Joshuaogri/saltwater/actions/runs/46481840406) — passed.

All of these are source/disposable-environment validations. They do not represent a production Neon migration or seed.

## Remaining closeout checks — no new subsystem work

| Closeout item | Owner | Required evidence / boundary |
|---|---|---|
| Filled-post/person identity, actual opening cohort and workforce totals | BP03/BP06 | Reconcile the approved 500-person cohort to canonical people, personnel, post occupancy and the population cap. BP-05 must not seed people or duplicate personnel records. |
| Roster, attendance, deployment and operational command consumers | BP08/BP10–BP16/BP33 | Confirm they consume effective-dated BP-05 structure and BP06/BP08 personnel/post records. Do not recreate operational command or roster systems in BP-05. |
| Funded-post distinction and financial authority | BP34 (with BP05 post structure) | AC-C02 names funded separately from vacant/frozen/filled/abolished. The current BP05 post-status enum does not include a funded state. Resolve this through a BP34-owned funding reference/status contract; do not add a second finance ledger. |
| Professional standards independence and final findings | BP31 | Confirm independent ownership, conflict/self-review restrictions and a final-finding interface. Allegations remain unscored evidence, not findings. |
| Qualification and academy eligibility | BP32 | Confirm authoritative qualification checks and the age-35 inclusive academy admission boundary. BP05 consumes awards; it does not own them. |
| Employment/attendance reconciliation | BP33 | Confirm headcount and workforce measures reconcile without duplicate counts. |
| Restricted organisational/personnel reads | BP42 | Audit the remaining read surfaces for purpose, scope and least privilege. The tested permission-grant reader and player renewal boundary are already closed; do not reopen them. |
| Provenance, historical references and change governance | BP38/BP44/BP30 | Confirm existing event, version, governance and audit records are sufficient for downstream consumers. Reuse them; do not introduce another audit ledger. |
| Interagency purpose and jurisdiction boundaries | BP01/BP27/BP30 and relevant operational owners | Verify each implemented relationship has source authority, scope and time validity, and cannot create another playable jurisdiction. |

## Acceptance status

- **Verified:** BP05 structural baseline, hierarchy integrity, functional coverage, controlled reorganisation, graph dependency negative paths, concurrency/rollback, Chief lifecycle, BP03 historical eligibility, BP06/BP08/BP09 readers, BP35/BP37 pause controls and the specific BP42 controls listed above.
- **Partial / dependent:** AC-C02 funded-post distinction; AC-C03–C05 live cohort and cross-domain workforce reconciliation; AC-C06 qualification evidence; AC-E02–E04 owner interfaces; AC-F01–F03 remaining restricted-read/audit reconciliation; AC-F06 complete traceability across the final matrix; and the relevant interagency checks.
- **Not a BP05 implementation task:** creating BP31 findings, BP32 qualifications, BP34 funding, BP33 employment records, BP06 personnel or BP08 deployments inside BP05.

## Closeout rule

Do not add more BP05 features, new architecture, duplicate ledgers or repeated tests for already-passing paths. Finish only the owner-interface checks above, record each result against its owning blueprint, and then issue the final BP05 acceptance status. Until those dependent criteria are evidenced, retain the honest status **PARTIAL — BP05 core implementation verified; cross-blueprint acceptance pending**.

Production Neon remains unchanged.


## BP03/BP06/BP07/BP08 staffing and post-occupancy reconciliation — 2026-11-30

**Result: the data contract and disposable cohort test exist, but the real opening cohort and occupied-post chain do not yet exist.**

### What is present

- `data/people/saltwater-opening-police-person-seed-v1.json` contains 500 deterministic, unique name candidates. The manifest explicitly records `CANDIDATES_ONLY_NO_BP03_PERSON_ROWS_CREATED`, `PENDING_SW_UNS_001_AUTHORITATIVE_DATABASE_RESERVATION`, `NOT_ASSIGNED_PENDING_BP05_BP06_STAFFING_ALLOCATION` and `production_import_authorized=false`.
- **SW-UNS candidate-name collision preflight is already passed:** disposable workflow [46040287960](https://github.com/Joshuaogri/saltwater/actions/runs/46040287960) temporarily created and reserved all 500 police names and all 9,000 civilian names, verified unique IDs/reservations and no cross-cohort duplicate names, then rolled back the transaction. This closes the disposable name-collision validation; it does **not** create persistent canonical people or permanent production reservations.
- BP06 proposal `0033_bp06_opening_personnel_cohort.sql` accepts exactly 500 existing BP03 person IDs and creates BP06 dossiers/service engagements. It does not create BP03 people, assign categories in the source seed, fill posts or create BP08 memberships.
- The disposable cohort acceptance passed in workflow [45868150806](https://github.com/Joshuaogri/saltwater/actions/runs/45868150806). It uses 500 synthetic canonical people in a rollback-scoped fixture, checks the 500 BP06 dossiers/service numbers and idempotency, confirms population delta zero, and confirms all 500 posts remain vacant with zero BP07 appointments and BP08 memberships. This is proof of the provisioning contract, not proof that the real opening cohort has been provisioned.
- BP07 proposal `0047_bp07_sequential_post_occupancy.sql` defines effective-dated career appointments and sequential occupancy. BP08 proposal `0048_bp08_effective_unit_membership.sql` derives unit membership from those appointments.
- BP08's temporal post-owner integration is separately verified: the focused BP05 workflow checks all 31 unit establishment rows and reconciles 480 unit-authorised posts against effective-dated BP05 ownership. This validates structural post ownership, not personnel occupancy.

### Exact remaining blocker

There are still **zero canonical BP03 person IDs in the 500-row police candidate seed**, no persistent person/name records from the preflight, zero approved personnel-category assignments in that seed, and no evidenced chain from those 500 people through BP06 dossiers to BP07 post appointments and BP08 unit memberships. The disposable SW-UNS name-collision preflight is closed, but the seed remains deliberately non-materialised and is not authorised for production import.

The next correct step is to complete the BP03 identity materialisation/name-reservation and the BP05/BP06 staffing-category allocation against the approved 500-person target. Only then can the same canonical person IDs be passed to BP06 provisioning, followed by BP07 post appointments and BP08 unit membership. Do not copy the 400/75/25 split from the disposable test fixture into canon; it was test data, not an approved staffing allocation. Do not invent person IDs, categories, post assignments or production authorisation.

**Acceptance consequence:** BP08 effective post-owner reconciliation is verified; BP03→BP06 real cohort provisioning and BP06→BP07→BP08 person/post occupancy reconciliation remain blocked by the absent canonical identity/category manifest. AC-C03–C05 therefore remain dependent/partial. Production Neon remains unchanged.


### BP05 authorised-post staffing classification derived from source — 2026-11-30

The position and slot definitions in `db/proposals/0023_bp05_police_architecture.sql` were reconciled directly, without using disposable cohort percentages. The 24 position definitions and their authorised slot counts total exactly 500 posts:

| Source position classification | Authorised posts | BP06 category mapping |
|---|---:|---|
| Explicitly `sworn` | 378 | `sworn_officer` is the direct semantic match |
| Explicitly `civilian` | 82 | `civilian_employee` is the direct semantic match |
| Explicitly `mixed` | 40 | Not determinable from the source alone |
| **Total** | **500** | **500-person target reconciles** |

The 40 mixed posts are Safeguarding Officer (20), Training Officer (10) and Custody Officer (10). Their position definitions allow sworn-rank ranges but do not specify whether every individual incumbent must be sworn, whether civilian specialists may occupy some/all slots, or the split between those cases. BP06's personnel-category constraint has no `mixed` value; it accepts `sworn_officer`, `civilian_employee`, `technical_professional`, `auxiliary` and `contractor`. Assigning all 40 to any one category would therefore introduce a policy not present in the source.

**Grounded result:** 378 sworn + 82 civilian + 40 unresolved mixed = 500 authorised posts, exactly matching the 500 candidate-person target. This replaces any reliance on the 400/75/25 disposable fixture split. It does not yet assign individual candidates, create BP03 identities, reserve persistent names, create BP06 dossiers or appoint people to posts. Production Neon remains unchanged.

**Single remaining staffing decision:** define the BP06 category rule (and, if mixed roles may contain more than one category, the split) for the 40 mixed posts. Once that rule is recorded, the 500 candidate records can receive categories consistently and flow through the existing BP03 → BP06 → BP07 → BP08 interfaces. No new BP05 subsystem is required.


### Approved opening-cohort category allocation — 2026-11-30

The user approved classifying all 40 mixed BP05 posts as sworn. The source-derived 500-post establishment therefore allocates **418 sworn officers** (378 explicitly sworn + 40 mixed) and **82 civilian employees**. A separate deterministic allocation manifest has been committed at `data/people/saltwater-opening-police-person-category-allocation-v1.json`, bound to the current candidate-seed blob SHA. It assigns candidate refs SWPSEED-000001–SWPSEED-000418 to `sworn_officer` and SWPSEED-000419–SWPSEED-000500 to `civilian_employee`. The sequence rule is an explicit reproducible cohort assignment, not a claim about individual suitability and not an assignment to a particular post, rank, unit, supervisor or duty.

This closes the opening cohort's category-allocation decision. The underlying identity seed remains candidate-only: no BP03 person IDs or persistent name reservations have been created; no BP06 dossiers or BP07 appointments/BP08 memberships have been created. The allocation manifest retains `production_import_authorized=false`; production Neon remains unchanged.
