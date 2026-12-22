# Saltwater BP17–BP44 Streamlined Acceptance Catalogue

**Status:** Revised consolidated catalogue — approved scope reduction requested by the player  
**Applies to:** BP17 through BP44 inclusive (28 divisions)  
**Branch:** main  
**Ceiling:** 40 formal acceptance criteria per blueprint; this revision deliberately targets 8–14 per blueprint.  
**Purpose:** Replace excessive, fragmented sign-off catalogues with a small set of outcome-based criteria that can be tested end-to-end.

## 1. Governing rules

1. This is the canonical formal acceptance catalogue for BP17–BP44. The earlier long-form AT lists in individual design documents are retained as historical source material and traceability, but are no longer separate sign-off obligations.
2. A criterion may combine several closely related field/state checks only where they represent one coherent user-visible or domain invariant. Independent safety, authority, privacy, custody, money, population, or recovery outcomes must not be hidden inside an unrelated criterion.
3. Every criterion must have an owner, an observable pass/fail result, and evidence recorded by BP43. “Designed”, “implemented”, “tested”, “verified”, and “production-persisted” remain distinct statuses.
4. This reduction changes the formal acceptance catalogue, not the operational meaning of a blueprint. It does not remove domain capabilities, policy safeguards, source provenance, permissions, audit history, or regression coverage.
5. Existing detailed test files, SQL acceptance scripts, adversarial tests, and migration checks remain useful regression evidence. They are not counted as additional formal criteria unless explicitly mapped to one of the criteria below.
6. Each blueprint's formal catalogue is numbered locally from 01. No catalogue may exceed 40 criteria. Additional test cases are implementation-level subtests mapped to a parent criterion, not new formal criteria.
7. Criteria are not deemed passed merely because they are written here. BP43 must record reproducible execution evidence. A criterion may be marked not applicable only with a reason, owner approval and BP44 change record.
8. Cross-blueprint criteria test the interface contract; they do not transfer ownership of the referenced domain.

## 2. Catalogue summary

| Blueprint | Domain | Formal criteria |
|---|---|---:|
| BP17 | Victims and witnesses | 12 |
| BP18 | Suspects and offenders | 12 |
| BP19 | Interviews and interrogations | 12 |
| BP20 | Surveillance | 9 |
| BP21 | Intelligence | 9 |
| BP22 | Crime scenes | 9 |
| BP23 | Evidence management | 10 |
| BP24 | Forensic examination | 9 |
| BP25 | Arrests and warrants | 10 |
| BP26 | Custody management | 12 |
| BP27 | Legal processes | 10 |
| BP28 | Courts and outcomes | 9 |
| BP29 | Corrections | 9 |
| BP30 | Department governance | 10 |
| BP31 | Professional standards | 10 |
| BP32 | Training and development | 10 |
| BP33 | Human resources | 10 |
| BP34 | Finance and procurement | 12 |
| BP35 | Simulation engine | 10 |
| BP36 | Relationships and social context | 9 |
| BP37 | Time and scheduling | 12 |
| BP38 | Records and databases | 14 |
| BP39 | Persistence and recovery | 12 |
| BP40 | Interface | 10 |
| BP41 | Notifications and reporting | 10 |
| BP42 | Security and permissions | 14 |
| BP43 | Testing and quality assurance | 12 |
| BP44 | Configuration and change control | 12 |
| **Total** | **28 blueprints** | **299** |

**Maximum permitted:** 40 per blueprint. **Actual maximum in this catalogue:** 14.

## 3. BP17 — Victims and witnesses (12)

- **BP17-AT-01 — Canonical participant link:** Every participant resolves to one BP03 person reference or an explicitly unresolved, source-backed identity; BP17 never creates a shadow person.
- **BP17-AT-02 — Multiple independent roles:** A person can hold concurrent or successive case-specific roles; each role has its own source, status, effective period and history.
- **BP17-AT-03 — Neutral role semantics:** Alleged victim, affected person, witness, caller, reporter, representative and support-person labels never establish guilt, credibility or evidential truth.
- **BP17-AT-04 — Role lifecycle and correction:** Proposed, active, disputed, withdrawn, mistaken, ended and reopened states follow authorised transitions; corrections preserve prior values and reasons.
- **BP17-AT-05 — Safe contact:** Contact points and preferences are purpose-limited, verified or explicitly unverified, time-bounded and protected; ordinary views do not expose raw sensitive contact details.
- **BP17-AT-06 — Contact history:** Attempts record actor, purpose, authority, channel, time, outcome and source; refusal, silence or failed contact creates no adverse inference.
- **BP17-AT-07 — Needs and accessibility:** Participant-reported needs, accessibility, language, support and availability are distinguishable from professional assessment and third-party claims.
- **BP17-AT-08 — Safeguarding and risk:** Concerns, assessments, mitigations, reviews and escalations preserve basis, uncertainty, authority and restricted access; referral is not proof of allegation.
- **BP17-AT-09 — Support referrals:** Provider referrals track consent/authority, minimum disclosure, delivery, acknowledgement, acceptance, decline and outcome using BP04/BP30 ownership.
- **BP17-AT-10 — Source integrity:** Statements, calls, incidents, exhibits and legal records are linked by exact source/version; BP17 never rewrites source-domain records.
- **BP17-AT-11 — Confidentiality and player agency:** Participant-specific restrictions apply to search, summaries, exports, notifications and NPC dialogue; no unsolicited culprit hint is produced.
- **BP17-AT-12 — Persistence and evidence:** Role, contact, needs, safeguarding, referral and correction histories survive pause/restart and recovery; BP43 evidence maps to all preceding criteria.

## 4. BP18 — Suspects and offenders (12)

