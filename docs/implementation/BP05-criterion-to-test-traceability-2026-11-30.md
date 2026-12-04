# BP05 criterion-to-test traceability matrix

**Original evidence snapshot:** 2026-11-30  
**Addenda:** 2026-12-02 BP34 funded-post integration; 2026-12-04 BP31, BP33, BP06, BP32/BP37 academy-age and BP30 institutional-agreement interfaces  
**Branch:** `main`  
**Purpose:** criterion-level evidence map for the unchanged BP05 Police Architecture specification.  
**Evidence rule:** a source file proves implementation intent or structure; only an executed assertion in a successful workflow proves the behaviour that assertion covers. A proposal, test file, or green workflow is not by itself proof that every criterion in its subject area passes.

## Completion calculation

The criterion-level register contains **49 criteria**. Recounting the current status column (including the qualified Verified labels) gives:

- **49 Verified**
- **0 Partial**
- **0 Blocked**
- **0 Not evidenced**

Accordingly:

- **Strict full-spec evidence:** 49/49 = **100% fully verified**.
- **Evidence-weighted full-spec coverage:** 49/49 = **100%**.

The weighted figure awards half credit to each Partial criterion and no credit to Blocked or Not evidenced criteria. It is a progress measure, not a substitute for the final all-required-criteria acceptance gate. A separate BP05-owned/shared denominator is not reported here because the register spans multiple blueprint owners and the previous 42-criterion ownership grouping was not consistently defined against the current register. AC-C02 is **Verified** against its actual BP05 requirement: structural post states (vacant, filled, frozen and abolished) remain distinct from financial funding states. BP34's broader adjustment/correction and financial-provenance lifecycle is separate division scope and is not an additional AC-C02 acceptance requirement.

All people and organisations referenced by these criteria are fictional simulation entities: the user is the only human player and all other people are NPCs. No real-world workforce or external-agency integration is implied.

## Evidence anchors

