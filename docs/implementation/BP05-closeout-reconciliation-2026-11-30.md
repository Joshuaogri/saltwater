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


## Superseding evidence reconciliation — 2026-11-30 (latest main)

This section supersedes earlier statements in this document that the opening cohort has no canonical BP03 identities/category allocation, and corrects the scope of the remaining BP05 closeout items. Earlier sections are retained as historical snapshots, not current status.

### Newly verified opening-cohort chain

- The approved category allocation is **418 sworn / 82 civilian**; the earlier statement that the mixed-role category decision was still open is obsolete.
- Disposable workflow [46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117) passed the complete BP03-to-BP06 source path: 500 canonical BP03 identities, SW-UNS name reservations, active-police-service population qualification, idempotent re-import, and 500 BP06 personnel dossiers/service engagements. The reported population count is 500, with 418 sworn and 82 civilian.
- Disposable workflow [46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055) then passed creation of 500 BP07 established NPC career episodes and 500 career-opening history events.
- Neither workflow created substantive ranks, authorised-post appointments or BP08 unit memberships. The people/personnel/career cohort is therefore evidenced in disposable PostgreSQL; post occupancy and unit deployment are not.
- These are disposable acceptance results only. They do not mean production Neon was seeded or that production import is authorised.

### BP05 acceptance ownership correction

The acceptance matrix must not treat every named upstream/downstream interface as BP05-owned implementation. BP05 owns the institutional structure, authority model, post definitions, command continuity, structural change and Chief selection/term policy. Other divisions own the authoritative records and workflows explicitly assigned to them in the blueprint. BP05 must expose and consume their contracts, and verify integrations where available; it must not recreate their systems or hold unrelated implementation work as a BP05 feature task.