- **BP18-AT-01 — Person identity:** Every suspect/offender record references BP03 canonical identity or a controlled unresolved identity; no duplicate person is created.
- **BP18-AT-02 — Role separation:** Suspect, person of interest, charged person, convicted offender, acquitted person and other statuses remain distinct and case-specific.
- **BP18-AT-03 — Evidence-based basis:** Every designation records source, rationale, author, time, confidence and limitations; association, rumour or demographic traits alone cannot establish suspicion.
- **BP18-AT-04 — Status transitions:** Designation, review, removal, charge reference, acquittal and correction use authorised, versioned transitions without erasing prior states.
- **BP18-AT-05 — Alternative explanations:** Exculpatory material, disputed identification, uncertainty and contradictory sources remain visible to authorised users.
- **BP18-AT-06 — Identity resolution:** Aliases, mistaken identity, possible matches and corrections use BP03 reconciliation; similar names or shared contact details never auto-merge people.
- **BP18-AT-07 — Cross-case separation:** One person's role in one case does not automatically propagate suspicion, guilt or status into another case.
- **BP18-AT-08 — Investigative and legal boundaries:** BP18 references BP16 tasks, BP19 interviews, BP25 arrests and BP27 charges without exercising those owners' authority.
- **BP18-AT-09 — Disclosure and access:** Restricted identities, minors/vulnerable participants and sealed status are protected under BP27/BP42 across reads, reports and exports.
- **BP18-AT-10 — No hidden-truth leakage:** Generator truth is not exposed through rankings, metadata, NPC knowledge or inferred status; only the defined exact reveal trigger can disclose it.
- **BP18-AT-11 — Audit and persistence:** Every material designation, review and correction is attributable, time-stamped, versioned and recoverable.
- **BP18-AT-12 — Evidence:** BP43 demonstrates normal, disputed, mistaken, cross-case, access-denied and recovery paths with reproducible results.

## 5. BP19 — Interviews and interrogations (12)

- **BP19-AT-01 — Interview identity:** Each session has a stable ID and links to an existing case and existing participant IDs.
- **BP19-AT-02 — Simple lifecycle:** The player can create, start, pause, resume and complete an interview; invalid transitions are rejected.
- **BP19-AT-03 — Participants and roles:** Only registered participants can speak; simple interview roles are recorded against the session.
- **BP19-AT-04 — Exact dialogue:** Questions, answers, non-answers, volunteered information, notes, breaks and interruptions retain their exact text, speaker, type and order.
- **BP19-AT-05 — NPC replies:** NPC dialogue comes from information already known to that NPC; unknown information produces no fabricated answer.
- **BP19-AT-06 — Hidden-truth boundary:** BP14 hidden occurrence truth is never supplied to an NPC or exposed through ordinary interview dialogue.
- **BP19-AT-07 — Neutral outcomes:** Interviews do not score guilt, credibility or deception from silence, refusal, demeanour or inconsistency.
- **BP19-AT-08 — Player control:** The player chooses interviewees and questions; the system does not reveal the solution or direct the next question.
- **BP19-AT-09 — Derivatives:** Transcripts, summaries, translations and adopted statements remain linked to their source turns.
- **BP19-AT-10 — Corrections and disputes:** Corrections and disputes append history without silently changing original dialogue.
- **BP19-AT-11 — Save and restore:** Interview sessions and turns restore through the existing BP38 record store without duplication or loss.
- **BP19-AT-12 — Test evidence:** BP43 provides passing focused tests for lifecycle, dialogue, NPC source checks, derivatives, corrections, pause and restore.

**Gameplay scope:** BP19 is a text-based feature in a fictional single-player game. Legacy procedural, legal, safeguarding, recording-media and multi-layer permission requirements are traceability material only; they do not require separate real-world systems or new infrastructure.

## 6. BP20 — Surveillance (9)

- **BP20-AT-01 — Operation authority:** Every operation has a defined purpose, scope, case/investigation reference and valid fictional authority record.
- **BP20-AT-02 — Source registration:** Each source has an identity, type, owner, availability, limitations and effective period.
- **BP20-AT-03 — Operation lifecycle:** Planned, authorised, active, paused, completed and cancelled transitions are validated and attributed.
- **BP20-AT-04 — Observation provenance:** Each observation identifies source, observer, time, location/context, method and uncertainty.
- **BP20-AT-05 — Collection limits:** Missing coverage, blind spots, equipment failure and unavailable sources are explicit; absence of observation is not proof of absence.
- **BP20-AT-06 — Derivative integrity:** Notes, summaries and analytical products reference exact source observations and do not replace originals.
- **BP20-AT-07 — Owner boundaries:** BP20 does not create suspects, determine guilt, register exhibits or make intelligence assessments; it links BP18/BP21/BP23 records.
- **BP20-AT-08 — Permissions and time:** Surveillance plans, sources and products obey BP42; no background collection or time progression occurs while paused.
- **BP20-AT-09 — Persistence and evidence:** Operation and observation histories are recoverable and BP43-tested; no unsupported claim of durable Neon integration is made.

## 7. BP21 — Intelligence (9)

- **BP21-AT-01 — Report intake:** Every report retains origin/source reference, receipt time, handling restriction and source limitations.
- **BP21-AT-02 — Separate grading:** Source reliability and information credibility are independently assessed with framework, rationale, actor and time.
- **BP21-AT-03 — Provenance and duplication:** Copies of one originating claim are not counted as independent corroboration; source lineage remains traceable.
- **BP21-AT-04 — Analysis:** Products reference exact source versions and preserve uncertainty, alternatives, gaps, contradictions and confidence.
- **BP21-AT-05 — Dissemination:** Every release identifies recipient, purpose, authority, scope, restrictions and delivery result.
- **BP21-AT-06 — Lifecycle:** Review, correction, supersession, withdrawal and retention preserve prior versions and rationale.
- **BP21-AT-07 — Domain boundaries:** Intelligence is not evidence, proof, charge, guilt or court finding and cannot automatically create cases, suspects, warrants or arrests.
- **BP21-AT-08 — Security and hidden truth:** Sensitive sources and products obey BP42; no demographic proxy, hidden-truth leak or unsolicited investigative recommendation is permitted.
- **BP21-AT-09 — Persistence and evidence:** Reports, assessments, products and dissemination history survive recovery; BP43 provides reproducible evidence.

## 8. BP22 — Crime scenes (9)

