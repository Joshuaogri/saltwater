# BP28–BP35 Source-to-Catalogue Traceability Review — 2026-12-09

**Branch:** `main`  
**Purpose:** Source-first mapping of the eight streamlined formal acceptance catalogues to actual specifications, runtime modules and focused tests.  
**Status boundary:** This is a traceability review, not a test execution report, implementation certification or completion declaration. No legacy acceptance IDs have been invented.

## Method

The formal denominator for BP28–BP35 is 84 criteria: 9, 9, 10, 10, 14, 10, 12 and 10 (BP32's expanded Academy catalogue supersedes its former 10-criterion compact catalogue). Test names below are mapped only to the behaviours they visibly exercise. They do not prove a full criterion passes. Database-backed SQL acceptance scripts are identified separately from Python unit tests; their presence is not evidence that they were run successfully in this review. No production Neon write, migration or import was performed.

## BP28 — Courts and outcomes (9)

**Source:** `docs/blueprint/divisions/BP-28-COURTS-AND-OUTCOMES.md`; runtime `runtime/bp28_courts_outcomes.py`; tests `test_bp28_courts_outcomes.py` and `test_bp28_bp29_bridge.py`.

| Criterion | Source requirement | Existing focused test evidence |
|---|---|---|
| BP28-AT-01 | Proceeding links to filed BP27 matter, person, charge and source versions | `test_only_bp27_filed_charge_is_received` |
| BP28-AT-02 | Hearing scheduling, participants, attendance and adjournment | `test_hearing_listing_and_adjournment` |
| BP28-AT-03 | Procedural events and material treatment preserve source references | `test_material_treatment_is_source_link_only` |
| BP28-AT-04 | Explicit judicial verdict; no automatic conversion from charge | `test_verdict_requires_hearing`; `test_verdict_is_separate_from_charge_and_sentence` |
| BP28-AT-05 | Separate court orders and sentence, with BP29 handoff | `test_sentence_requires_guilty_verdict`; `test_sentence_and_orders_have_separate_refs`; bridge tests |
| BP28-AT-06 | Appeal, variation, reversal and correction preserve judgment lineage | No focused appeal/reversal test identified |
| BP28-AT-07 | Public, sealed, protected and redacted access through BP42 | No focused access-control test identified |
| BP28-AT-08 | BP27/BP29/custody/person owner acknowledgements | Bridge tests cover sentence, custodial release and community supervision; full owner acknowledgements not demonstrated |
| BP28-AT-09 | Durable chronology, recovery and BP43 evidence | `test_duplicate_event_and_non_monotonic_tick_rejected` covers event ordering only; no restore test |

**Unproven:** pleas, applications and rulings; representation and attendance detail; appeals and legal lineage; protected court records; court order owner acknowledgements; durable recovery. Compact source explicitly leaves persistence to BP38/BP39.

## BP29 — Corrections (9)

**Source:** `docs/blueprint/divisions/BP-29-CORRECTIONS.md`; runtime `runtime/bp29_corrections.py`; tests `test_bp29_corrections.py` and `test_bp28_bp29_bridge.py`.

| Criterion | Source requirement | Existing focused test evidence |
|---|---|---|
| BP29-AT-01 | Valid sentence/order and accepted receiving handover | `test_rejects_sentence_without_guilty_verdict`; `test_custodial_sentence_requires_institution`; `test_admission_requires_receiving_acknowledgement` |
| BP29-AT-02 | Canonical person, sentence, dates, duration and conditions | Sentence validation tests; full canonical identity/date reconciliation not established |
| BP29-AT-03 | Departure, arrival and receiving acceptance transfer | `test_admission_requires_receiving_acknowledgement`; BP28/BP29 bridge |
| BP29-AT-04 | Sentence administration, time served, credits, restrictions and reviews | `test_custodial_admission_starts_execution`; detailed BP37 time/review/credit behaviour not tested |
| BP29-AT-05 | Welfare, rehabilitation, education, family contact and purpose-limited casework | No dedicated welfare/casework tests identified |
| BP29-AT-06 | Incidents, allegations, findings, sanctions and appeals remain distinct | No dedicated incident/discipline/appeal tests identified |
| BP29-AT-07 | Release and community supervision require authority and conditions | `test_community_supervision_is_separate`; `test_completion_requires_authority`; `test_release_requires_court_order` |
| BP29-AT-08 | Sentence variation, reversal, recall and mistaken-identity correction | No dedicated variation/reversal/recall test identified |
| BP29-AT-09 | BP42 security, BP39 recovery and BP43 evidence | Event ID/tick test only; no permissions or durable restore test |

**Unproven:** sentence time accounting, reviews and credits, rehabilitation and welfare, incidents and discipline, parole/licence conditions, appeals/recall, security and persistence. Compact spec expressly excludes database persistence.

## BP30 — Department governance (10)

**Sources:** `docs/blueprint/divisions/BP-30-DEPARTMENT-GOVERNANCE.md`; runtime `runtime/bp30_governance.py`; tests `test_bp30_governance.py`, `test_bp30_authority_gate.py`; SQL acceptance files `bp30_governance_authority_records_acceptance.sql`, `bp30_governance_authority_recovery_acceptance.sql`, `bp30_institutional_agreement_acceptance.sql`.

| Criterion | Source requirement | Existing focused test evidence |
|---|---|---|
| BP30-AT-01 | Issuer, authority, scope, effective period and version | `test_records_approved_governance_decision`; `test_real_grant_authorises_only_matching_holder_action_scope_and_time` |
| BP30-AT-02 | Command accountability resolves to current BP06/BP08 assignments | No direct end-to-end command-assignment test identified in these suites |
| BP30-AT-03 | Appointment, renewal, retirement, vacancy and succession | BP30 governance review/owner-handover tests; the full Chief succession policy is not proven by this suite |
| BP30-AT-04 | Policy lifecycle and immutable decision history | Approved/refused/suspend/reactivate/revoke and invalid-transition tests |
| BP30-AT-05 | Delegation bounded by holder, action, scope and time | Authority-gate matching, unknown/reference-only denial and revocation tests |
| BP30-AT-06 | Institutional agreements with parties, obligations, term and review | SQL acceptance file exists; Python suite does not establish successful SQL execution here |
| BP30-AT-07 | Oversight, exceptions, conflicts and audit | NPC review, conflict, late filing, stay expiry, notice and owner handover tests |
| BP30-AT-08 | NPC officeholders stay within authority and player boundary | Player-own-review, NPC actor, appointed-reviewer and authority-gate tests |
| BP30-AT-09 | Downstream divisions consume versioned governance decisions | Specialist owner-route, real BP19–BP27 API and unlisted-route denial tests |
| BP30-AT-10 | Durable authority records and recovery with BP43 evidence | PostgreSQL resolver and SQL recovery acceptance assets exist; no claim of production migration or live Neon verification |

**Important scope note:** BP30 source documents a substantial NPC promotion-review service and downstream owner acknowledgements. The BP30-to-BP41 handoff now supplies explicit BP42-authorized actor context for notification creation, provider-receipt recording and recipient acknowledgement; the BP41 reference adapter fails closed when its authorizer is absent or denies. The provider receipt remains an in-memory reference receipt, and the transactional delivery-to-review/cross-owner outbox remains a release gate. Database proposal/SQL assets are not production persistence. Do not treat this bounded handoff as completed durable integration.

## BP31 — Professional standards (10)

**Source:** `docs/blueprint/divisions/BP-31-PROFESSIONAL-STANDARDS.md`; runtime `runtime/bp31_professional_standards.py`; test `test_bp31_professional_standards.py`; SQL acceptance file `bp31_minimum_professional_standards_acceptance.sql`.

| Criterion | Source requirement | Existing focused test evidence |
|---|---|---|
| BP31-AT-01 | Complaint intake, stable matter, source, subject and confidentiality | `test_receives_matter_and_links_subject` |
| BP31-AT-02 | Independence, conflicts, investigator assignment and recusal | No focused conflict/recusal test identified |
| BP31-AT-03 | Triage, investigation and authorised source-linked work | `test_investigation_requires_allegation` |
| BP31-AT-04 | Notice, response, representation and impartial process | No dedicated fair-process test identified |
| BP31-AT-05 | Finding per allegation with source and review | `test_finding_requires_review_and_linked_source`; `test_records_finding_without_changing_source` |
| BP31-AT-06 | Separate outcome, appeal, overturn and reinstatement | `test_outcome_requires_decision_and_authority`; `test_records_outcome_separately_from_finding`; appeals not tested |
| BP31-AT-07 | Minimum-necessary BP06/BP33 personnel interface | No downstream restricted publication test identified |
| BP31-AT-08 | Confidentiality in search, reports, exports and NPC dialogue | No comprehensive confidentiality/output test identified |
| BP31-AT-09 | Access audit, retention and legal holds | `test_history_and_actor_rules` covers event history/actor only |
| BP31-AT-10 | BP43 fair-process, conflict, appeal, access and recovery evidence | No full BP43 integration demonstrated |

**Unproven:** independent assignment and recusal, fair notice and response, representation, appeal/reinstatement, restricted personnel publication, protected output surfaces, retention/legal holds and persistence. Compact runtime has no database persistence.

## BP32 — Police Academy, training and professional development (14 expanded criteria)

**Sources:** `docs/blueprint/divisions/BP-32-TRAINING-AND-DEVELOPMENT.md`; [expanded Police Academy behemoth design](../design/BP-32-SALTWATER-POLICE-ACADEMY-BEHEMOTH-DESIGN.md); existing compact runtime and tests. The compact baseline remains useful but does not satisfy the expanded institutional scope.

| Criterion | Source requirement | Existing focused test evidence |
|---|---|---|
| BP32-AT-01 | Stable versioned course, competency, prerequisite and assessment standard | `test_registers_versioned_course` |
| BP32-AT-02 | Eligibility by age, service, role, prerequisite and authority | SQL age/admission/guard assets exist; Python test suite does not establish all eligibility integrations |
| BP32-AT-03 | Enrolment, attendance, absence, withdrawal and completion | `test_attendance_is_not_course_completion`; `test_missed_session_does_not_infer_failure` |
| BP32-AT-04 | Rubric, assessor and evidence-backed assessment | `test_assessment_requires_completed_course`; assessment SQL assets exist |
| BP32-AT-05 | Award, expiry, suspension/revocation and explicit authority | `test_failed_assessment_does_not_award_qualification`; `test_pass_requires_separate_authorised_award`; `test_award_validity_and_expiry` |
| BP32-AT-06 | Exact BP06 qualification and BP08 posting interface | No end-to-end BP06/BP08 acknowledgement test identified |
| BP32-AT-07 | Remediation, reassessment, appeal and correction | No dedicated remediation/appeal test identified |
| BP32-AT-08 | Instructor eligibility, resource capacity, facilities and equipment | No capacity/qualification-of-instructor test identified |
| BP32-AT-09 | NPC learners follow same eligibility/evidence rules | Actor/event tests only; full NPC training progression not proven |
| BP32-AT-10 | Persistence and BP43 evidence | No focused durable recovery test identified |

**Expanded status: IN PROGRESS.** The old 10-criterion compact catalogue is superseded by the 14-criterion ACA-01–ACA-14 catalogue in the approved design. The compact course engine remains the foundation. Recruit graduation, all-rank mandatory recurrent training, supervisory and command programmes, Intelligence College, specialist schools, Aviation/Flight School, electives/credits, operation-linked individual honours assessment and medal issue, and NPC Academy operation remain to be implemented and verified. The old compact Actions run does not verify these features. SQL acceptance files require run evidence before they count as passed.

## BP33 — Human resources (10)

**Source:** `docs/blueprint/divisions/BP-33-HUMAN-RESOURCES.md`; runtime `runtime/bp33_human_resources.py`; test `test_bp33_human_resources.py`; SQL acceptance files for full shift/work-rest readiness, roster attendance evidence, roster availability, controlled work/rest policy writer, minimum HR leave/attendance and work/rest policy registry.

| Criterion | Source requirement | Existing focused test evidence |
|---|---|---|
| BP33-AT-01 | Existing canonical person/employment episode, no duplicate identity | Employment references are part of fixtures; no full identity reconciliation test identified |
| BP33-AT-02 | Authorised appointment, rank, post and service dates | No direct BP05/BP06/BP30 appointment integration test identified |
| BP33-AT-03 | Leave, absence, attendance, return, transfer and separation lifecycle | Approved/declined leave, interval, cancellation and attendance tests |
| BP33-AT-04 | Work/rest limits and deployability via BP08 | SQL work/rest, roster and availability acceptance assets exist; unit test does not prove full BP08 readiness |
| BP33-AT-05 | Pay/entitlements flow to BP34 without duplicate calculation | `test_attendance_verification_controls_payroll_input` |
| BP33-AT-06 | Performance/development separate from discipline | No performance/development test identified |
| BP33-AT-07 | Protected medical, welfare, personal and disciplinary data | No dedicated restricted-record access test identified |
| BP33-AT-08 | Reconcile headcount, vacancies, posts and assignments | SQL roster/availability assets exist; full reconciliation not established by the Python suite |
| BP33-AT-09 | NPC employment and time-bound availability | Actor validation only; NPC work/rest cohort acceptance not proven |
| BP33-AT-10 | Auditable, recoverable HR changes and BP43 evidence | `test_actor_and_event_validation` only; no durable restore test |

**Unproven:** complete employment episode management, appointment integration, full work/rest and shift reconciliation, protected HR access, performance records, NPC workforce coverage and persistence. The compact spec explicitly states no Neon writes/imports/uploads.

## BP34 — Finance and procurement (12)

**Source:** `docs/blueprint/divisions/BP-34-FINANCE-AND-PROCUREMENT.md`; runtime `runtime/bp34_finance.py`; test `test_bp34_finance.py`; SQL acceptance assets for commitment concurrency, controlled budget approval and police post funding.

| Criterion | Source requirement | Existing focused test evidence |
|---|---|---|
| BP34-AT-01 | Authorised financial actor, delegation, purpose and fiscal period | `test_commitment_requires_matching_currency_and_authority` |
| BP34-AT-02 | Approved budget, revisions, transfers and limits | `test_budget_has_effective_interval`; `test_commitment_cannot_exceed_available_budget`; SQL budget approval asset |
| BP34-AT-03 | Commitment lifecycle and explicit close | Commitment limit and explicit one-way close tests |
| BP34-AT-04 | Sourcing, competition/exception, evaluation and award | No procurement process test identified |
| BP34-AT-05 | Supplier identity resolves to BP04 canonical supplier | No supplier master/duplicate test identified |
| BP34-AT-06 | Contract, purchase order, milestones and variations | No contract/purchase-order test identified |
| BP34-AT-07 | Invoice, matching, payment, rejection and refund | No invoice/payment/refund test identified |
| BP34-AT-08 | Balanced, attributable and immutable ledger | Balanced journal, unbalanced rejection, line validity and integer minor-unit tests |
| BP34-AT-09 | Payroll and post funding reconcile with BP08/BP33 | SQL police-post funding asset; no end-to-end payroll reconciliation demonstrated |
| BP34-AT-10 | Concurrency and idempotent financial effects | Shell/SQL commitment concurrency assets exist; no run result asserted here |
| BP34-AT-11 | Separation of request, approval, receipt and payment | No full separation-of-duties workflow test identified |
| BP34-AT-12 | Durable financial recovery and BP43 evidence | No focused restore test identified |

**Unproven:** procurement sourcing, supplier controls, contracts, invoices/payments/refunds, segregation of duties, payroll and post funding end-to-end, concurrency execution evidence and durable recovery. The compact runtime is explicitly non-persistent.

## BP35 — Simulation engine (10)

**Source:** `docs/blueprint/divisions/BP-35-SIMULATION-ENGINE.md`; reused runtime modules `runtime/kernel.py`, `runtime/event_engine.py`, `runtime/scheduling.py`, `runtime/simulation_director.py`; tests `test_runtime_kernel.py`, `test_event_engine.py`, `test_simulation_director.py`.

**Architecture clarification:** there is no separate `runtime/bp35_simulation_engine.py`. The BP35 specification explicitly reuses the existing shared kernel, event engine, scheduler and one Simulation Director. This is intentional reuse, not a missing duplicate module.

| Criterion | Source requirement | Existing focused test evidence |
|---|---|---|
| BP35-AT-01 | Player presence and explicit run/pause/resume/stop lifecycle | Kernel bootstrap, lifecycle and stopped/paused time tests; event intake requires running/present runtime |
| BP35-AT-02 | One bounded NPC Director; NPC knowledge/authority boundaries | Shared director cycle, bounded budgets, BP42 authorisation and denial tests |
| BP35-AT-03 | Causal event prerequisites, ownership and version contracts | Registered type/version/owner contract and causal-child-waits-for-parent tests |
| BP35-AT-04 | Deterministic order and reproducible dispatch | Due ordering by priority/stable event ID; stable kernel tick/causation tests |
| BP35-AT-05 | Hidden-truth isolation across event/output surfaces | Permission denial before handler and safe outcome receipts are tested; comprehensive hidden-truth output matrix not demonstrated |
| BP35-AT-06 | No offline/paused world or NPC activity | Paused/absent/recovering freeze tests across kernel, event engine and Director |
| BP35-AT-07 | Domain ownership remains with domain blueprints | Owner contract enforcement; no domain handler bypass. Full all-blueprint owner matrix remains broader acceptance |
| BP35-AT-08 | Retry, quarantine, failure and idempotency | Idempotent submission, effectively-once receipt, retries/quarantine, invalid handler result and stale claim tests |
| BP35-AT-09 | Canonical BP37 time, BP38 records and BP39 recovery | Kernel recovery/safe halt freezes time; durable BP38/BP39 integration and restore evidence remain separate |
| BP35-AT-10 | BP43 evidence for command, NPC knowledge, ordering, pause, retry and recovery | Focused component suites cover substantial slices; no complete BP43 cross-domain evidence bundle established here |

**Unproven:** complete hidden-truth negative testing across every player-facing output, all-domain owner/version contract inventory, durable BP38/BP39 state restoration and the complete BP43 cross-domain scenario suite. The source labels current automated verification pending; this review does not upgrade it.

## Consolidated conclusion

- **80 formal criteria** across BP28–BP35 remain the sign-off denominator.
- The focused tests provide useful executable slices, with notable depth in BP30 authority/review, BP32 course/award separation, BP34 ledger arithmetic and BP35 kernel/event/Director behaviour.
- SQL acceptance assets are not counted as passed merely because they exist.
- BP28 appeals/access/recovery, BP29 sentence administration and welfare, BP31 fair process/conflicts, BP32 resource/appeal integration, BP33 protected HR/workforce reconciliation, and BP34 procurement/payment workflows remain material gaps.
- BP35 is intentionally assembled from existing shared runtime components; do not create a duplicate engine module.
- **No BP28–BP35 status is promoted to COMPLETE by this document.** Implementation, test execution, CI, durable persistence and BP43 evidence remain separate gates.

## 2026-12-10 compact player-workflow completion update

The following compact player-facing workflows were connected to the existing domain runtimes and recorded COMPLETE on `main` after focused tests passed. This update supplements the source-to-catalogue mappings above; it does not claim that every formal criterion or durable platform integration is complete.

| Blueprint | Compact playable scope | Focused verification |
|---|---|---|
| BP28 Courts and Outcomes | Filed legal referral → hearing/material → verdict and court order | [48554122904](https://github.com/Joshuaogri/saltwater/actions/runs/48554122904) |
| BP29 Corrections | Receive exact BP28 guilty sentence; custodial admission/community supervision; authorised completion/release | [48555978216](https://github.com/Joshuaogri/saltwater/actions/runs/48555978216) |
| BP30 Department Governance | NPC-led governance decisions, status history, active/suspended/revoked state | [48556359416](https://github.com/Joshuaogri/saltwater/actions/runs/48556359416) |
| BP31 Professional Standards | Complaint intake, allegation/source, NPC review, finding and outcome | [48556931074](https://github.com/Joshuaogri/saltwater/actions/runs/48556931074) |
| BP32 Police Academy | Earlier compact course workflow only; expanded Academy is IN PROGRESS and is not complete | Earlier baseline run [48557408804](https://github.com/Joshuaogri/saltwater/actions/runs/48557408804) does not verify expanded scope |
| BP33 Human Resources | Leave decisions/cancellation and actual attendance; verified attendance only as BP34 input | [48557822018](https://github.com/Joshuaogri/saltwater/actions/runs/48557822018) |
| BP34 Finance and Procurement | Approved budgets, commitments, settled/cancelled reservations and balanced journals | [48558137996](https://github.com/Joshuaogri/saltwater/actions/runs/48558137996) |
| BP35 Simulation Engine | Existing kernel clock, scheduler and single Simulation Director retained and verified | [48558259529](https://github.com/Joshuaogri/saltwater/actions/runs/48558259529) |

BP28–BP31 and BP33–BP35 remain compact single-player gameplay completions as recorded above. BP32 is explicitly reclassified IN PROGRESS because its approved expanded Academy scope supersedes the earlier compact-only completion label. These records do not claim durable restart persistence or production database deployment. All records remain in-session where specified; no production Neon write or upload was made.