| Acceptance criteria | Correct closeout treatment |
|---|---|
| AC-A01–A06; AC-B01–B05 | BP05 structural baseline, typed relationships, hierarchy/authority controls and effective-time resolution are covered by focused BP05 workflow [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407). |
| AC-C01 | BP05 owns post definitions, eligibility, reporting and status; structural establishment/post-reporting acceptance is included in [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407). |
| AC-C02 | BP05 owns post identity/status and establishment; funded-post financial authority is a BP34 interface. Do not add a BP05 finance ledger. A distinct funded state/reference must be evidenced at the BP05/BP34 boundary before this criterion is called fully closed. |
| AC-C03 | Conditional on a post being filled. The 500 BP03/BP06 identities now exist in disposable acceptance, but no posts are occupied; therefore the actual person-to-filled-post link is not yet exercised. BP06 owns personnel identity; BP07 owns career/post appointment. |
| AC-C04 | 500-person subset and 418/82 categories are verified in disposable BP03/BP06 cohort workflow [46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117). This is not a production seed. |
| AC-C05 | Full workforce-summary reconciliation across BP06, BP08 and BP33 is not yet evidenced; the 500-person BP06 cohort and BP07 episodes exist only in disposable acceptance, and no BP08 post occupancy exists. This is a cross-blueprint dependency, not a request for BP05 to create those systems. |
| AC-C06–C07 | Qualification eligibility belongs to BP32 and career/post appointment controls belong to BP07. BP05 must consume their authoritative result; no new BP05 qualification or career subsystem is warranted. Full occupied-post acceptance remains dependent on those owners. |
| AC-D01–D07 | Command succession, acting authority, organisational handover, effective-time resolution, controlled coordinated structure changes, rollback/concurrency and paused-clock protection are covered by focused BP05 workflow [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407). Operational incident command remains with BP08/BP12 and is not to be duplicated in BP05. |
| AC-E01 | BP30 governance authority records and the BP05 decision resolver are included in [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407). |
| AC-E02–E04 | BP31, BP32 and BP33 own their respective standards, qualification and employment/attendance records. BP05 only needs stable structural interfaces and consumption; no duplicate casework, qualification or HR implementation. End-to-end owner evidence remains a dependency where not yet present. |
| AC-E05–E06 | Interagency authority/scope/time-validity and external-jurisdiction boundary require their owning BP01/BP27/BP30 and operational interfaces. They are not grounds to build another BP05 subsystem. Record as external interface verification, not BP05 feature work. |
| AC-F01 | Specific BP42 purpose/scope permission and player Chief-renewal boundaries passed in [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407) and [46481840406](https://github.com/Joshuaogri/saltwater/actions/runs/46481840406). Do not reopen those tested paths. |
| AC-F02 | Recipient-specific field-redaction and hidden-truth regression suites passed in full Python regression [46483169514](https://github.com/Joshuaogri/saltwater/actions/runs/46483169514). |
| AC-F03–F05 | Append-only structural events, versioned component/reporting history, historical authority resolution and reorganisation controls are covered by [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407). |
| AC-F06 | Source and workflow evidence exists, but the final requirement-to-test traceability matrix still needs a criterion-by-criterion closeout record; do not infer it solely from a green workflow. |
| AC-G01–G03; AC-G05–G12 | Single-player/NPC rules, cohort ordering, top-three substantive-rank shortlist, Chief renewal/retirement lifecycle and mandatory-retirement succession have Python and disposable database/runtime coverage in [46483169514](https://github.com/Joshuaogri/saltwater/actions/runs/46483169514) and [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407). |
| AC-G04 | Academy admission-age enforcement is BP32-owned. BP05 records the boundary but must not implement the academy admission system. |

### Current BP05 closeout position

The focused BP05 architecture workflow [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407) passed its 36-step job, including the structural baseline, authority/governance, BP06/BP08/BP42/BP03 readers, coordinated reorganisation, Chief lifecycle, retirement, concurrency and paused-clock paths. Full Python regression [46483169514](https://github.com/Joshuaogri/saltwater/actions/runs/46483169514) passed. The separate cohort workflows [46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117) and [46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055) passed the disposable BP03/BP06/BP07 opening cohort chain.

**Do not describe the following as BP05 implementation tasks:** creating BP31 findings, BP32 qualifications/admission decisions, BP33 employment records, BP34 finance records, BP06 personnel dossiers, BP07 career appointments, or BP08 rosters/deployments. BP05 must only complete its own contracts and verify the interfaces it consumes.

**Genuine BP05 closeout items still requiring explicit evidence:** (1) the BP05/BP34 funded-post status/reference boundary for AC-C02; (2) a real occupied-post acceptance path for AC-C03 and AC-C07 once BP07 appointments are available; (3) final cross-domain workforce reconciliation for AC-C05 when BP08/BP33 records exist; (4) final criterion-to-test traceability for AC-F06; and (5) interagency interface evidence for AC-E05/E06 where the owning blueprints expose it. The academy, professional-standards, qualification and employment systems remain external owner dependencies, not BP05 implementation work.

Production Neon remains unchanged; no production import is authorised by these disposable tests.


## Criterion traceability inventory created — 2026-11-30 (superseding update)

The criterion-level BP05 matrix is now recorded in [BP05 criterion-to-test traceability matrix](BP05-criterion-to-test-traceability-2026-11-30.md). It maps all 49 AC-A01–AC-G12 criteria to their owning blueprint, implementation sources, test files/workflow evidence and current evidence status.

This closes the documentation task of locating and mapping the criteria; it does **not** close AC-F06 acceptance because the matrix explicitly identifies criteria whose required behavioural evidence is still missing. In particular, AC-C02 has no active BP34 owner in the streamlined BP01–BP15 scope; AC-C03/C07 lack an executed occupied-post path; AC-C05 and AC-E02–E06 depend on external owner interfaces; AC-G04 is BP32-owned. No BP34 finance subsystem or duplicate owner system is to be created.

The next BP05 technical acceptance slice is a disposable PostgreSQL occupied-post scenario using canonical BP03 identity, BP06 personnel/career and BP07 post appointment records. It must prove a valid appointment, reject invalid eligibility and overlapping/double occupancy, and preserve sequential effective-time history. Production Neon remains unchanged.


## Occupied-post evidence clarification — 2026-11-30

The criterion matrix review identified an existing positive-path fixture that earlier closeout wording understated. `tests/pkg001/bp05_command_succession_positive_path_acceptance.sql`, executed by successful BP05 workflow 46483169407, creates canonical BP03 fixture people, BP06 personnel dossiers, BP07 NPC career episodes, substantive ranks and post appointments. It proves a filled-post/personnel chain for the tested fixture and exercises sequential occupation of one post by two NPCs in non-overlapping intervals (first appointment through tick 9; successor from tick 10).

Accordingly, AC-C03 is recorded as **Verified — disposable positive-path fixture** in the traceability matrix. This does not mean all 500 opening cohort members have post appointments. AC-C07 remains **Partial** because the positive sequential path is tested, but a deliberately overlapping appointment rejection assertion is still needed. AC-C06 also remains dependent on a qualification-owner contract and a negative underqualified-appointment test. The next code/test slice should add those negative-path assertions rather than recreate the existing positive fixture.


## Sequential-post double-fill rejection verified — 2026-11-30

The positive-path BP05 acceptance fixture now includes an explicit overlapping-appointment negative case. It first proves two appointments can succeed sequentially on one authorised post (the first ends at tick 9; the successor starts at tick 10), then attempts a third appointment whose interval overlaps the first and asserts that the database rejects it. The updated BP05 workflow step **“Verify positive-path NPC succession, acting command and organisational handover”** passed in run [46530092258](https://github.com/Joshuaogri/saltwater/actions/runs/46530092258), job 142241422054, step 9. AC-C07 is therefore **Verified — disposable positive and negative paths**. This does not prove the entire BP05 workflow has completed; its remaining runtime/paused-clock steps were still running at this update. Production Neon remains unchanged.


## BP05 completion recalculation after criterion-level audit — 2026-11-30

The 49-row traceability matrix now supports a reproducible count: **36 Verified, 4 Partial, 7 Blocked by external owner/scope interfaces, and 2 Not evidenced external interagency interfaces**. Nine criteria are external owner/scope dependencies rather than BP05 subsystem work (AC-C02, AC-C05, AC-C06, AC-E02–E06, AC-G04). The remaining BP05-owned/shared denominator is 40.

- Strict BP05-owned/shared completion: **36/40 = 90.0% fully verified**.
- Evidence-weighted BP05-owned/shared completion: **95.0%**, giving half credit to each of four Partial criteria.
- Strict full BP05 specification evidence: **36/49 = 73.5%**.
- Evidence-weighted full specification coverage: **77.6%**.

These measures replace the earlier provisional 83.7% estimate, which did not correctly separate BP05-owned criteria from external owner/scope dependencies. The final acceptance gate remains stricter: all applicable BP05 criteria must be verified and external scope/owner decisions must be explicitly resolved.

The updated focused BP05 workflow [46530092258](https://github.com/Joshuaogri/saltwater/actions/runs/46530092258) completed successfully. Its positive-path succession step includes the newly added overlapping-post rejection assertion. Production Neon remains unchanged.


## AC-C06 substantive-rank eligibility guard verified — 2026-11-30

Proposal `db/proposals/0088_bp07_position_rank_eligibility_guard.sql` adds a BEFORE INSERT validation boundary to BP07 post appointments. At the effective appointment tick, a sworn post requires exactly one substantive rank and that rank's canonical order must fall within the position's configured minimum/maximum. A mixed post may be filled without a rank (civilian appointment); if a substantive rank is present, it must be within the configured range. The guard deliberately does not treat acting rank as substantive rank and does not claim to verify specialist qualifications.

The BP05 disposable acceptance fixture now proves that a Constable at tick 5 is rejected from a Branch Head position requiring rank order 4–7. The existing eligible appointments remain the positive path. The first run exposed two older retirement fixtures that had omitted substantive rank records; those fixtures were corrected to record the rank before appointment. The corrected complete BP05 workflow [46531750993](https://github.com/Joshuaogri/saltwater/actions/runs/46531750993) passed all 36 substantive steps, including the rank-negative assertion, mandatory-retirement successor E2E, Chief renewal E2E, concurrency tests and paused-clock checks.

AC-C06 is now **Partial — rank boundary verified; qualification owner interface outstanding**. BP32 still owns authoritative qualification awards and valid exceptions, and no such owner contract exists in active BP01–BP15. Production Neon remains unchanged.

## Revised criterion-level completion — 2026-11-30

Updated 49-criterion classification: **36 Verified, 5 Partial, 6 Blocked by external owner/scope interfaces, and 2 Not evidenced external interagency interfaces**. Eight criteria are excluded from BP05's owned/shared denominator (AC-C02, AC-C05, AC-E02–E06, AC-G04), leaving 41 BP05-owned/shared criteria.

- Strict BP05-owned/shared completion: **36/41 = 87.8% fully verified**.
- Evidence-weighted BP05-owned/shared completion: **93.9%**, counting each Partial as half.
- Strict full-spec evidence: **36/49 = 73.5%**.
- Evidence-weighted full-spec coverage: **78.6%**.

This replaces the prior 90.0%/95.0% BP05-owned/shared figures, because AC-C06 now has a tested BP07 rank boundary and is counted as Partial rather than excluded as wholly external. Mandatory qualification evidence remains outstanding.


## AC-F04 occupied-post continuity across reorganisation verified — 2026-11-30

The coordinated reorganisation acceptance fixture now creates a real disposable BP03 person, BP06 civilian personnel dossier/service engagement, BP07 career episode and substantive appointment to the Recruitment unit's authorised post before the structure change. The controlled BP05 reorganisation transfers the occupied post to Performance Assurance at tick 5.

The test proves: (1) the post is filled at tick 5 and the career appointment remains unchanged; (2) historical ownership at tick 4 remains Recruitment while effective ownership at tick 5 is Performance Assurance; (3) BP08's existing membership row is preserved; (4) BP08 `unit_readiness.active_members` follows the post's effective owner after the transfer, with the occupant counted under Performance Assurance and not the old Recruitment owner; and (5) BP08 establishment totals reconcile to BP05's effective-dated ownership resolver.

The full focused BP05 workflow [46532457347](https://github.com/Joshuaogri/saltwater/actions/runs/46532457347) passed all 36 substantive steps, including coordinated reorganisation step 14, BP08 post-owner reader step 15, Chief successor/renewal E2E and paused-clock checks. AC-F04 is now **Verified**. Production Neon remains unchanged.

## Revised criterion-level completion — 2026-11-30

The 49 criteria now classify as **37 Verified, 4 Partial, 6 Blocked by external owner/scope interfaces, and 2 Not evidenced external interagency interfaces**. Eight criteria remain outside BP05's owned/shared denominator (AC-C02, AC-C05, AC-E02–E06, AC-G04), leaving 41 BP05-owned/shared criteria.

- Strict BP05-owned/shared completion: **37/41 = 90.2% fully verified**.
- Evidence-weighted BP05-owned/shared completion: **95.1%**, counting each Partial as half.
- Strict full-spec evidence: **37/49 = 75.5%**.
- Evidence-weighted full-spec coverage: **79.6%**.

AC-C06 remains Partial because the substantive-rank gate is verified but mandatory qualification awards/exceptions remain BP32-owned and unresolved. AC-F04 is now fully verified.


## AC-D03 permanent versus incident command boundary verified — 2026-11-30

The BP05 positive-path acceptance test now executes both authoritative handover owners in the same disposable PostgreSQL database. First, BP05 records permanent organisational command-post handovers. The test asserts that these create no BP12 incident command handover rows. It then creates a separate BP12 incident and persists an incident command handover through `sw_incident.record_command_handover`. The test proves that the BP12 incident handover leaves BP05 organisational command history, career-post appointments and structure-version history unchanged.

The focused BP05 workflow [46533283532](https://github.com/Joshuaogri/saltwater/actions/runs/46533283532) passed all 36 substantive steps, including the combined BP05/BP12 boundary acceptance in step 9, reorganisation and BP08 ownership continuity, successor/renewal E2E, concurrency and paused-clock checks. AC-D03 is now **Verified**. Production Neon remains unchanged.

## Revised criterion-level completion — 2026-11-30

The 49 criteria now classify as **38 Verified, 3 Partial, 6 Blocked by external owner/scope interfaces, and 2 Not evidenced external interagency interfaces**. Eight criteria remain outside BP05's owned/shared denominator (AC-C02, AC-C05, AC-E02–E06, AC-G04), leaving 41 BP05-owned/shared criteria.

- Strict BP05-owned/shared completion: **38/41 = 92.7% fully verified**.
- Evidence-weighted BP05-owned/shared completion: **96.3%**, counting each Partial as half.
- Strict full-spec evidence: **38/49 = 77.6%**.
- Evidence-weighted full-spec coverage: **80.6%**.

AC-C06 remains Partial because substantive-rank eligibility is enforced but mandatory qualification awards/exceptions remain BP32-owned and unresolved. AC-F04 and AC-D03 are now Verified.


## AC-G02 NPC staffing vertical-slice evidence — 2026-11-30

The BP05 disposable positive-path fixture verifies six unbound NPC officers across the BP06/BP07/BP08 boundary. Each has canonical personnel/service, career, substantive rank and post appointment records; each post appointment creates its BP08 Patrol unit membership. Six membership records exist, five are effective at tick 0, and five remain effective at tick 10 after one-for-one Branch Head succession. BP07 readiness reports five active members, while the unit remains operationally unavailable until its separate availability status is verified.

Proposal `0089_bp07_controlled_npc_post_appointment.sql` adds `sw_police.appoint_npc_to_authorised_post(...)`, a SECURITY DEFINER writer executable only by `sw_game_command`. It accepts an already-active established NPC career and substantive rank, verifies no player binding, exactly one active primary BP06 service engagement, supported personnel/position category, authorised-post effective date and vacancy, and no overlapping substantive post. It records a source event and appointment in one transaction; the existing BP07 rank guard and post-history trigger validate rank/occupancy and the BP08 trigger creates unit membership. Idempotency-key replay returns the original appointment only when request provenance matches.

The disposable test verifies a successful controlled appointment, exact provenance-bound replay, occupied-post rejection, under-ranked rejection with event/appointment rollback, and rejection of a second overlapping substantive post. A separate-session concurrency fixture is deliberately created after the other BP05 tests so its committed NPC identities, career records and appointments cannot contaminate earlier acceptance checks. Two simultaneous identical requests both return one canonical appointment UUID and leave exactly one event/appointment; two different NPCs simultaneously claiming one authorised Patrol post produce exactly one winner and one expected vacancy rejection. Full BP05 disposable workflow [46539807423](https://github.com/Joshuaogri/saltwater/actions/runs/46539807423) passed the complete workflow, including the NPC concurrency setup and test at the end. The earlier broader PKG-001 workflow [46537876153](https://github.com/Joshuaogri/saltwater/actions/runs/46537876153) passed the BP05 NPC appointment acceptance step but later failed in the separate BP10 field-activity/arrival-bridge step; it is not recorded as a full PKG-001 pass.

AC-G02 remains **Partial**: the controlled initial appointment path is now verified, but autonomous NPC career progression and the complete staffed/deployable unit lifecycle remain outstanding. Do not fill all 480 authorised vacancies or invent rank assignments for the opening cohort merely to inflate coverage. Production Neon remains unchanged.


## AC-G02 — immutable NPC rank-transition foundation verified (2026-12-01)

Proposal `0090_bp07_immutable_npc_rank_transition.sql` adds `sw_police.career_rank_assignment_closure`, an append-only closure ledger linked to the immutable substantive-rank assignment. The command-role `sw_police.close_npc_substantive_rank(...)` writer checks active established NPC personnel, no player identity binding, the matching active NPC career, one active primary BP06 service engagement at the effective tick, running/player-present runtime, and complete actor/authority/decision/source/reason provenance. Idempotent replay returns the same rank-assignment identity; conflicting or duplicate closures are rejected. The original assignment row is not updated.

The current-rank reader and BP07 position rank eligibility guard now resolve the closure ledger at the relevant effective tick. A substantive-rank interval guard replaces the old open-row-only unique index so a subsequent rank can be appended at the prior rank's exclusive end boundary without overlapping history. Disposable acceptance proves closure, exact replay, duplicate-closure rejection, a subsequent higher-rank history row and the current-rank reader switching at the boundary. The full BP05 disposable workflow [46547762467](https://github.com/Joshuaogri/saltwater/actions/runs/46547762467) passed on the final proposal/CI version, including the new rank-transition step. This is a rank-history transition primitive, **not** an autonomous promotion policy: rank eligibility decisions, service/merit policy and BP32 specialist qualification evidence must be integrated before autonomous promotions can be enabled. AC-G02 remains **Partial**; complete staffed/deployable unit lifecycle is also outstanding. Production Neon remains unchanged.