- **BP22-AT-01 — Scene identity and link:** Every scene has a stable ID and valid incident/case/location references without duplicating BP02/BP15 identities.
- **BP22-AT-02 — Authority and control:** Scene establishment, access, restriction, transfer and release record authorised actor, purpose, time and scope.
- **BP22-AT-03 — Boundaries and zones:** Scene boundaries, sub-scenes, access points and changes are versioned; uncertain geometry is labelled as uncertain.
- **BP22-AT-04 — Entry log:** Every entry/exit records person, role, purpose, time, authorisation and relevant conditions.
- **BP22-AT-05 — Safety and contamination:** Hazards, protective measures, contamination risks and incidents are recorded and escalated to the proper owner.
- **BP22-AT-06 — Search and observations:** Search activity records method, area, personnel, limitations and observations without converting observation into conclusion.
- **BP22-AT-07 — Evidence transfer:** Items recovered are referred to BP23 with source, recovery context and handover; BP22 does not own exhibit custody.
- **BP22-AT-08 — Scene lifecycle and handover:** Preservation, active examination, review, release and reopening are explicit and historically traceable.
- **BP22-AT-09 — Permissions, persistence and evidence:** Restricted scene data obey BP42, pause/time rules and BP39 recovery; BP43 tests end-to-end scene lifecycle.

## 9. BP23 — Evidence management (10)

- **BP23-AT-01 — Exhibit identity:** Every exhibit has a stable unique ID, item description, source scene/case and registering actor.
- **BP23-AT-02 — Recovery context:** Recovery time, location, method, collector, condition, packaging and limitations are recorded.
- **BP23-AT-03 — Continuity:** Every custody transfer records releasing/receiving parties, time, purpose, condition and acceptance; gaps are explicit.
- **BP23-AT-04 — Integrity and packaging:** Seals, packaging, storage condition, tampering, damage and exceptions are versioned and auditable.
- **BP23-AT-05 — Access and examination:** Opening, sampling, testing, viewing and return require authorised purpose and preserve before/after state.
- **BP23-AT-06 — Digital/source integrity:** Digital acquisitions, hashes, source copies and derivatives are distinguishable and traceable to exact originals.
- **BP23-AT-07 — Forensic interface:** BP24 receives an explicit authorised submission and returns a linked report/result without changing exhibit identity or custody history.
- **BP23-AT-08 — Disclosure and court interface:** Disclosure, court production, retention and disposal follow BP27/BP28 authority and applicable holds.
- **BP23-AT-09 — Corrections and exceptions:** Mislabel, contamination, loss, damage, duplicate and disputed ownership are recorded without erasing history.
- **BP23-AT-10 — Security, persistence and evidence:** Fine-grained BP42 controls and BP38/BP39 persistence are tested; no item is marked complete without continuity evidence.

## 10. BP24 — Forensic examination (9)

- **BP24-AT-01 — Submission acceptance:** Examination requires a valid BP23 exhibit, request, authority, scope and recorded condition.
- **BP24-AT-02 — Method and competence:** Examination method, equipment/reference standard, examiner competence and limitations are recorded.
- **BP24-AT-03 — Sample integrity:** Sampling, consumption, subdivision, transfer and return are linked to exhibit continuity and remaining quantity/condition.
- **BP24-AT-04 — Results and uncertainty:** Observations, results, exclusions, inconclusive findings, limitations and uncertainty are distinguished from interpretation.
- **BP24-AT-05 — Quality assurance:** Controls, peer review, validation, deviations and corrective action are recorded where applicable.
- **BP24-AT-06 — Report provenance:** Every report identifies examiner, method/version, source exhibit and exact source data; corrections supersede rather than overwrite.
- **BP24-AT-07 — Interpretation boundary:** Forensic findings do not automatically establish identity, guilt, causation or a court conclusion.
- **BP24-AT-08 — Disclosure and permissions:** Access and disclosure follow BP27/BP42; confidential material and third-party data are protected.
- **BP24-AT-09 — Persistence and evidence:** Examination records, samples, reports and revisions survive recovery and have BP43 evidence.

## 11. BP25 — Arrests and warrants (10)

- **BP25-AT-01 — Legal/fictional authority:** Each arrest, warrant, search or related action identifies valid fictional authority, scope, decision-maker and version.
- **BP25-AT-02 — Person and case reference:** Action links to canonical BP03 person and relevant BP15/BP16 records without creating duplicate identities.
- **BP25-AT-03 — Grounds and rationale:** Grounds, supporting sources, uncertainty, alternatives and decision rationale are recorded at the time of decision.
- **BP25-AT-04 — Warrant lifecycle:** Application, authorisation, issue, conditions, service, execution, expiry, variation and cancellation are distinct states.
- **BP25-AT-05 — Execution record:** Actor, time, location, action taken, persons present, scope, outcome and deviations are recorded.
- **BP25-AT-06 — Rights and safeguards:** Required notices, access, support, interpreter and welfare interfaces are recorded and escalated to their owners.
- **BP25-AT-07 — Property and exhibits:** Personal property is distinguished from exhibits; seizure and transfer follow BP23 continuity.
- **BP25-AT-08 — Custody handover:** Arrest does not equal custody acceptance; BP26 must explicitly accept or reject handover and retain responsibility correctly.
- **BP25-AT-09 — Corrections and audit:** Invalid, mistaken, withdrawn or varied authority preserves prior actions and triggers appropriate review.
- **BP25-AT-10 — Security, time and evidence:** BP42 restrictions, BP37 pause rules, BP38/BP39 history and BP43 acceptance evidence are enforced.

## 12. BP26 — Custody management (12)

- **BP26-AT-01 — Custody episode:** Every custody episode has a stable ID linked to one canonical BP03 person and originating BP25 action.
- **BP26-AT-02 — Handover decision:** Offer, arrival, acceptance, rejection and redirection are distinct; responsibility changes only on recorded acceptance.
- **BP26-AT-03 — Booking and identity:** Booking records facility, officers, time, source, identity confidence and discrepancies; correction preserves original belief.
- **BP26-AT-04 — Detention authority:** Authority, scope, conditions, start, expiry/review and decision-maker are explicit; no real-world rule is silently assumed.
- **BP26-AT-05 — Custody clock and reviews:** Detention clock, review deadlines, extensions and suspensions use BP37 canonical simulation time and freeze while paused.
- **BP26-AT-06 — Capacity and placement:** Cell/facility capacity, staffing, accessibility, separation and unavailable spaces are checked before allocation and movement.
- **BP26-AT-07 — Risk and safeguarding:** Risk, welfare, observation, vulnerability and protective measures are assessed, reviewed and attributed.
- **BP26-AT-08 — Healthcare and welfare:** Medical concerns, referrals, emergency response and outcomes are recorded with minimum necessary sensitive detail.
- **BP26-AT-09 — Communication and access:** Detainee communication, visits, legal access, interpreter and support arrangements follow configured authority and restrictions.
- **BP26-AT-10 — Property, incidents and movement:** Property is distinguished from exhibits; movements, complaints, injuries, force and incidents preserve source and chronology.
- **BP26-AT-11 — Release and transfer:** Release, bail interface, hospital transfer, court attendance and corrections transfer require explicit authority, conditions and receiving acceptance.
- **BP26-AT-12 — Handover, security and recovery:** Shift handover does not reset clocks or responsibility; BP42 permissions, BP39 recovery and BP43 evidence cover the lifecycle.