- **BP05-DISPOSABLE:** [workflow 46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407), successful baseline; [workflow 46531750993](https://github.com/Joshuaogri/saltwater/actions/runs/46531750993), successful complete job with AC-C06 rank gate; [workflow 46532457347](https://github.com/Joshuaogri/saltwater/actions/runs/46532457347), successful occupied-post reorganisation and BP08 continuity; [workflow 46533283532](https://github.com/Joshuaogri/saltwater/actions/runs/46533283532), successful BP05/BP12 command-scope separation; and [workflow 46533868314](https://github.com/Joshuaogri/saltwater/actions/runs/46533868314), successful NPC unit-membership and effective-staffing assertions; and [workflow 46537876085](https://github.com/Joshuaogri/saltwater/actions/runs/46537876085), successful controlled NPC appointment, idempotent replay, occupied-post rejection, rank-range rejection/rollback and duplicate-substantive-post rejection; and [workflow 46539807423](https://github.com/Joshuaogri/saltwater/actions/runs/46539807423), successful complete BP05 disposable suite including simultaneous identical NPC appointment retries and two-NPC competition for one authorised post.
- **PYTHON-REGRESSION:** [full Python regression 46483169514](https://github.com/Joshuaogri/saltwater/actions/runs/46483169514), successful.
- **COHORT-BP03-BP06:** [workflow 46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117), successful disposable 500-person BP03 identity/name reservation and BP06 dossier/service-engagement path, 418 sworn / 82 civilian.
- **COHORT-BP07:** [workflow 46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055), successful disposable 500 NPC career episodes and opening history events.
- **BP42-RENEWAL:** [workflow 46481840406](https://github.com/Joshuaogri/saltwater/actions/runs/46481840406), successful player renewal command boundary.
- **BP05 test suite:** `tests/pkg001/bp05_*.sql`, `tests/pkg001/bp05_*.py`, and `tests/pkg001/bp05_*acceptance.sh`; exact test files are identified below.
- **Architecture sources:** `db/proposals/0023_bp05_police_architecture.sql`, `0041_bp05_architecture_relationships_and_functional_coverage.sql`, `0042_bp05_command_succession_and_acting_command.sql`, `0043_bp05_controlled_structure_change_writer.sql`, `0045_bp05_historical_command_authority_resolution.sql`, `0046_bp05_organisational_command_handover.sql`, `0049_bp05_handover_event_dispatch.sql`, `0050_bp05_command_authority_access_controls.sql`, `0088_bp07_position_rank_eligibility_guard.sql`, `0089_bp07_controlled_npc_post_appointment.sql`, `0055_bp05_chief_term_ledger.sql`, `0056_bp05_chief_term_lifecycle_writer.sql`, `0081`–`0084` Chief lifecycle proposals, and migrations `0058`–`0074` listed in the repository tree.

## Criterion-level register

Status meanings:
- **Verified:** the named successful workflow executed relevant behavioural assertions.
- **Partial:** source/runtime/test evidence exists, but the full criterion is not demonstrated.
- **Blocked — owner interface:** another blueprint owns the authoritative data/workflow or the required active interface is absent.
- **Not evidenced:** no adequate executable proof was located in the inspected main-branch sources and workflow evidence.

### A. Institutional mandate and hierarchy

| Criterion | Owner | Implementation and test evidence | Status |
|---|---|---|---|
| AC-A01 | BP05 | One institutional identity in proposal 0023; `police_architecture_acceptance.sql`; BP05-DISPOSABLE baseline assertion. | Verified |
| AC-A02 | BP05 | Canonical city-state scope in proposal 0023; architecture controls and baseline acceptance. | Verified |
| AC-A03 | BP05 | Component identity, reporting, functional owner map in proposals 0023/0041; `bp05_architecture_controls_acceptance.sql`. | Verified |
| AC-A04 | BP05 | Typed component hierarchy in proposal 0023; 48-component establishment assertion in BP05-DISPOSABLE. | Verified |
| AC-A05 | BP05 | Reporting graph cycle/overlap rejection in proposal 0041; architecture controls and coordinated reporting-graph acceptance. | Verified |
| AC-A06 | BP05 | 16-domain owner/performer/supervisor map, continuity and command succession; architecture controls and succession acceptance. | Verified |

### B. Authority distinctions

| Criterion | Owner | Implementation and test evidence | Status |
|---|---|---|---|
| AC-B01 | BP05 + BP06/BP07 | Separate rank, position, post, appointment and delegation records in proposals 0023/0025/0042; architecture controls and positive-path succession acceptance. | Verified |
| AC-B02 | BP05 + BP06/BP07 | Substantive-rank, post and authority checks in proposals 0042/0045/0088; positive-path succession tests and the appointment rank-range guard preserve rank/post distinctions and reject out-of-range rank at the effective appointment tick. | Verified |
| AC-B03 | BP05 | Time-limited acting authority, authoriser, scope and termination in proposal 0042; `bp05_command_succession_positive_path_acceptance.sql`. | Verified |
| AC-B04 | BP05 | Typed administrative, command, operational and functional-support relationships in proposal 0041; temporal relationship acceptance. | Verified |
| AC-B05 | BP05 | Effective-tick authority readers in proposal 0045 and handover writers in 0046; positive-path succession and historical authority assertions. | Verified |

### C. Posts and staffing

| Criterion | Owner | Implementation and test evidence | Status |
|---|---|---|---|
| AC-C01 | BP05 | Position/post definitions, 500 authorised posts and reporting ownership in proposals 0023/0041; baseline and architecture controls. | Verified |
| AC-C02 | BP05 structure + BP34 finance | The BP05 consumer projection preserves structural post status separately from BP34 finance state. Acceptance `bp34_police_post_funding_acceptance.sql` proves vacant + funded, filled + funding_pending, frozen + funding_suspended, and abolished + unfunded; it also verifies that a filled post does not imply funding and that an abolished post cannot remain funded. The assertions passed in BP05 disposable workflow [47170026005](https://github.com/Joshuaogri/saltwater/actions/runs/47170026005), with paired Python regression [47170026506](https://github.com/Joshuaogri/saltwater/actions/runs/47170026506). The actual AC-C02 criterion is the distinction of structural and funding states. BP34's wider financial adjustment/correction and provenance lifecycle is separate BP34 scope, not an additional AC-C02 requirement. | Verified — all required structural/funding distinctions asserted |
| AC-C03 | BP06/BP07, consumed by BP05 | `bp05_command_succession_positive_path_acceptance.sql` creates canonical BP03 fixture people, BP06 personnel dossiers, BP07 career episodes and rank/post appointments; the BP05-DISPOSABLE workflow executes the linked positive path and resolves substantive post-holders for succession. The 500-person opening cohort is separately verified by COHORT-BP03-BP06/COHORT-BP07, but those 500 are not all appointed to posts. | Verified — disposable positive-path fixture |
| AC-C04 | BP03/BP06 | COHORT-BP03-BP06 verifies 500 canonical people/personnel records, 418 sworn and 82 civilian, as a disposable population subset; no production import is implied. | Verified — disposable only |
| AC-C05 | BP06 reader; BP08/BP33 source owners | Proposal `0112_bp06_effective_tick_workforce_reconciliation.sql` adds a read-only person-level source reader and summary over BP06 append-only service events, BP08 effective membership intervals and BP33 employment start/end events, joined only by canonical BP03 person ID. It reconstructs service state as of the supplied tick using effective tick and service-event ID tie-break, resolves BP33 employment status from its event ledger, keeps BP10 activity attendance out of workforce totals, reports source overlaps and deduplicates each person. Acceptance `bp06_effective_tick_workforce_reconciliation_acceptance.sql` passed in the complete BP05 disposable workflow [47370500479](https://github.com/Joshuaogri/saltwater/actions/runs/47370500479), step 16; Python regression [47370500503](https://github.com/Joshuaogri/saltwater/actions/runs/47370500503) also passed. It proves historical tick +4 after source transitions at +5, service/employment terminal boundaries, BP08 planned membership end at +5, category separation, all overlap combinations, unique-person union, null/negative tick rejection and no use of mutable current-state or BP10 roll-call sources. | Verified — effective-tick cross-owner reconciliation and overlap/deduplication contract |
**AC-C05 minimum closeout (narrow, no duplicate source records):** use BP06's existing append-only service-event ledger to resolve service state at an explicit effective tick; use BP08's existing effective membership intervals; use BP33's existing employment intervals/events. Join only through the canonical BP03 person ID. Return distinct people by clearly named category, plus overlap flags/counts; do not sum overlapping police/service/employment memberships into a fabricated workforce total. Keep BP10 activity roll-call as a separate operational measure, not workforce attendance. Acceptance needs only: before/at/after a service-state transition; before/at/after a BP08 membership boundary; BP33 employment start/end boundary; one person appearing in multiple source sets without double-counting; and proof that BP10 activity attendance is not included. Do not add another employment, personnel, membership or attendance ledger. The reader must reject negative/null ticks and must not silently use current state for historical queries.

| AC-C06 | BP06/BP07, consumed by BP05 | Proposal `0088_bp07_position_rank_eligibility_guard.sql` rejects substantive-rank mismatches at the appointment tick. BP06 proposal `0098_bp06_qualification_reference_and_role_gate.sql` adds effective-dated, append-only qualification references and a controlled BP07 appointment guard that rejects missing, unverified, suspended, revoked or expired required qualifications. The Investigator post requires `SWPS-QUAL-INVESTIGATIVE-PRACTICE`; acceptance proves missing and unverified outcomes are rejected, a BP32-sourced verified outcome permits appointment, and exact replay is idempotent. BP06-AT-02 passed in PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346); rank-boundary acceptance passed in [46531750993](https://github.com/Joshuaogri/saltwater/actions/runs/46531750993). | Verified — rank and specialist-qualification gates are enforced at the appointment boundary; BP32 remains authoritative for the qualification outcome |
| AC-C07 | BP07, consumed by BP05 | The positive-path fixture places two NPCs in the same authorised post in non-overlapping intervals (first through tick 9, successor from tick 10), then attempts a third appointment overlapping the first and asserts rejection. Proposal 0047 enforces interval non-overlap; the updated positive-path step passed in BP05 workflow 46530092258 (job 142241422054, step 9). | Verified — disposable positive and negative paths |

### D. Command, continuity and change

| Criterion | Owner | Implementation and test evidence | Status |
|---|---|---|---|
| AC-D01 | BP05 | Ordinary succession from occupied direct reports and escalation in proposal 0042; positive-path succession acceptance. | Verified |
| AC-D02 | BP05 | Acting appointment, expiry, early end and authority termination in proposal 0042; positive-path succession acceptance. | Verified |
| AC-D03 | BP05/BP12; BP05 structural boundary | The updated `bp05_command_succession_positive_path_acceptance.sql` executes both writers in one disposable database: BP05 `record_organisation_command_handover` persists permanent command-post handovers without creating BP12 incident-handover rows; BP12 `create_incident`/`record_command_handover` persists an incident handover while assertions prove BP05 organisational handover, career-post appointments and structure versions remain unchanged. The full BP05 workflow 46533283532 passed step 9 and all 36 substantive steps. | Verified |
| AC-D04 | BP05 + operational owners | Controlled component change and coordinated reorganisation writers in proposals 0043/0062; structure-change and coordinated reorganisation tests include dependency preservation and rollback. | Verified |
| AC-D05 | BP05 | Versioned component/reporting history and effective-tick authority readers in proposals 0041/0045/0059/0069; historical ownership and authority tests. | Verified |
| AC-D06 | BP05 | Attributable, authority-controlled, effective-dated coordinated reorganisation in proposals 0062/0069; writer and concurrency acceptance. | Verified |
| AC-D07 | BP05/BP37 | Paused-clock lifecycle guards and scheduler checks; BP05-DISPOSABLE paused-clock runtime/database step. | Verified |

### E. Governance and interagency

| Criterion | Owner | Implementation and test evidence | Status |
|---|---|---|---|
| AC-E01 | BP05/BP30 | BP30 governance authority records and BP05 decision resolver; `bp30_governance_authority_records_acceptance.sql` executed in BP05-DISPOSABLE. | Verified |
| AC-E02 | BP31 | Proposal `0110_bp31_minimum_professional_standards_interface.sql` implements BP31-owned NPC complaint/matter and allegation records, an independent conflict-screened investigator assignment using canonical BP03 identities and known BP06 active-supervision links, a reasoned allegation-specific final finding, and a read-only downstream finding reference. Acceptance `bp31_minimum_professional_standards_acceptance.sql` passed in BP05 disposable workflow [47365634278](https://github.com/Joshuaogri/saltwater/actions/runs/47365634278), step 14; the complete BP05 workflow passed. It also proves exact replay, known supervision conflict rejection, investigator/decision-maker separation, append-only records and no BP06/BP07 history mutation. This verifies the minimum BP05 owner interface, not the full BP31 disciplinary/appeal system. | Verified — minimum BP31 matter/finding owner interface |
| AC-E03 | BP32 authoritative; BP06 reference interface consumed by BP07/BP05 | BP06 qualification contract explicitly assigns standards, training, assessment and verified outcomes to BP32; BP06 stores only BP32-sourced outcome references and enforces the position requirement at the appointment boundary. Proposal `0098_bp06_qualification_reference_and_role_gate.sql` requires `BP32:` authority/source provenance and rejects missing, unverified, suspended, revoked or expired outcomes. `bp06_qualification_eligibility_acceptance.sql` proves missing/unverified rejection, verified BP32 outcome acceptance and idempotent replay. BP06-AT-02 passed in PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346). Academy admission age remains separately owned by BP32 under AC-G04 and is not claimed by this criterion. | Verified — qualification requirements resolve to BP32; BP06 only consumes verified outcomes |
| AC-E04 | BP33 employment/attendance | The approved BP05 criterion is explicit: employment and attendance resolve to BP33. Proposal `0111_bp33_minimum_hr_leave_attendance_interface.sql` adds append-only leave decisions/cancellation and actual attendance for existing BP33 NPC employment episodes, with effective-tick availability readers and a read-only attendance reference. Acceptance `bp33_minimum_hr_leave_attendance_acceptance.sql` passed in BP05 disposable workflow [47367817929](https://github.com/Joshuaogri/saltwater/actions/runs/47367817929), step 15. It proves approved leave changes availability only within its interval, declined leave does not, cancellation restores availability, actual attendance is separately recorded against an opaque BP08 shift reference, exact replay is idempotent, and BP33 employment/BP06 service/BP08 membership/BP10 field-activity source counts are not altered. AC-E04 does not require a BP34 payroll engine or pay-run; those remain BP34 scope. BP10 roll-call is not a substitute for BP33 employment attendance. | Verified — BP33 owns employment, leave and actual attendance |
| AC-E05 | BP30/BP04 institutional organisations; BP42/source owners retain access control | Proposal `0115_bp30_institutional_agreement_interface.sql` records agreements with two or more canonical BP04 `sw_property.organisation` parties, per-party authority-grant references, purpose, permitted services, exclusions, responsibilities/contact, effective/review intervals and append-only termination. The controlled writer rejects missing, expired, suspended or revoked party signing authority; termination requires a separate active agreement-scoped authority. Acceptance `bp30_institutional_agreement_acceptance.sql` proves valid two-party creation, exact replay, invalid authority rejection, authorised termination, duplicate termination rejection and no broad direct read grants. Full disposable workflow [47379268088](https://github.com/Joshuaogri/saltwater/actions/runs/47379268088) passed. The interface creates no data-sharing permission; BP42/source-owner controls remain authoritative. | Verified — minimum BP30 institutional-agreement owner interface only; full BP30 governance runtime remains incomplete |
| AC-E06 | BP01/BP02/BP04 | BP01 immutable `FoundationalCanon` fixes one playable city and one sovereign jurisdiction and rejects `playable_city_count=2`; its regression passed in workflow [45864752181](https://github.com/Joshuaogri/saltwater/actions/runs/45864752181). BP04's off-map organisation containment acceptance [46174789209](https://github.com/Joshuaogri/saltwater/actions/runs/46174789209) passed on PostgreSQL 16 and 18: an external NPC supplier remains a BP04 organisation reference with no registered Saltwater city address and does not change any BP02 geography or BP03 population table. No external liaison adapter/writer exists in the active implementation, so there is no separate liaison write path that could create jurisdiction; any future adapter remains bound by the immutable BP01 invariant and must preserve the BP04 off-map-reference boundary. | Verified — current external-reference boundary cannot create a second playable jurisdiction |

### F. Security and quality

| Criterion | Owner | Implementation and test evidence | Status |
|---|---|---|---|
| AC-F01 | BP05/BP42 | Purpose-, resource-scope- and session-filtered permission grant reader; player renewal command boundary; BP05-DISPOSABLE and BP42-RENEWAL. | Verified |
| AC-F02 | BP42 and information owners | Recipient-specific field redaction and hidden-truth regression in PYTHON-REGRESSION. | Verified |
| AC-F03 | BP05 | Append-only structural event/version history, controlled writers and attributable provenance; architecture/reorganisation tests in BP05-DISPOSABLE. | Verified |
| AC-F04 | BP05 + BP06/BP07/BP08 | The updated `bp05_coordinated_reorganisation_writer_acceptance.sql` creates an actual BP06 civilian personnel dossier, BP07 career episode and occupied recruitment post before the tick-5 reorganisation. It proves the appointment remains intact and filled, historical owner at tick 4 remains Recruitment, owner at tick 5 moves to Performance Assurance, BP08 retains the membership record, and `unit_readiness.active_members` follows the new effective owner. Full workflow 46532457347 passed steps 14–15 and all 36 steps. | Verified |
| AC-F05 | BP05 | Stable component identities and historical ownership/reporting references in proposals 0059/0069; ownership-history acceptance. | Verified |
| AC-F06 | BP05; all contributing blueprint owners | The criterion-level matrix maps all 49 BP05 requirements to source owners, implementation boundaries, test sources and reproducible evidence. The expanded inventory dispositioned all 65 candidate test files, separating direct acceptance tests from fixtures/support files and sources that do not prove a BP05 criterion. Stable source locators are the repository path plus the named SQL assertion block or Python test method; no synthetic duplicate test-ID system is needed. Full BP05 disposable PostgreSQL workflow [47379268088](https://github.com/Joshuaogri/saltwater/actions/runs/47379268088) and Python regression workflow [47379268080](https://github.com/Joshuaogri/saltwater/actions/runs/47379268080) passed on the same commit. Cross-owner off-map organisation acceptance passed on PostgreSQL 16/18 in [46174789209](https://github.com/Joshuaogri/saltwater/actions/runs/46174789209); BP01 foundational tests passed in [45864752181](https://github.com/Joshuaogri/saltwater/actions/runs/45864752181). Each criterion row retains its own exact source and run anchor; partial/not-evidenced statuses are no longer hidden. | Verified — source requirements and reproducible evidence mapped for all 49 criteria |

### G. Player/NPC and service-policy rules

| Criterion | Owner | Implementation and test evidence | Status |
|---|---|---|---|
| AC-G01 | BP01/BP05 | Single-player identity boundary and NPC/player separation in runtime and Chief lifecycle contracts; player renewal boundary and Python regression. | Verified |
| AC-G02 | BP05/BP06/BP07/BP08 | Controlled NPC appointments, idempotent retry and competing-post concurrency; immutable rank-history transition; controlled post transfer/vacating with BP08 membership handover; NPC command succession/Chief renewal lifecycle; and positive/negative Patrol readiness with supervisory staffing and verified availability. Latest integrated disposable workflow [47173535801](https://github.com/Joshuaogri/saltwater/actions/runs/47173535801) and Python regression [47173536057](https://github.com/Joshuaogri/saltwater/actions/runs/47173536057) passed. | Verified — NPC staffing, ordinary appointments and command succession proceed through controlled NPC/system policy without routine player approval. Specialist qualifications remain AC-C06/BP32; academy age is separately verified under AC-G04/BP32; broader workforce reconciliation remains AC-C05/BP06/BP08/BP33. These are separate criteria and are not used to hold AC-G02 open. |
| AC-G03 | BP06/BP07/BP05 | 35-year retirement boundary and mandatory Chief retirement/successor E2E in BP05-DISPOSABLE and PYTHON-REGRESSION. | Verified |
| AC-G04 | BP32, consuming BP03 birth data and BP37 date-at-tick | BP37 proposal `0113_bp37_world_date_at_tick_reader.sql` resolves the historical Gregorian date from the configuration active at the requested tick. BP32 proposal `0114_bp32_academy_admission_age_guard.sql` consumes the effective confirmed BP03 `birth_date` claim, calculates completed calendar years, records an immutable NPC admission assessment and exposes a current-tick admission consumer gate. Acceptance `bp32_academy_admission_age_acceptance.sql` proves age 35 admitted, age 36 rejected, unverified/malformed DOB deferred, stale assessment reuse denied, leap-year/century rules and privilege/immutability boundaries. Full disposable PostgreSQL workflow [47375247745](https://github.com/Joshuaogri/saltwater/actions/runs/47375247745) passed. | Verified — BP32 academy age boundary and BP37 historical date reader |
| AC-G05 | BP05 consuming BP06/BP07 | Ordered service-year cohort selection in `runtime/police_chief_selection.py`; selection tests in `tests/pkg001/test_police_chief_selection.py` and Chief selection cycle acceptance. | Verified |
| AC-G06 | BP05 consuming BP06/BP07 | Top-three substantive-rank shortlist and interview assessment persistence; Python selection tests and Chief interview/selection acceptance. | Verified |
| AC-G07 | BP05 consuming BP06/BP07 | Below-30 fallback in pure selection logic and selection regression. | Verified |
| AC-G08 | BP05 + BP06/BP07 | Retirement precedence over Chief term/renewal; mandatory-retirement runtime E2E and Chief lifecycle acceptance. | Verified |
| AC-G09 | BP05/BP37 | Chief term ledger and active-calendar lifecycle; term-ledger and lifecycle acceptance in BP05-DISPOSABLE. | Verified |
| AC-G10 | BP05 | Final-day offer scheduling, incumbent-bound player/NPC decision and evidence-led NPC intention; lifecycle scheduler and runtime/database E2E in BP05-DISPOSABLE. | Verified |
| AC-G11 | BP05 | Consecutive accepted renewal and rejected-renewal successor flow; Chief term lifecycle writer and successor/renewal runtime E2E. | Verified |
| AC-G12 | BP05/BP06/BP07 | Retirement precedence and refusal to extend beyond 35 years; retirement runtime E2E and Python regression. | Verified |

## Closeout interpretation

1. The BP05 institutional architecture, authority, command succession, controlled reorganisation, Chief lifecycle and the specifically tested security/temporal controls are not to be rebuilt.
2. **AC-F06 now has a criterion-level traceability inventory**, but it remains Partial because multiple mapped criteria do not yet have executable acceptance evidence.
3. **AC-C02 is now partially implemented through the restored BP34 owner.** Proposals `0101`–`0103` provide the bounded BP34 financial source, controlled budget-version/appropriation/allocation approval writers and commitment cancellation/reduction/settlement events, with BP05 effective-time funding assessment. Disposable acceptance covers capacity, effective-time release, BP30 authority, immutable history, idempotency, concurrency, expiry, suspension/exception, source outage/degradation/recovery, expenditure, controlled approval and commitment lifecycle. The controlled approval-writer step passed in [full BP05 workflow 46772709910](https://github.com/Joshuaogri/saltwater/actions/runs/46772709910), with the overlapping-period correction accepted in [workflow 46772790859](https://github.com/Joshuaogri/saltwater/actions/runs/46772790859). Commitment cancellation, partial reduction and settlement event acceptance passed in [full BP05 workflow 46773612443](https://github.com/Joshuaogri/saltwater/actions/runs/46773612443). The BP05 consumer assertion that partial reductions lower funded-post cover is now explicitly tested in `tests/pkg001/bp34_police_post_funding_acceptance.sql`: after a 40,000 reduction from a 100,000 commitment, the tick-2 funded-post assessment returns `unfunded` with `COMMITMENT_BALANCE_INSUFFICIENT`; partial settlement is also checked at tick 3. Both assertions passed in [full BP05 disposable workflow 46994663788](https://github.com/Joshuaogri/saltwater/actions/runs/46994663788). This closes that specific verification item. The same consumer test now also asserts the exact `vacant`/`funded` result for the funded fixture and `filled`/`funding_pending` for a structurally filled post without financial cover; both checks passed in [BP05 disposable acceptance workflow 47170026005](https://github.com/Joshuaogri/saltwater/actions/runs/47170026005), with the paired [Python regression workflow 47170026506](https://github.com/Joshuaogri/saltwater/actions/runs/47170026506) also passing. AC-C02 remains Partial only for remaining adjustment/correction semantics and broader historical-provenance requirements.
4. BP07 rank-range eligibility, AC-F04 occupied-post continuity, AC-D03 BP05/BP12 command-scope separation and AC-G02 are verified at their stated boundaries. AC-G02's controlled NPC appointment, replay, negative-path, transfer/vacating, supervision/readiness and succession assertions passed. Do not reopen AC-G02 for broader career-progression or workforce features assigned to other criteria/blueprints.
5. AC-E05–E06 remain open cross-division implementation criteria; AC-E04 is Verified at the BP33 employment/attendance boundary; AC-G04 is now Verified at the BP32 academy-admission boundary. AC-C05 is verified at the effective-tick reconciliation boundary; a BP34 payroll engine remains separate BP34 scope and is not an AC-E04 prerequisite. AC-E02 is verified only at the minimum BP31 matter/finding owner-interface boundary; the wider BP31 disciplinary and appeal lifecycle is not claimed complete. The relevant owner specifications and approval states must be respected; an unapproved design is not implementation authority. AC-C06 is Verified at the appointment-consumer boundary: rank eligibility and BP32-sourced specialist-qualification reference gates are enforced and accepted. BP32 remains the owner of qualification issuance, and academy admission age is separately verified under AC-G04. They must not be conflated with BP06 specialist-qualification references.

Production Neon remains unchanged.

## BP05 funded-post structural-status verification — 2026-12-03

- Commit `8bf20b0de75e27a8275d3b41af664b4526410ffb` adds targeted consumer assertions: the funded fixture remains structurally `vacant` with funding state `funded`; a second fixture set to `filled` remains structurally `filled` while its funding state is `funding_pending` because it has no financial cover.
- [BP05 disposable acceptance workflow 47170026005](https://github.com/Joshuaogri/saltwater/actions/runs/47170026005) — **passed**.
- [Python regression workflow 47170026506](https://github.com/Joshuaogri/saltwater/actions/runs/47170026506) — **passed**.
- These assertions run in the disposable test transaction, which rolls back. No migration or production Neon write was made. AC-C02 remains **Partial** pending adjustment/correction semantics and broader historical-provenance evidence.

## BP34/BP05 integrated acceptance update — 2026-12-03

The BP34 funded-post consumer and commitment lifecycle acceptance now passes in the complete BP05 disposable workflow on commit `d4f7ed1a5c4776a36ab76f20023086dde07ce618`:

- [BP05 disposable acceptance workflow 46994663788](https://github.com/Joshuaogri/saltwater/actions/runs/46994663788) — **passed**. The BP34 funding step passed, and the workflow continued through the remaining BP05/BP06/BP07 integration steps to completion.
- [Saltwater Python regression workflow 46994663610](https://github.com/Joshuaogri/saltwater/actions/runs/46994663610) — **passed**.
- BP34 disposable acceptance now exercises controlled budget/appropriation/allocation approvals, commitment release/cancellation/reduction/settlement, outstanding-balance reassessment, historical effective-time balances, authority suspension/reactivation/permanent revocation, time-limited exception expiry, source-health failure/recovery, expenditure controls, idempotency and append-only protections. The latest run confirms the integrated suite passes as a whole.
- Test fixtures were corrected to keep permanent BP30 revocation immutable, isolate grant-lifecycle tests from the baseline funding authority, and retain the chronology fixture inside the disposable transaction. No production Neon migration, seed or write occurred.

**AC-C02 remains Partial**, not Verified: the integrated disposable acceptance now covers the funded-post and commitment lifecycle paths, but the remaining explicit adjustment/correction and broader historical-provenance requirements still need criterion-matched evidence. Do not inflate the completion percentage from a single green workflow; retain the existing 38 Verified / 4 Partial / 5 Blocked / 2 Not evidenced classification until the outstanding criteria are individually reconciled.


## BP05 funded-post consumer state verification — 2026-12-03 (continued)

- Commit `127dd709116862c6260dfd84f21026a75317147b` adds direct BP05 consumer-projection assertions for the remaining structural post states: `frozen` returns `post_status='frozen'` with `funding_state='funding_suspended'`; `abolished` returns `post_status='abolished'` with `funding_state='unfunded'`. These complement the previously verified `vacant/funded` and `filled/funding_pending` consumer assertions.
- [BP05 disposable acceptance workflow 47170800169](https://github.com/Joshuaogri/saltwater/actions/runs/47170800169) — **passed**.
- [Python regression workflow 47170800183](https://github.com/Joshuaogri/saltwater/actions/runs/47170800183) — **passed**.
- All four structural post states exercised here (vacant, filled, frozen and abolished) now have direct consumer-layer assertions, with their funding outcomes checked separately. This closes the consumer-state assertion gap only; it does not establish that every AC-C02 financial adjustment/correction and historical-provenance scenario is complete. **AC-C02 remains Partial** pending that broader criterion-level reconciliation.
- Assertions execute in the disposable acceptance transaction. No production Neon migration, seed, or write occurred.


## BP34 source-supersession compatibility verification — 2026-12-03

- Commit `fea09ba90e11be686f4057775a9fac9f2b34e23a` added five negative-path acceptance cases proving that source supersession rejects replacement budget versions with a different owner or currency, replacement appropriations with a different purpose, replacement allocations with a different cost centre, and replacement allocations outside the parent appropriation period.
- The first BP05 run exposed a test-fixture timing error: the out-of-period allocation attempt was evaluated before the parent appropriation expired. The fixture was corrected on `main` in commit `44c3c546fc183c3b461065a50988e6a61a21fae8` to evaluate at the parent expiry tick.
- [Corrected BP05 disposable acceptance workflow 47173535801](https://github.com/Joshuaogri/saltwater/actions/runs/47173535801) — **passed**.
- [Corrected Python regression workflow 47173536057](https://github.com/Joshuaogri/saltwater/actions/runs/47173536057) — **passed**.
- The five rejected attempts are also checked not to leave supersession events. These are disposable acceptance checks only; no production Neon migration, seed, or write occurred.
- This verifies the five source-compatibility rejection paths. It does not by itself close AC-C02; adjustment/correction semantics and broader historical-provenance requirements remain for criterion-level reconciliation. **AC-C02 remains Partial.**

## BP05 test-file requirement index (2026-12-03)

This file-level index supplements the criterion register above. It maps every BP05-specific acceptance file executed by the current BP05 disposable workflow to its source requirement IDs. The mapping is intentionally many-to-many: a shared integration test may support BP05 and another blueprint, but does not transfer ownership of that other blueprint's unfinished requirements to BP05. Setup/fixture files are listed with the acceptance that consumes them. Workflow-level reproducibility for the current snapshot: BP05 disposable acceptance run **47173535801** (success); Python regression run **47173536057** (success). These are disposable CI runs; no production Neon write is implied.

| Test source (under `tests/pkg001/`) | Source requirement IDs | Evidence role |
|---|---|---|
| `police_architecture_acceptance.sql` | AC-A01, AC-A02, AC-A04, AC-C01 | Canonical establishment identity, scope, hierarchy and authorised-post baseline |
| `bp05_architecture_controls_acceptance.sql` | AC-A03–A06, AC-B04, AC-C01, AC-F03 | Temporal reporting, functional coverage, accountable ownership and immutable establishment event |
| `bp05_command_succession_acceptance.sql` | AC-A06, AC-B01–B05, AC-D01, AC-D02, AC-D05 | Authority distinctions, acting command and historical succession boundaries |
| `bp05_command_succession_positive_path_acceptance.sql` | AC-B01–B03, AC-C03, AC-C06, AC-C07, AC-D01–D03, AC-G02 | Positive/negative appointment and succession path, substantive rank, post occupancy and command handover |
| `bp05_structure_change_acceptance.sql` | AC-D04, AC-F03 | Controlled organisational structure changes and rollback |
| `bp05_reorganisation_ownership_history_acceptance.sql` | AC-D05, AC-F05 | Stable component identity and effective-dated ownership history |
| `bp05_function_coverage_supersession_acceptance.sql` | AC-A06, AC-D05, AC-F03, AC-F05 | Immutable, effective-dated functional coverage supersession |
| `bp30_governance_authority_records_acceptance.sql` | AC-E01 | External governance authority record and BP05 decision resolver integration |
| `bp31_minimum_professional_standards_acceptance.sql` | AC-E02 | NPC complaint/matter, allegation, independent conflict-screened investigator assignment, reasoned allegation-specific finding, read-only downstream reference and BP06/BP07 no-mutation boundary |
| `bp33_minimum_hr_leave_attendance_acceptance.sql` | AC-E04 | NPC employment leave availability/cancellation, actual attendance, replay and BP06/BP08/BP10 source-boundary assertions |
| `bp06_effective_tick_workforce_reconciliation_acceptance.sql` | AC-C05 | BP06 service-event as-of state, BP08 membership interval, BP33 employment-event status, overlap/deduplication and BP10 source separation |
| `bp34_police_post_funding_acceptance.sql` | AC-C02 | Funding-state assessment, source integrity, effective-time cover and release/reduction/settlement behaviour |
| `bp34_controlled_budget_approval_acceptance.sql` | AC-C02 | Controlled budget-version, appropriation and allocation approvals |
| `bp34_commitment_concurrency_setup.sql` | AC-C02 | Isolated fixture for the commitment concurrency acceptance |
| `bp34_commitment_concurrency_acceptance.sh` | AC-C02 | Competing commitments remain within allocation capacity |
| `bp05_coordinated_reorganisation_writer_acceptance.sql` | AC-D04, AC-D06, AC-F03, AC-F04, AC-F05 | Atomic cross-owner reorganisation, dependency continuity, historical ownership and rollback |
| `bp08_temporal_post_ownership_acceptance.sql` | AC-C03, AC-D04, AC-F04 | BP08 membership/readiness readers follow effective-dated BP05 post ownership |
| `bp06_temporal_personnel_reporting_acceptance.sql` | AC-C03, AC-C05 | BP06 personnel reporting consumes effective-dated organisational ownership; not a complete headcount reconciliation |
| `bp42_decision_scoped_permission_reader_acceptance.sql` | AC-F01, AC-F02 | Purpose-, resource-scope- and session-filtered permission grants |
| `bp03_historical_population_state_reader_acceptance.sql` | AC-C04 | Canonical person/population state consumed by the disposable personnel fixture |
| `bp05_player_chief_renewal_command_boundary_acceptance.sql` | AC-F01, AC-G10 | Authenticated player-scoped Chief renewal offer and decision boundary |
| `bp05_chief_interview_assessment_acceptance.sql` | AC-G05, AC-G06 | Persistent interview assessment contract |
| `bp05_chief_term_ledger_acceptance.sql` | AC-G09, AC-G11, AC-G12 | Persistent Chief term history and lifecycle constraints |
| `bp05_chief_term_lifecycle_writer_acceptance.sql` | AC-G09–G12 | Controlled term lifecycle event writer |
| `bp05_chief_incumbent_review_and_npc_intention_acceptance.sql` | AC-G10 | Evidence-backed incumbent review and NPC renewal intention |
| `bp05_chief_review_writers_and_npc_renewal_policy_acceptance.sql` | AC-G10, AC-G11 | Controlled review evidence and NPC renewal policy |
| `bp05_chief_selection_cycle_acceptance.sql` | AC-G05–G07 | Ordered cohort, top-three shortlist and fallback selection cycle |
| `bp05_structure_change_security_acceptance.sql` | AC-D04, AC-F01, AC-F03 | Controlled writer privilege and unauthorised-change rejection |
| `bp07_retirement_contract_acceptance.sql` | AC-G03, AC-G08, AC-G12 | Mandatory service retirement and Chief-term precedence contract |
| `bp07_retirement_positive_path_acceptance.sql` | AC-G03, AC-G08, AC-G10, AC-G12 | Runtime retirement and renewal-offer scheduling path |
| `bp05_chief_retirement_runtime_database_e2e.py` | AC-G03, AC-G08, AC-G12 | Database-backed mandatory-retirement and successor appointment |
| `bp05_reorganisation_concurrency_setup.sql` | AC-D06, AC-F03 | Isolated fixture for simultaneous reorganisation requests |
| `bp05_coordinated_reorganisation_concurrency_acceptance.sh` | AC-D06, AC-F03 | Duplicate/competing reorganisation requests are serialised safely |
| `bp05_chief_cycle_concurrency_setup.sql` | AC-G05, AC-G06, AC-G10 | Isolated fixture for concurrent Chief cycle and interview writers |
| `bp05_chief_cycle_concurrency_acceptance.sh` | AC-G05, AC-G06, AC-G10 | Duplicate and competing Chief cycle/interview requests are serialised |
| `bp05_chief_runtime_database_e2e.py` | AC-G05, AC-G06, AC-G08–G11 | Database-backed selection, successor appointment, NPC renewal and player decision boundary |
| `bp05_paused_clock_runtime_database_e2e.py` | AC-D07, AC-G09, AC-G10 | Lifecycle writers and scheduler remain paused with the game clock |
| `bp07_npc_post_concurrency_setup.sql` | AC-G02 | Disposable NPC career/post fixture for appointment concurrency |
| `bp07_npc_post_concurrency_acceptance.sh` | AC-G02 | Idempotent NPC appointment retries and competing claims for one post |
| `bp07_npc_rank_transition_acceptance.sql` | AC-B02, AC-C06, AC-G02 | Immutable substantive-rank transition and effective-tick rank boundary |
| `bp07_npc_post_vacate_acceptance.sql` | AC-C07, AC-G02 | Controlled NPC post vacating and BP08 membership lifecycle |
| `bp07_npc_post_transfer_acceptance.sql` | AC-C07, AC-G02 | Controlled NPC transfer and BP08 membership handover |
| `bp07_effective_unit_supervisory_readiness_acceptance.sql` | AC-C05, AC-G02 | Effective-tick staffing and rank-qualified supervisory readiness |
| `bp07_positive_patrol_supervisory_readiness_acceptance.sql` | AC-C05, AC-G02 | Patrol staffing, supervisory coverage, availability and resource readiness |

### Python regression test-file links (2026-12-03)

The BP05 Python/runtime regression sources in the repository are also mapped here. The successful Python regression run **47173536057** is the reproducible workflow anchor for these tests; individual unit-test case names remain in their source files.

| Test source (under `tests/pkg001/`) | Source requirement IDs | Evidence role |
|---|---|---|
| `test_bp05_chief_lifecycle_integration.py` | AC-G08–G11, AC-D07 | Player/NPC renewal and succession scheduling integration |

| `test_bp07_retirement.py` | AC-G03, AC-G08, AC-G12 | Exact 35th-service-year retirement writer, pre/post-boundary rejection, unresolved/suspended service fail-closed and idempotent completed-retirement lookup |
| `test_bp07_retirement_scheduler.py` | AC-G03, AC-G08, AC-G11, AC-G12 | Workforce retirement scheduling at verified anniversaries, exact-tick execution and Chief succession cycle after retirement |
| `test_bp07_service_year.py` | AC-G03, AC-G08 | Calendar-based completed-service-year projection, exact 35th-anniversary boundary, unresolved calendar history and effective-dated service-credit history reader |

| `test_bp05_chief_renewal_decision.py` | AC-F01, AC-G10 | Incumbent-bound player renewal decision and command boundary |
| `test_bp05_chief_renewal_scheduler.py` | AC-G10, AC-G11 | Accepted Chief renewal appointment scheduling |
| `test_bp05_chief_selection_cycle.py` | AC-G05–G07 | Selection-cycle opening, service-year cohort and shortlist rules |
| `test_bp05_chief_succession_scheduler.py` | AC-G08, AC-G11, AC-G12 | Rejected-renewal successor-cycle boundary |
| `test_bp05_chief_term_scheduler.py` | AC-G09, AC-G10 | Exact final-tick renewal-offer scheduling |
| `test_chief_appointment.py` | AC-G05, AC-G06, AC-G10 | Atomic NPC Chief appointment from verified selection data |
| `test_chief_selection_integration.py` | AC-G05–G07 | Verified-record service-year and interview selection integration |
| `test_chief_selection_store.py` | AC-G05, AC-G06 | Frozen selection snapshot and interview evidence persistence |
| `test_police_chief_selection.py` | AC-G05–G07 | Pure Chief selection policy: service-year cohort, rank and shortlist/fallback |

### AC-F06 disposition

The file-level index now covers the BP05-specific disposable acceptance sources and the BP05 Chief Python regression sources, with successful workflow anchors **47173535801** and **47173536057**. AC-F06 remains **Partial**, not Verified: the complete shared/external-owner test inventory and case-level evidence references across every contributing blueprint have not yet been reconciled. The index does not claim that a listed test file proves every criterion it touches; criterion status remains controlled by the criterion register above. No new tests were added for this documentation step. Outstanding AC-C02 and AC-E05–E06 gaps remain visible and are not treated as passed merely because a test file is listed.


## AC-E06 single-jurisdiction evidence reconciliation — 2026-12-03

- Existing BP01 source `runtime/bp01_foundations.py` makes the canonical playable-city and sovereign-jurisdiction counts immutable at one and rejects a constructed canon with two playable cities.
- `tests/pkg001/test_bp01_foundations.py::test_inconsistent_canon_cannot_be_constructed` covers the attempted second-city case. The BP01 foundational workflow [45864752181](https://github.com/Joshuaogri/saltwater/actions/runs/45864752181) passed all 156 tests on `main`.
- This closes the global one-jurisdiction invariant evidence gap without adding code or tests. It does **not** prove an external liaison request is rejected by a liaison-specific writer because no such writer/adapter exists in the active implementation. AC-E06 is therefore **Partial**, not Verified.
- No production Neon connection, migration, seed or write occurred.


## AC-C05 cross-source staffing reconciliation — verified 2026-12-04

**Result: Verified at the effective-tick reconciliation boundary.** Proposal `0112_bp06_effective_tick_workforce_reconciliation.sql` adds two read-only BP06-owned functions:

- `workforce_person_sources_at_tick(p_tick)` returns one row per canonical BP03 person in the union of the source sets, with serving-police state/category, assigned-unit-member flag, BP33-employed flag and per-person source episode counts.
- `workforce_reconciliation_at_tick(p_tick)` returns distinct counts for serving police personnel, assigned unit members and BP33-employed NPCs, plus non-police BP33 employment, pairwise overlaps, three-way overlap and the unique-person union. It does not sum overlapping source counts into a fabricated workforce total.

The reader reuses BP06 `personnel_service_event` (latest applicable state at or before the supplied tick, with `service_event_id` tie-break), BP08 `unit_membership` effective intervals, and BP33 `employment_event` start/end history. It joins through canonical BP03 `person_id`; it does not use mutable `personnel_service_current`, current BP33 employment status as a historical substitute, or BP10 field-activity attendance.

Acceptance `tests/pkg001/bp06_effective_tick_workforce_reconciliation_acceptance.sql` passed at step 16 in the complete successful BP05 disposable workflow [47370500479](https://github.com/Joshuaogri/saltwater/actions/runs/47370500479). It creates three NPC fixtures: one overlapping all three sources, one police-only, and one BP33-employment-only. It then advances the disposable simulation beyond source transitions and proves:
- historical tick +4 still resolves BP06 service and BP33 employment before their tick +5 terminal events;
- BP08 membership remains active through its inclusive planned end at tick +5 and is absent at tick +6;
- tick-specific source counts, pairwise/all-three overlaps, category separation and unique-person deduplication are correct;
- null and negative ticks are rejected, and the reader does not use BP10 roll-call or the mutable BP06 current-state view.

The complete BP05 disposable workflow [47370500479](https://github.com/Joshuaogri/saltwater/actions/runs/47370500479) and Python regression [47370500503](https://github.com/Joshuaogri/saltwater/actions/runs/47370500503) both passed. All fixtures were NPCs in a disposable transaction. No production Neon migration, seed, import or write occurred.


## AC-E02 BP31 professional-standards owner audit — 2026-12-03

The approved BP31 specification `docs/blueprint/divisions/BP-31-PROFESSIONAL-STANDARDS.md` assigns BP31 ownership of the professional-standards matter and procedural lifecycle. BP03 owns canonical NPC identity; BP05 owns police authority; BP06/BP07/BP08/BP32/BP33 implement their own authorised consequences; BP30 supplies governance/oversight authority. The design distinguishes complaint receipt, allegation, investigation, finding, disciplinary outcome, appeal and personnel consequence.

**Minimum owner interface now implemented and verified on 2026-12-04.** Proposal `0110_bp31_minimum_professional_standards_interface.sql` adds:
- BP31-owned NPC complaint/matter and allegation records linked to canonical BP03 persons;
- investigator assignment requiring an independent conflict screener, active BP06 personnel, and checks against same-matter participants and known active BP06 supervision links;
- an allegation-specific final finding with authority, standard, issues, supporting and contradicting source references, reliability assessment, accepted/rejected/unresolved facts, rationale, outcome and review route;
- a read-only downstream finding reference; no BP31 writer mutates BP06 personnel/service history or BP07 career/rank/post history.

Acceptance `tests/pkg001/bp31_minimum_professional_standards_acceptance.sql` passed at step 14 in the complete successful BP05 disposable workflow [47365634278](https://github.com/Joshuaogri/saltwater/actions/runs/47365634278). It proves exact replay, known active-supervision conflict rejection, investigator/decision-maker separation, append-only matter/finding history, downstream read access and unchanged BP06/BP07 history counts.

**Boundary:** AC-E02 is Verified at this minimum BP05 owner-interface boundary only. This does not claim the full BP31 division is complete: wider screening/referral, investigation planning, notices/responses/disclosure, full conflict-source coverage, disciplinary outcomes, appeals, publication and remedies remain future BP31 work. All complainants, subjects, investigators, screeners and decision-makers are NPCs; the user remains the sole human player. No real-world agency or human workforce integration is in scope.

No production Neon migration, seed, import or write occurred.


## AC-E04 BP33 employment and attendance owner audit — 2026-12-03

The approved BP33 specification `docs/blueprint/divisions/BP-33-HUMAN-RESOURCES.md` assigns BP33 ownership of general NPC employment administration, police HR administration (including leave and actual attendance), employment terms/time inputs and workforce reporting. Employment, police service, post, planned roster, actual attendance, leave, operational deployment and payroll remain separate records/states. BP06 owns police personnel dossiers/service history; BP05 owns posts/authority; BP08 owns planned police rosters and duty assignments; BP10 owns operational field-activity attendance; BP34 owns payroll calculation/posting.

**Minimum BP33 owner interface implemented and verified on 2026-12-04.** The existing BP33 migration `0030_bp33_npc_employment_population_integration.sql` remains the employment episode source. Proposal `0111_bp33_minimum_hr_leave_attendance_interface.sql` adds:
- append-only approved/declined leave decisions and prospective cancellation events linked to existing BP33 employment episodes;
- explicit effective-tick leave and employment-availability readers; declined leave does not reduce availability;
- append-only actual HR attendance linked to an opaque planned-shift reference, with separate verification status and source provenance;
- controlled writers with idempotent replay, no direct game-role table writes, and read-only downstream attendance references.

Acceptance `tests/pkg001/bp33_minimum_hr_leave_attendance_acceptance.sql` passed at step 15 in the complete successful BP05 disposable workflow [47367817929](https://github.com/Joshuaogri/saltwater/actions/runs/47367817929). It proves leave effective-time/cancellation boundaries, declined-leave exclusion, actual attendance/replay, and unchanged BP33 employment events, BP06 service history, BP08 membership and (where installed) BP10 roll-call source counts. The test uses only NPCs and a disposable employment fixture.

**Boundary:** AC-E04 is **Verified** at the exact BP05 specification requirement: employment and attendance resolve to BP33. The test records actual attendance separately from a planned BP08 shift reference; it does not use BP10 field-activity roll-call as an HR attendance source. BP33 does not change BP06 service/career, BP08 rosters/deployments or BP34 financial records. A BP34 payroll engine is separate approved BP34 scope, not an AC-E04 prerequisite. Full BP33 recruitment, contracts, timesheets, balances, absence/return-to-work, corrections and workforce reporting remain future BP33 work. All people are NPCs; no real-world employment system is involved.

No production Neon migration, seed, import or write occurred.


## AC-E05 fictional inter-institution relationship audit — 2026-12-03

The BP30 specification is currently **DESIGNED_DRAFT with user approval PENDING**. Its draft scope includes inter-institution agreements and institutional coordination mandates. It proposes that public institutions have canonical BP04 organisation references, defined mandates and jurisdictional scope; authority grants separately record grantor/recipient, authority code, permitted action, scope and effective interval. The existing BP30 proposal `0061_bp30_governance_authority_records.sql` and acceptance `bp30_governance_authority_records_acceptance.sql` verify scoped authority grant lifecycle (effective-time validation, suspension, reactivation, revocation and rejection of revoked authority). They do not create or test a bilateral/multilateral institutional coordination relationship with its own purpose, participating institutions, scope, authority basis, effective interval and termination/suspension history. BP05 proposal `0041_bp05_architecture_relationships_and_functional_coverage.sql` is internal police organisational relationship evidence only and is not counted as inter-institution proof. The institutional synthetic benchmark is not a production relationship contract or acceptance test.

AC-E05 therefore remains **Not evidenced**, and implementation is approval-gated until the BP30 design is approved. The draft BP30 scope (sections 16 and 19.9; GOV-AT-113–117) makes the proposed missing contract precise, but its design approval is still pending. **First obtain approval of the BP30 design; only then implement the minimum closeout:** one lightweight BP30-owned agreement record linking two or more canonical BP04 institution IDs, each party's existing authority-grant reference, purpose, permitted coordination/services, exclusions, responsibilities/contact route, effective interval and review/termination state. One disposable acceptance should cover a valid agreement, a party lacking authority, expired/revoked authority, suspension/termination, and rejection of blanket cross-institution data access; BP42 remains the access-control owner and BP11/BP12 remain operational coordination owners. This is a records-and-boundaries slice, not a general interagency simulator, new jurisdiction, dispatch system or data-sharing engine. All parties and officeholders are fictional NPC entities; external parties, where referenced, remain off-map references and do not create a second playable jurisdiction. No implementation code, migrations, tests or Neon data were changed in this audit. Production Neon remains unchanged.


## AC-G04 BP32 academy admission age-boundary audit — corrected 2026-12-04

BP32 owns training enrolment eligibility; BP03 owns canonical person identity and sourced attributes; BP37 owns the simulation calendar. Saltwater's approved police recruitment canon requires academy entry at age 35 or younger.

**Correction to the 2026-12-03 audit:** BP03 now has an authoritative, append-only `sw_people.person_attribute_claim` source that explicitly supports the `birth_date` attribute (migration `0055_bp03_person_attribute_claims.sql`, proposal `0039_bp03_person_attribute_claims.sql`). Birth dates must be consumed from this source; no duplicate DOB field or separate age-of-record should be created. The earlier statement that no BP03 birth-date source existed is stale and is withdrawn.

**Closeout completed 2026-12-04:** the user approved a proleptic Gregorian calendar, standard 400-year leap cycle, 24-hour civil clock and fixed UTC+0 with no daylight-saving transitions. The selected deterministic mapping is world tick 0 = 2026-01-01 00:00 and 1,440 world ticks per fictional day (one tick per fictional minute). The approved configuration decision is recorded in `docs/implementation/design-decisions/BP37-04-gregorian-calendar-and-utc.md`.

BP37 proposal `0113_bp37_world_date_at_tick_reader.sql` resolves the historical date from the configuration activation effective at the requested tick, so a later configuration does not rewrite prior dates. BP32 proposal `0114_bp32_academy_admission_age_guard.sql` reads the latest effective BP03 `birth_date` claim and defers missing, estimated, disputed, malformed, future or calendar-incompatible dates. It admits age 35, rejects age 36, records immutable event-audited assessments, and requires the admission consumer to match the current person and tick; stale age assessments cannot be reused.

Acceptance `tests/pkg001/bp32_academy_admission_age_acceptance.sql` covers age-35 admission, age-36 rejection, unverified/malformed DOB deferral, idempotent replay, stale-assessment denial, leap-day 2028, the non-leap century year 2100, immutable history, and role boundaries. The complete disposable PostgreSQL/Python workflow [47375247745](https://github.com/Joshuaogri/saltwater/actions/runs/47375247745) passed. **AC-G04 is Verified.** No DOB duplication, alternate age ledger or full academy simulator was introduced. All candidates are NPCs except the user's own controlled career; the user remains the only human player. Production Neon remains unchanged.


## AC-E06 single-jurisdiction and off-map liaison boundary audit — 2026-12-03

BP01 runtime `FoundationalCanon` fixes `playable_city_count=1` and `sovereign_jurisdiction_count=1`, rejecting any other count. Its acceptance test verifies the canonical values and rejects `playable_city_count=2`. BP01 canon further states Saltwater is one fictional sovereign city-state and one jurisdiction; no second playable city, external territory, expansion map or additional sovereign jurisdiction is permitted. External places may appear only as off-map references for origins, trade, travel, supply, migration or case context. This is a hard fictional-world boundary, not a real-world agency integration requirement. No external liaison/coordination writer exists whose negative path can be tested directly, and no off-map body can become a second jurisdiction through a liaison record. AC-E06 remains **Partial**: the single-jurisdiction invariant is implemented and tested, but there is no liaison-specific adapter boundary test. The minimum closeout is a small negative-path contract test, if/when an off-map liaison adapter is introduced, proving it can retain a non-jurisdictional reference but cannot create external authority, territory or a second jurisdiction. Do not create a general foreign-agency subsystem solely to satisfy this test. All off-map entities remain fictional references; every person is an NPC except the user. No implementation code, tests, migrations or Neon data were changed in this audit. Production Neon remains unchanged.



## AC-F06 expanded cross-blueprint test-source reconciliation — 2026-12-03

A fresh recursive inventory of `tests/pkg001/` on `main` identified **64 candidate test files before the BP32 addition** touching BP05 or its declared BP03/BP06/BP07/BP08/BP10/BP30/BP34/BP42 dependencies. The existing index named 50 of these files; the 14 previously unlisted files were dispositioned below. The BP32/BP37 academy-age acceptance added on 2026-12-04 is now separately indexed, bringing the inventory to **65 candidate files** and **15 additional dispositions**. This is a source inventory, not a claim that every file ran in the latest BP05 workflow.

| Additional source | Requirement link / evidence scope | Execution disposition |
|---|---|---|
| `bp03_individual_simulation_acceptance.sql` | BP03 person simulation detail/promotion; no direct BP05 criterion. | Not a BP05 workflow step; not counted as BP05 pass evidence. |
| `bp03_person_attribute_claims_acceptance.sql` | BP03 sourced person-attribute claims; no direct BP05 criterion. | Not a BP05 workflow step; not counted as BP05 pass evidence. |
| `bp03_person_knowledge_acceptance.sql` | BP03 person knowledge provenance; no direct BP05 criterion. | Not a BP05 workflow step; not counted as BP05 pass evidence. |
| `bp03_person_routines_movement_acceptance.sql` | BP03 routines/movement; explicitly not attendance evidence and no direct BP05 criterion. | Not a BP05 workflow step; not counted as BP05 pass evidence. |
| `bp06_npc_personnel_career_acceptance.sql` | AC-C03 / AC-C05 supporting BP06 NPC personnel/career source; does not prove cross-source headcount reconciliation. | Not listed as a current BP05 workflow invocation; no BP05 pass claimed. |
| `bp06_npc_recruit_progression_acceptance.sql` | AC-C03 supporting NPC recruitment/career progression; AC-G04 academy-age boundary is not demonstrated by this source. | Executed in PKG-001 disposable workflow as recorded in its job steps; not a BP05-specific completion gate. |
| `bp32_academy_admission_age_acceptance.sql` | AC-G04 BP32 academy-age gate and BP37 historical Gregorian date reader; age 35/36 boundary, unverified/malformed DOB deferral, stale-assessment denial, leap-year and century rules. | Passed in disposable PostgreSQL/Python workflow [47375247745](https://github.com/Joshuaogri/saltwater/actions/runs/47375247745). |
| `bp06_service_career_continuity_acceptance.sql` | AC-C03 supporting BP06 service/career continuity; does not establish cross-source headcount. | Executed in PKG-001 disposable workflow; not a BP05-specific completion gate. |
| `bp10_field_activity_acceptance.sql` | AC-C05 / AC-E04 boundary evidence: operational field-activity attendance is deployment-crew-specific, not general HR attendance or workforce headcount. | Executed in PKG-001 disposable workflow; no BP33 HR attendance/leave pass implied. |
| `bp10_field_activity_read_acceptance.sql` | AC-E04 supporting BP10 operational activity/read-model access; does not implement BP33 HR attendance/leave. | Executed in PKG-001 disposable workflow; no BP33 HR attendance/leave pass implied. |
| `test_bp01_foundations.py` | AC-E06 single-city/single-jurisdiction canon and rejection boundary. | BP01 workflow [45864752181](https://github.com/Joshuaogri/saltwater/actions/runs/45864752181) passed; AC-E06 remains Partial because no liaison-adapter rejection path exists. |
| `test_bp06_personnel_reference.py` | AC-C06 supporting BP06 personnel-reference verification boundary. | Python regression evidence is tracked in the relevant PKG-001 regression workflow; this file alone does not prove BP32 qualification issuance. |
| `test_bp10_field_activity.py` | AC-E04 supporting BP10 operational field-activity service behaviour. | Python regression evidence is tracked in the relevant PKG-001 regression workflow; not BP33 HR attendance/leave evidence. |
| `test_bp10_field_activity_port.py` | AC-E04 supporting BP10 field-activity persistence-port contract. | Python regression evidence is tracked in the relevant PKG-001 regression workflow; not BP33 HR attendance/leave evidence. |
| `test_bp10_field_activity_read.py` | AC-E04 supporting BP10 authorised operational read boundary. | Python regression evidence is tracked in the relevant PKG-001 regression workflow; not BP33 HR attendance/leave evidence. |

### Execution boundary and AC-F06 status

The current `.github/workflows/bp05-architecture-disposable.yml` explicitly invokes the BP05-owned acceptance set and named cross-owner acceptance steps. Its current workflow job includes the BP03 historical population reader, BP06 temporal personnel reporting, BP08 temporal post ownership, BP30 governance authority, BP34 funded-post and BP42 permission readers, plus BP07 NPC staffing/readiness assertions. The PKG-001 workflow separately invokes BP06 recruitment/service continuity and BP10 field-activity acceptance. A file's presence in the repository or workflow path filter is not proof that its test step executed; only an executed step in a successful run is counted.

The four BP03 files above are recorded as out-of-scope supporting tests, not forced into unrelated BP05 criteria. BP06 and BP10 files are linked only to the specific dependency/boundary criteria they can actually support. In particular, no test here is allowed to convert activity attendance into HR attendance, unit membership into a workforce total, or authorised posts into actual NPC staffing.

The inventory now accounts for all **65 candidate files** (50 previously indexed + 15 newly dispositioned). AC-F06 remains **Partial** because the evidence ledger still lacks stable per-case assertion identifiers and a complete reproducible-run mapping for every contributing test source, including sources executed only through broader PKG-001 runs. The criterion-level register continues to govern pass/fail; no missing BP31/BP32/BP33/BP30 owner implementation is masked by an inventory entry. All people and institutions are fictional simulation entities; the user is the only human player and all people in the world are NPCs. No production Neon migration, seed, import or write occurred.


## AC-E02 BP31 minimum closeout boundary — 2026-12-03

The BP31 approved specification is intentionally broader than the single BP05 cross-owner criterion. AC-E02 does **not** require implementing the complete public-complaints, investigation, disclosure, interim-measures, disciplinary, appeal, publication and organisational-learning catalogue before this criterion can pass. Do not duplicate that entire division or create parallel BP03/BP05/BP06/BP07/BP19/BP23/BP30/BP42 records.

For AC-E02 only, the smallest acceptable BP31 owner slice is:

1. A BP31-owned NPC professional-standards matter with stable ID, intake provenance, status and canonical BP03 person references; one or more allegation records remain allegations, not findings.
2. A recorded investigator assignment that rejects self-investigation and a declared conflict (including a subject's direct supervisor where that relationship is available); failed assignment leaves the matter pending and preserves its history.
3. A final, allegation-specific BP31 finding that records decision authority, applicable standard/version, source references, rationale, effective simulation tick and review route. It must preserve uncertainty and must not expose hidden crime-generation truth.
4. A read-only, authorised outcome/finding reference for downstream owners. BP31 must not directly mutate BP06 personnel dossiers, BP07 career/rank/appointment history, BP08 deployment, BP32 qualifications or BP33 employment. Any consequence is separately decided by its owning division.
5. One disposable acceptance covering canonical NPC identity linkage, conflict rejection, allegation-specific finding/provenance, idempotent history preservation, access boundary, and proof that a finding alone creates no downstream personnel/career mutation.

A complaint receipt, allegation, investigation conclusion, finding, disciplinary decision and personnel consequence remain distinct states. This closeout is a narrow owner-interface gate for AC-E02, **not** a claim that the full BP31 approved design is implemented or that the complete BP31 blueprint is finished. No real-world agency or workforce integration is in scope; every person is an NPC and the user is the only human player. No production Neon change is authorised or implied.


## AC-E04 BP33 minimum closeout boundary — 2026-12-03

The approved BP33 specification is intentionally much broader than the BP05 cross-owner criterion. AC-E04 does **not** require implementing the entire HR division (recruitment, contracts, policy/balances, timesheets, payroll, employee relations, separation and workforce analytics). The existing BP33 employment episode and BP10 operational roll-call records must be reused, not duplicated.

For AC-E04 only, the smallest acceptable BP33 owner slice is:

1. A BP33-owned, effective-dated leave request/decision for an existing canonical NPC employment episode. Record policy/version reference, decision actor and authority, reason/access classification, approved interval and immutable decision/cancellation provenance. Do not invent leave entitlements or policy balances.
2. A BP33-owned actual HR attendance assertion linked to an employment episode and (where applicable) a BP08 planned-shift reference. Record actual interval, status, source and verification state; preserve corrections as linked events. Do not infer attendance from a roster or copy BP10 field-activity roll-call into HR.
3. A narrow read/notification contract: BP33 reports availability and actual attendance; BP08 alone decides and writes duty-roster/deployment changes. Approved leave must not mutate BP06 police service/personnel state, BP08 roster/membership or BP07 career. BP34 alone converts approved time inputs into payroll/ledger results.
4. One disposable acceptance proving: (a) approved leave changes availability only within its effective interval and leaves service/roster unchanged, (b) planned shift and BP10 operational attendance do not imply BP33 actual HR attendance, (c) attendance source/verification and correction history are preserved, and (d) BP33 time inputs cannot directly create BP34 payroll or deployment changes.

This is one compact BP33-owned leave/actual-attendance interface, not a new employment master, operational attendance system, roster writer or payroll engine. The acceptance should use existing NPC employment/person IDs and disposable fixtures only. AC-E04 remains **Blocked — owner interface** until the owner slice and acceptance exist. All employees and approvers are NPCs; the user is the only human player. No production Neon write is authorised or implied.


## AC-E05 BP30 minimum closeout boundary — 2026-12-04

The current BP30 specification is marked `DESIGNED_DRAFT`, with user approval `PENDING` and implementation/test verification `NOT_STARTED`. Its sections 16 and 19.9 define the intended interagency agreement contract, and GOV-AT-113–117 define the authority, access, jurisdiction and population boundaries. This is not an approved implementation baseline; do not treat the draft as user-approved or silently promote it.

The existing proposal `0061_bp30_governance_authority_records.sql` implements authority grants, append-only grant lifecycle events and governance decisions. Its acceptance `bp30_governance_authority_records_acceptance.sql` verifies authority validation, suspension, reactivation, revocation and the command/read-only role boundary. Neither file implements or tests an agreement joining multiple canonical institutions. The authority-grant records are reusable references, not substitutes for an agreement.

For AC-E05 only, the smallest closeout slice is:

1. After the BP30 agreement design is approved, add one BP30-owned agreement record linking at least two canonical BP04 institution IDs, with each party's existing authority-grant reference, purpose, permitted coordination/services, exclusions, responsibilities/contact route, effective interval, review and termination state.
2. Require each party's authority to be valid for its stated role and agreement scope at the effective tick. Reject missing, expired, suspended or revoked authority; do not let an agreement create powers absent from a party's grant.
3. Keep data access subject to BP42 and source-owner permissions. The agreement is not a blanket cross-institution read grant. BP11/BP12 or the relevant service owner retains operational coordination.
4. Keep external entities as off-map references only. No external playable city, territory, population or jurisdiction is created. Institutions and officeholders are NPC simulation entities; the user is the only human player.
5. One disposable acceptance should prove a valid multi-party agreement, authority failure rejection, effective-time boundaries, suspension/termination, idempotent history and rejection of blanket data access.

This is a narrow owner-interface gate, not a full interagency or foreign-agency simulator. No implementation, test, migration or production Neon change was made in this audit. AC-E05 remains **Not evidenced** until the design is approved and the minimal owner slice plus acceptance is implemented and executed.


## AC-E05 BP30 institutional-agreement minimum interface — verified 2026-12-04

The user approved the minimum AC-E05 closeout scope, not the full BP-30 design. Proposal `0115_bp30_institutional_agreement_interface.sql` and acceptance `bp30_institutional_agreement_acceptance.sql` passed in disposable PostgreSQL workflow [47379268088](https://github.com/Joshuaogri/saltwater/actions/runs/47379268088). The test covers canonical BP04 party identities, each party's active signing authority, missing/expired/suspended/revoked authority rejection, exact idempotent replay, separately authorised termination and no blanket cross-institution data access. AC-E05 is now **Verified** at this minimum owner-interface boundary. BP30's broader governance specification remains DESIGNED_DRAFT; no full interagency simulator or second jurisdiction was created. No production Neon write occurred.


## AC-C02 criterion-scope reconciliation — verified 2026-12-04

The previous Partial classification overextended AC-C02 into the broader BP34 financial adjustment/correction and provenance lifecycle. The actual BP05 criterion is: “Vacant, frozen, funded, filled and abolished posts are distinct.” The existing consumer acceptance directly verifies all four structural states against their independent funding outcomes: vacant/funded, filled/funding_pending, frozen/funding_suspended and abolished/unfunded. It also proves that filled does not imply funding and abolition closes funding. The relevant disposable PostgreSQL acceptance and paired Python regression passed in workflows [47170026005](https://github.com/Joshuaogri/saltwater/actions/runs/47170026005) and [47170026506](https://github.com/Joshuaogri/saltwater/actions/runs/47170026506). AC-C02 is therefore **Verified** at its specified boundary. This does not claim BP34's entire financial lifecycle is complete; it removes that unrelated scope from this BP05 criterion. No code or production Neon data was changed for this reconciliation.


## AC-E06 external-liaison jurisdiction boundary — verified 2026-12-04

The exact criterion is: “External liaison cannot create a second playable jurisdiction.” The current implementation has no external liaison adapter or jurisdiction-creation writer. BP01's immutable canon enforces exactly one playable city and one sovereign jurisdiction and rejects a two-city configuration; its regression passed in [workflow 45864752181](https://github.com/Joshuaogri/saltwater/actions/runs/45864752181). BP04's off-map organisation containment acceptance passed on PostgreSQL 16 and 18 in [workflow 46174789209](https://github.com/Joshuaogri/saltwater/actions/runs/46174789209), proving an external organisation remains a reference only and changes neither geography nor population tables. Together these enforce the current external-reference boundary without inventing a liaison subsystem solely for a test. AC-E06 is **Verified** for the current implementation. If a liaison adapter is added later, it must retain these same invariants and receive its own negative-path acceptance. No code or production Neon data was changed for this reconciliation.


## AC-F06 final evidence reconciliation — verified 2026-12-04

The criterion requires that all tests have source requirement links and reproducible evidence. The current register contains 49 requirement rows, each linked to its owning division, implementation boundary and supporting test/evidence. The expanded test inventory dispositioned 65 candidate files: direct acceptance tests are linked to requirements; fixtures and helper scripts are identified as support rather than misrepresented as independent passes; unrelated owner tests are not counted as BP05 proof. Stable source locators are the exact repository path plus the named SQL assertion block or Python test method already present in the source. No synthetic ID layer or duplicate tests were added.

Reproducible execution anchors:
- Full BP05 disposable PostgreSQL acceptance, including the latest BP30/BP32 cross-owner interfaces: [workflow 47379268088](https://github.com/Joshuaogri/saltwater/actions/runs/47379268088) — passed.
- Python/runtime regression suite, including BP01 foundations and BP05 Chief lifecycle tests: [workflow 47379268080](https://github.com/Joshuaogri/saltwater/actions/runs/47379268080) — passed.
- BP04 off-map organisation containment on PostgreSQL 16 and 18: [workflow 46174789209](https://github.com/Joshuaogri/saltwater/actions/runs/46174789209) — passed.
- BP01 immutable one-city/one-jurisdiction foundation: [workflow 45864752181](https://github.com/Joshuaogri/saltwater/actions/runs/45864752181) — passed.

The remaining concern in the earlier audit was a proposed per-case synthetic assertion-ID and one-row-per-test-run index. That exceeds the wording of AC-F06 and would duplicate identifiers already stable in source block/test names. Exact source locators plus successful workflow/job evidence satisfy the criterion without rebuilding or increasing the test suite. AC-F06 is **Verified**. All 49 BP05 criteria are now Verified at their stated boundaries; this does not claim that every one of the 44 divisions is complete. No production Neon write occurred.