## 13. BP27 — Legal processes (10)

- **BP27-AT-01 — Legal matter identity:** Each legal process has a stable ID linked to canonical person, case, charge and source records.
- **BP27-AT-02 — Decision authority:** Charging, prosecution, disclosure, summons and legal directions identify authorised decision-maker and governing fictional rule.
- **BP27-AT-03 — Charge lifecycle:** Proposed, authorised, filed, amended, withdrawn, dismissed and resolved states preserve chronology and source basis.
- **BP27-AT-04 — Disclosure:** Material, schedules, redactions, restrictions, decisions and delivery are versioned, scoped and attributable.
- **BP27-AT-05 — Source preservation:** Statements, exhibits, intelligence, forensic reports and custody records are referenced by exact version; originals are not rewritten.
- **BP27-AT-06 — Participant safeguards:** Witness/victim liaison, summons, representation, special measures and support needs link to BP17/BP19.
- **BP27-AT-07 — Court interface:** Filing, hearing, order and result are transferred to BP28 with acknowledgement and discrepancy handling.
- **BP27-AT-08 — Legal status separation:** Charge, prosecution decision, plea, finding, sentence and appeal remain distinct; no presumption of guilt.
- **BP27-AT-09 — Permissions and retention:** Sealed, privileged, protected and restricted records obey BP42 and applicable retention/hold rules.
- **BP27-AT-10 — Audit and recovery:** Every material legal decision is attributable, versioned, recoverable and BP43-tested.

## 14. BP28 — Courts and outcomes (9)

- **BP28-AT-01 — Court matter:** Every proceeding links to the correct BP27 legal matter, person, charge and source versions.
- **BP28-AT-02 — Scheduling and attendance:** Hearings, participants, representation, attendance and adjournments are recorded against BP37 time.
- **BP28-AT-03 — Procedural events:** Pleas, applications, rulings, evidence references and submissions retain author, time, authority and provenance.
- **BP28-AT-04 — Findings:** Acquittal, conviction, dismissal and other outcomes are explicit court-owned decisions; allegation or charge never becomes a finding automatically.
- **BP28-AT-05 — Orders and sentence:** Orders identify issuing authority, scope, conditions, effective dates and version; sentence execution passes to BP29.
- **BP28-AT-06 — Appeals and correction:** Appeal, variation, reversal and correction preserve original judgment and legal lineage.
- **BP28-AT-07 — Public/restricted record:** Open, sealed, protected and redacted information follows BP27/BP42 access and disclosure rules.
- **BP28-AT-08 — Interfaces:** Outcomes are acknowledged by BP27/BP29 and relevant custody/person records without duplicate identity or authority.
- **BP28-AT-09 — Persistence and evidence:** Court chronology, source references, orders and outcomes survive recovery and are BP43-tested.

## 15. BP29 — Corrections (9)

- **BP29-AT-01 — Reception authority:** A corrections episode requires a valid BP28 order or other explicitly configured authority and accepted handover.
- **BP29-AT-02 — Identity and sentence:** Canonical person, sentence/order, effective date, duration and conditions are validated against source records.
- **BP29-AT-03 — Custody transfer:** Police-to-corrections transfer records departure, arrival, receiving authority and acceptance; responsibility is never inferred.
- **BP29-AT-04 — Sentence administration:** Status, time served, credits, restrictions, reviews and changes follow versioned rules and BP37 time.
- **BP29-AT-05 — Welfare and casework:** Health, safety, rehabilitation, education, family contact and support records are purpose-limited and access-controlled.
- **BP29-AT-06 — Incidents and discipline:** Incidents, allegations, findings, sanctions and appeals remain separate and are attributed.
- **BP29-AT-07 — Release and supervision:** Release, parole/licence or post-sentence supervision requires valid authority, conditions and responsible owner.
- **BP29-AT-08 — Corrections and appeal:** Sentence variation, reversal, recall and mistaken identity preserve prior events and reconcile downstream records.
- **BP29-AT-09 — Security, persistence and evidence:** Sensitive records obey BP42, survive BP39 recovery and have reproducible BP43 evidence.

## 16. BP30 — Department governance (10)

- **BP30-AT-01 — Governance authority:** Every policy, direction, delegation and institutional decision has an authorised issuer, scope, effective period and version.
- **BP30-AT-02 — Command accountability:** Chief, command and delegated responsibilities resolve to current BP06/BP08 assignments; acting authority is distinguishable from substantive rank.
- **BP30-AT-03 — Appointment and succession:** Appointment, renewal, retirement, vacancy, shortlist and succession rules are enforced consistently with approved canon.
- **BP30-AT-04 — Policy lifecycle:** Draft, review, approval, publication, amendment, suspension and withdrawal preserve history.
- **BP30-AT-05 — Delegation limits:** Delegations are purpose-, role-, time- and scope-limited and cannot grant powers beyond the issuer's authority.
- **BP30-AT-06 — Institutional agreements:** Interagency agreements record parties, obligations, limits, term, approval and review.
- **BP30-AT-07 — Oversight and audit:** Governance decisions, exceptions, conflicts and reviews are attributable and reportable to authorised roles.
- **BP30-AT-08 — NPC command operations:** NPC officeholders act only within assigned authority and cannot override player decisions or hidden-truth boundaries.
- **BP30-AT-09 — Cross-domain enforcement:** BP30 decisions are consumed by relevant divisions through explicit versioned interfaces.
- **BP30-AT-10 — Persistence and evidence:** Governance records survive recovery; BP43 tests authority, succession, delegation and change paths.

## 17. BP31 — Professional standards (10)

- **BP31-AT-01 — Complaint intake:** Complaints and conduct concerns receive stable IDs, source, subject, scope and confidentiality classification.
- **BP31-AT-02 — Independence and conflicts:** Conflict checks, investigator assignment and recusal are recorded and enforced.
- **BP31-AT-03 — Triage and investigation:** Triage, evidence collection, interviews and investigative decisions are authorised and chronologically traceable.
- **BP31-AT-04 — Fair process:** Notice, response opportunity, representation, impartial review and procedural safeguards are recorded.
- **BP31-AT-05 — Findings:** Allegation, evidence, analysis, finding and sanction remain distinct; finding standard and rationale are explicit.
- **BP31-AT-06 — Outcomes and appeal:** Advice, training, discipline, referral, appeal, overturn and reinstatement preserve full lineage.
- **BP31-AT-07 — Personnel interface:** Restricted personnel outcomes are published to BP06/BP33 only through authorised, minimum-necessary interfaces.
- **BP31-AT-08 — Confidentiality:** Complainant, witness and subject protections apply to search, reports, exports and NPC dialogue.
- **BP31-AT-09 — Audit and retention:** Every access and material decision is audited; retention and legal holds are respected.
- **BP31-AT-10 — Evidence:** BP43 reproduces fair-process, conflict, appeal, access-control and recovery outcomes.

## 18. BP32 — Training and development (10)

- **BP32-AT-01 — Training catalogue:** Courses, competencies, prerequisites, versions and assessment standards have stable identifiers and owners.
- **BP32-AT-02 — Eligibility:** Admission and progression validate age, service, role, prerequisites and authority under approved rules.
- **BP32-AT-03 — Enrolment and attendance:** Enrolment, attendance, absence, withdrawal and completion are attributed and time-stamped.
- **BP32-AT-04 — Assessment:** Practical, written and observed assessments use defined rubrics, assessors and recorded evidence.
- **BP32-AT-05 — Qualification award:** Award, expiry, suspension and revocation require authorised evidence and approval; completion is not inferred from attendance.
- **BP32-AT-06 — Competency records:** Awards link to BP06 personnel and BP08 authorised posts/units without inventing assignments.
- **BP32-AT-07 — Remediation and appeal:** Failed assessment, reassessment, support, appeal and correction preserve history.
- **BP32-AT-08 — Instructor and resource capacity:** Instructor eligibility, capacity, facilities and equipment are validated before delivery.
- **BP32-AT-09 — NPC training:** NPC progression follows the same eligibility and evidence rules; no unearned qualification is granted.
- **BP32-AT-10 — Persistence and evidence:** Training records and qualification decisions survive recovery and are BP43-tested.

## 19. BP33 — Human resources (10)

- **BP33-AT-01 — Employment identity:** Every employment record references one canonical BP03 person and preserves separate employment episodes.
- **BP33-AT-02 — Appointment and service:** Recruitment, appointment, rank, post, service dates and status require authorised BP06/BP30 decisions.
- **BP33-AT-03 — Workforce lifecycle:** Leave, absence, attendance, return, transfer, suspension, retirement and separation are versioned.
- **BP33-AT-04 — Work/rest and availability:** Rosters, work/rest limits, availability and absence affect deployability through explicit BP08 interfaces.
- **BP33-AT-05 — Pay and entitlements:** Pay, allowances, deductions and entitlements derive from approved policy and link to BP34 financial records.
- **BP33-AT-06 — Performance and development:** Reviews, objectives, support and development actions are attributed and separated from disciplinary findings.
- **BP33-AT-07 — Protected records:** Medical, welfare, personal and disciplinary data use minimum necessary access and purpose limitation.
- **BP33-AT-08 — Workforce reconciliation:** Headcount, vacancies, authorised posts and active assignments reconcile without double-counting personnel.
- **BP33-AT-09 — NPC workforce:** NPC employment and availability are governed by the same rules and do not progress outside simulation time.
- **BP33-AT-10 — Audit and evidence:** HR changes are recoverable, attributable and BP43-tested.

## 20. BP34 — Finance and procurement (12)

- **BP34-AT-01 — Financial authority:** Budgets, commitments, approvals and payments identify authorised actor, delegation, purpose and fiscal period.
- **BP34-AT-02 — Budget control:** Approved budgets, revisions, transfers and limits are versioned and reconciled.
- **BP34-AT-03 — Commitment lifecycle:** Requisition, approval, commitment, amendment, cancellation and settlement have explicit states and history.
- **BP34-AT-04 — Procurement process:** Requirements, sourcing route, competition/exception rationale, evaluation and award are recorded.
- **BP34-AT-05 — Supplier identity:** Suppliers resolve to BP04 canonical business/organisation records; no duplicate supplier identity is created.
- **BP34-AT-06 — Contract and purchase order:** Contract terms, milestones, variations, acceptance and closure are linked and versioned.
- **BP34-AT-07 — Invoice and payment:** Invoice validation, matching, approval, payment, rejection and refund are attributable and idempotent.
- **BP34-AT-08 — Accounting integrity:** Ledger entries balance, retain source references and cannot be silently overwritten or deleted.
- **BP34-AT-09 — Funding and payroll interfaces:** Police post funding, HR entitlements and procurement costs reconcile across BP08/BP33/BP34.
- **BP34-AT-10 — Concurrency and duplicate protection:** Concurrent approvals, commitments and payment retries cannot exceed limits or duplicate financial effects.
- **BP34-AT-11 — Audit and separation:** Request, approval, receipt and payment duties follow configured separation and full audit history.
- **BP34-AT-12 — Persistence and evidence:** Financial transactions and reconciliation survive recovery; BP43 tests value, concurrency and authority controls.

## 21. BP35 — Simulation engine (10)

- **BP35-AT-01 — Player-controlled advancement:** The world advances only when the player enters play and issues an accepted time/action command.
- **BP35-AT-02 — NPC Director:** NPC decisions and actions are generated by the established NPC Director within assigned roles, knowledge and authority.
- **BP35-AT-03 — Causal event execution:** Events respect prerequisites, ordering, ownership and idempotency; no domain action is committed by an unauthorised engine shortcut.
- **BP35-AT-04 — Deterministic state transition:** Same committed state and command produce a reproducible accepted result or a clearly recorded non-deterministic choice.
- **BP35-AT-05 — Hidden-truth isolation:** Engine truth, NPC knowledge and player-visible facts remain separate; exact reveal gate is enforced on all outputs.
- **BP35-AT-06 — No offline activity:** NPC routines, travel, deadlines, dispatch and world events do not progress while the player is absent or paused.
- **BP35-AT-07 — Domain ownership:** BP35 coordinates execution but does not take ownership of personnel, cases, evidence, finance or legal decisions.
- **BP35-AT-08 — Failure handling:** Failed, rejected, deferred and committed events are distinct; retry cannot duplicate effects.
- **BP35-AT-09 — State and chronology:** Engine state aligns with BP37 time, BP38 records and BP39 recovery watermark.
- **BP35-AT-10 — Evidence:** BP43 tests player command, NPC knowledge, event ordering, pause, retry and recovery behaviour.

## 22. BP36 — Relationships and social context (9)

- **BP36-AT-01 — Canonical entities:** Relationship endpoints reference BP03 people and BP04 organisations/properties without duplicating identities.
- **BP36-AT-02 — Relationship semantics:** Family, household, friendship, work, acquaintance, conflict and other links have explicit types and scope.
- **BP36-AT-03 — Effective chronology:** Relationships have source, confidence, effective dates and history; current and historical states are distinguishable.
- **BP36-AT-04 — Multiple perspectives:** Disputed, one-sided, unknown and conflicting relationship claims coexist without forced truth selection.
- **BP36-AT-05 — No guilt inference:** Relationship, proximity, household, demographic or social association alone cannot create suspicion or guilt.
- **BP36-AT-06 — Case relevance:** Case-specific relevance is a reference owned by BP15/BP16 and does not change the underlying relationship record.
- **BP36-AT-07 — Privacy:** Sensitive relationship and household data are purpose-limited and protected in search, aggregation and generated dialogue.
- **BP36-AT-08 — NPC knowledge:** NPCs know only relationships plausibly known to them; hidden/private relationships are not leaked.
- **BP36-AT-09 — Persistence and evidence:** Relationship changes are auditable, recoverable and BP43-tested.

## 23. BP37 — Time and scheduling (12)

- **BP37-AT-01 — Single authoritative clock:** One versioned Saltwater clock/calendar/timezone governs all in-world events.
- **BP37-AT-02 — Explicit advancement:** Time advances only through accepted player commands; real-world elapsed time never advances the simulation.
- **BP37-AT-03 — Pause/resume:** Pause freezes all world activity; resume begins at the exact committed watermark with no catch-up.
- **BP37-AT-04 — Calendar correctness:** Timezone, daylight transitions, leap years, month boundaries and ambiguous civil times follow explicit deterministic rules.
- **BP37-AT-05 — Schedule ownership:** Each schedule and occurrence has a stable ID, owning domain, version and explicit action authority.
- **BP37-AT-06 — Recurrence and exceptions:** Recurrence is bounded, versioned and handles exceptions, skipped and rescheduled occurrences without rewriting history.
- **BP37-AT-07 — Event ordering:** Equal-time events have deterministic ordering and cannot bypass causal prerequisites.
- **BP37-AT-08 — Execution handoff:** BP37 makes work due; the owning domain validates and commits the action through BP35.
- **BP37-AT-09 — Deadlines and availability:** Deadlines, overdue status, staffing and resource availability derive only from simulation time.
- **BP37-AT-10 — Concurrency and idempotency:** Concurrent advances serialize or reject; retries and queue rebuilds do not duplicate events.
- **BP37-AT-11 — Chronology and correction:** Occurred, effective, observed, recorded and committed times remain distinct; historical correction is additive.
- **BP37-AT-12 — Persistence and evidence:** Clock watermark, schedule versions and event queue recover exactly; BP43 tests boundaries, pause, concurrency and replay.

## 24. BP38 — Records and databases (14)

- **BP38-AT-01 — Single ownership:** Every canonical entity has one declared domain owner and stable ID namespace.
- **BP38-AT-02 — Referential integrity:** Typed references resolve to correct owner records; invalid, orphaned and mismatched references are rejected or explicitly unresolved.
- **BP38-AT-03 — Schema contracts:** Field types, nullability, cardinality, units, enums and version compatibility are explicit.
- **BP38-AT-04 — Lifecycle constraints:** Domain-owned states and transitions are enforced at the data boundary, not only in interface code.
- **BP38-AT-05 — Population and business invariants:** BP03 identity/count and BP04 business minimum/canonical identity remain valid under concurrent operations.
- **BP38-AT-06 — Provenance and source integrity:** Original sources, derived summaries, interpretations and imported material remain distinct and traceable.
- **BP38-AT-07 — Versioning and correction:** Material changes record actor, authority, time, reason and prior version; corrections never silently overwrite.
- **BP38-AT-08 — Atomic transactions:** Related changes commit together or roll back; foreign keys, uniqueness and capacity invariants hold at commit.
- **BP38-AT-09 — Concurrency and idempotency:** Stale writes conflict safely; retries do not duplicate records or side effects.
- **BP38-AT-10 — Event and outbox consistency:** Committed domain state and emitted events agree; replay does not duplicate effects.
- **BP38-AT-11 — Search and read models:** Projections are rebuildable, trace to source versions and cannot write into owner records without an authorised command.
- **BP38-AT-12 — Security and privacy:** Data classification, least privilege, masking and access auditing apply across queries, exports and integrations.
- **BP38-AT-13 — Environment and migration control:** GitHub source, disposable test databases and production Neon are separated; migrations are ordered, measured and explicitly authorised before production application.
- **BP38-AT-14 — Integrity and evidence:** Reconciliation detects duplicate/orphaned/inconsistent records; BP43 provides reproducible schema, transaction, concurrency and recovery evidence.

## 25. BP39 — Persistence and recovery (12)

- **BP39-AT-01 — Approved recovery policy:** Backup scope, retention, RPO/RTO and owners are explicitly approved and versioned.
- **BP39-AT-02 — Complete backup coverage:** Authoritative records, source originals, event histories, schema/migration metadata and required configuration are included or explicitly excluded with reconstruction path.
- **BP39-AT-03 — Consistent checkpoints:** Checkpoints record source project/branch, schema, canonical simulation watermark, event sequence and integrity metadata.
- **BP39-AT-04 — Backup integrity and isolation:** Backup completion, checksums/provider integrity and access separation are verified before marking a copy usable.
- **BP39-AT-05 — Restore authorisation:** Restore identifies incident, selected checkpoint, target environment, authority and change record before mutation.
- **BP39-AT-06 — Isolated restore:** Recovery is performed on an isolated target; the only good live copy is not overwritten during validation.
- **BP39-AT-07 — Post-restore integrity:** Schema, migrations, IDs, references, counts, histories, permissions and hidden-truth boundaries are validated.
- **BP39-AT-08 — Event reconstruction:** Replay and projection rebuild preserve order, idempotency, provenance and committed side effects.
- **BP39-AT-09 — Domain continuity:** Restore preserves case, evidence, participant, custody, finance, time and governance invariants.
- **BP39-AT-10 — Recovery objectives:** Actual restore duration and recoverable point are measured against approved RTO/RPO.
- **BP39-AT-11 — Failure and rollback:** Failed restore leaves live service unchanged and records each step, error and corrective action.
- **BP39-AT-12 — Recovery evidence:** Scheduled restore drills and BP43 evidence demonstrate usable recovery, not merely existence of a backup file.

## 26. BP40 — Interface (10)

- **BP40-AT-01 — Text-first operation:** Every essential police and simulation workflow is operable through clear text commands and responses.
- **BP40-AT-02 — Role-aware presentation:** The interface presents only records and actions permitted to the current player role and context.
- **BP40-AT-03 — Clear state and next action:** Responses distinguish current state, accepted action, rejected action, missing information and available commands without making decisions for the player.
- **BP40-AT-04 — Stable references:** People, cases, incidents, units, records and locations use stable identifiers and unambiguous disambiguation.
- **BP40-AT-05 — Error handling:** Invalid commands explain the issue and safe correction without leaking restricted data or mutating state.
- **BP40-AT-06 — Confirmation for consequential actions:** Irreversible, high-impact or authority-sensitive commands show scope and require appropriate confirmation.
- **BP40-AT-07 — Search and summaries:** Results show source, status, time and uncertainty; summaries link to exact canonical records.
- **BP40-AT-08 — Pause and time:** Read-only inspection remains possible while paused; no UI polling or navigation advances simulation time.
- **BP40-AT-09 — Accessibility and usability:** Long records, keyboard use, pagination, readable error messages and low-bandwidth text interaction remain usable.
- **BP40-AT-10 — Security and evidence:** No hidden truth, private NPC knowledge or restricted records leak through autocomplete, errors, metadata, exports or visual aids; BP43 tests flows.

## 27. BP41 — Notifications and reporting (10)

- **BP41-AT-01 — Notification identity:** Every notification has stable ID, source event, recipient, purpose, priority and creation time.
- **BP41-AT-02 — Authorised recipients:** Recipient selection is validated against role, assignment, case relationship and BP42 permissions.
- **BP41-AT-03 — Preference and channel:** Channel, frequency, quiet periods and opt-outs respect owner-domain preferences and legal requirements.
- **BP41-AT-04 — Delivery lifecycle:** Queued, sent, delivered, failed, deferred, acknowledged and cancelled states are distinct and auditable.
- **BP41-AT-05 — Duplicate protection:** Retries, repeated source events and concurrent delivery cannot create duplicate material notifications.
- **BP41-AT-06 — Content minimisation:** Notification previews and summaries disclose only minimum authorised information and never expose hidden truth.
- **BP41-AT-07 — Report provenance:** Every report records scope, as-of time, filters, source versions, limitations and generating actor.
- **BP41-AT-08 — Reconciliation:** Aggregates reconcile to canonical records and label missing, stale, partial or estimated data.
- **BP41-AT-09 — Pause and persistence:** In-world delivery follows BP37 and does not progress while paused; queued state and delivery history recover correctly.
- **BP41-AT-10 — Evidence:** BP43 tests permissions, delivery failures, duplicates, reporting accuracy and recovery.

## 28. BP42 — Security and permissions (14)

- **BP42-AT-01 — Default deny:** Every protected operation requires an explicit permission; absence of a rule never grants access.
- **BP42-AT-02 — Actor and role context:** Decisions evaluate actor, active role, assignment, unit, case, purpose and current authority.
- **BP42-AT-03 — Action-level control:** Read, search, create, amend, approve, disclose, export, delete/retire and administer are separately controlled.
- **BP42-AT-04 — Record and field scope:** Permissions support record-, field-, case-, participant-, unit- and classification-level restrictions.
- **BP42-AT-05 — Purpose limitation:** Access is limited to declared operational purpose and relevant scope; curiosity or shared case membership is insufficient.
- **BP42-AT-06 — Separation of duties:** Request, approval, review and execution are separated where policy requires; self-approval conflicts are blocked.
- **BP42-AT-07 — Temporary and delegated authority:** Delegations have issuer, recipient, purpose, scope, start/end and revocation; expired authority is rejected.
- **BP42-AT-08 — NPC and player separation:** NPCs cannot inspect private player notes or other NPC restricted knowledge without an explicit in-world basis.
- **BP42-AT-09 — Hidden-truth firewall:** Hidden culprit truth is inaccessible to player-facing and ordinary NPC paths until the exact authorised reveal trigger.
- **BP42-AT-10 — Output enforcement:** Permissions apply consistently to commands, search, summaries, generated dialogue, notifications, reports, exports and error messages.
- **BP42-AT-11 — Sensitive data handling:** Confidential, medical, safeguarding, witness, intelligence, personnel and legal records receive appropriate masking and access limits.
- **BP42-AT-12 — Audit and review:** Grants, denials, overrides, emergency access and policy changes are attributable, tamper-evident and reviewable.
- **BP42-AT-13 — Integration enforcement:** Every relevant blueprint calls the authoritative BP42 decision interface; local bypasses and stale cached grants are rejected.
- **BP42-AT-14 — Adversarial evidence:** BP43 tests direct, indirect, cross-role, cross-case, export, concurrency, expiry and recovery access paths.

## 29. BP43 — Testing and quality assurance (12)

- **BP43-AT-01 — Traceability:** Every formal criterion maps to one or more executable tests and an owning blueprint.
- **BP43-AT-02 — Evidence integrity:** Results identify commit, workflow, test command, environment, timestamp, output and artefact/checksum where applicable.
- **BP43-AT-03 — Status accuracy:** Designed, implemented, test-passed, verified and production-persisted are reported separately.
- **BP43-AT-04 — Fast feedback:** Focused tests run independently and avoid unnecessary full rebuilds or repeated unchanged work.
- **BP43-AT-05 — Integration coverage:** Cross-blueprint contracts are tested at actual boundaries, not only through isolated mocks.
- **BP43-AT-06 — Database verification:** Disposable PostgreSQL tests exercise schema, transactions, constraints, concurrency and rollback without writing to production Neon.
- **BP43-AT-07 — Adversarial testing:** Hidden truth, access denial, NPC knowledge, duplicate events, invalid authority and conflicting sources are tested.
- **BP43-AT-08 — Scale testing:** Population, records, event queues, search and reporting are tested at agreed realistic opening and growth volumes.
- **BP43-AT-09 — Regression protection:** Existing passing tests remain; catalogue consolidation does not delete useful tests or weaken assertions.
- **BP43-AT-10 — Failure/recovery testing:** Interrupted transactions, retries, restore, checkpoint and data-integrity failures are exercised.
- **BP43-AT-11 — Reproducibility:** A result is not passed when the run is pending, cancelled, skipped, stale or cannot be tied to the tested commit.
- **BP43-AT-12 — Release gate:** Blueprint completion requires all mapped criteria passed or explicitly excepted through BP44 with residual risk recorded.

## 30. BP44 — Configuration and change control (12)

- **BP44-AT-01 — Canonical baseline:** Approved blueprint, schema, policy, catalogue and configuration versions are identifiable and immutable by reference.
- **BP44-AT-02 — Change request:** Every material change states reason, scope, owner, affected divisions, risks and expected outcome.
- **BP44-AT-03 — Impact analysis:** Dependencies, data compatibility, security, migration, recovery, player experience and existing passing behaviour are assessed.
- **BP44-AT-04 — Approval authority:** Changes are approved by the correct authority before implementation; no tool or test result silently approves policy.
- **BP44-AT-05 — Additive-first rule:** Existing working behaviour is preserved; replacement or removal requires explicit rationale and migration/rollback plan.
- **BP44-AT-06 — Version and history:** Changes retain prior content, author, approval, time, commit and reason; history is never rewritten to imply earlier completion.
- **BP44-AT-07 — Catalogue governance:** Each blueprint has no more than 40 formal criteria; subtests map to parent criteria and do not inflate the formal count.
- **BP44-AT-08 — Configuration validation:** Invalid, conflicting, unsupported or out-of-scope configuration is rejected before activation.
- **BP44-AT-09 — Environment controls:** GitHub main, disposable test environments and production Neon remain separate; production writes require explicit authorisation and measured upload size.
- **BP44-AT-10 — Release and rollback:** Release records exact commit, tests, migration state and rollback/recovery procedure; failed release does not overwrite last known-good state.
- **BP44-AT-11 — Completion integrity:** A blueprint cannot be marked complete solely because its catalogue was shortened; implementation and evidence remain mandatory.
- **BP44-AT-12 — Audit and reconciliation:** BP43 evidence, dashboard status and division register agree; discrepancies remain visible until corrected.

## 31. Mapping and retirement of oversized catalogues

- The old numbered criteria are **legacy source references**, not deleted requirements. Their substantive meaning is consolidated into the new parent criteria above.
- Existing tests remain available and should be mapped to one or more parent criteria. A single parent may have many regression subtests.
- Duplicate checks (for example, stable ID, actor/time/reason, append-only history, permission enforcement or pause handling repeated in many forms) are consolidated where they test the same invariant.
- Distinct high-risk outcomes remain separate: identity, legal authority, safety/safeguarding, evidence continuity, custody responsibility, financial integrity, hidden-truth isolation, access control, pause/time, persistence and recovery.
- No old criterion is silently treated as passed. The mapping register must identify: legacy ID/range, new parent ID, test file/workflow, evidence status and any genuine gap.
- Where an old criterion has no sensible parent, record it as an explicit exception for BP44 review; do not discard it merely to meet the cap.
- This document changes the formal acceptance count only. It does not approve outstanding policy decisions, certify implementation, authorise a Neon write or mark any blueprint complete.

## 32. Completion procedure

1. Commit this catalogue on `main` and update the BP01–BP44 dashboard/register to use these counts.
2. Generate a legacy-ID-to-parent mapping for each BP17–BP44 division using the existing source documents and tests.
3. Run a static check that every blueprint count is at most 40 and every new criterion ID is unique.
4. Run focused catalogue/traceability tests and the existing fast-feedback workflow.
5. Reconcile any missing mapping or evidence before changing blueprint completion status.
6. No production Neon migration, upload, seed or data write is part of catalogue reduction.


## 33. Initial legacy traceability crosswalks

The following blueprint-specific crosswalks have been created and structurally checked. Each maps every legacy formal criterion ID to the consolidated parent catalogue. These are mappings, not pass results.

- [BP17 — 125 VIC-AT IDs to 12 parent criteria](../implementation/BP17-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md)
- [BP18 — 125 SUS-AT IDs to 12 parent criteria](../implementation/BP18-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md)
- [BP19 — 140 INT-AT IDs to 12 parent criteria](../implementation/BP19-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md)

**Crosswalk status:** BP17 125/125 unique legacy IDs mapped; BP18 125/125 unique legacy IDs mapped; BP19 140/140 unique legacy IDs mapped. The existing focused test methods have also been mapped to parent criteria for these three divisions. Test execution and full criterion evidence reconciliation remain separate and are not certified by the crosswalks.

## 34. BP36–BP44 source-to-catalogue reconciliation

The source-first crosswalk for BP36–BP44 is recorded in [BP36–BP44 source-to-streamlined acceptance crosswalk](../implementation/BP36-44-source-to-streamlined-acceptance-crosswalk-2026-12-09.md). It maps all 105 formal criteria to their actual division source requirements and identifies existing implementation/test assets and explicit gaps. No criterion is marked passed by the crosswalk, and no division status is promoted. Test assets and bounded workflow evidence remain distinct from full division verification.
