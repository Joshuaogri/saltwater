> **Active BP-07 division specification — restored under SW-CANON-003 on 2026-12-01.** This original division remains independently active within BP01–BP44. The BP01–BP15 consolidation is historical only; any evidence produced under it must be mapped to this division's original requirements and acceptance catalogue and cannot replace them.

> **Binding population policy — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. Every valid living person, including police personnel, is counted once in BP-03's canonical ledger. Resource capacity remains domain-specific and advisory; it cannot impose a citywide population limit.


# BP-07 — Career System

**Project:** Saltwater, fictional sovereign city-state; one city and one jurisdiction  
**Blueprint division:** BP-07 of the fixed 44-division structure  
**Specification:** DESIGNED_DRAFT | **Implementation:** PARTIAL | **Test:** PARTIAL | **Verification:** PARTIAL

## 1. Purpose and authority

Define the complete police-career lifecycle: entry, recruit status, probation, confirmation, substantive service, rank progression, promotion, lateral movement, specialist and command pathways, acting appointments, secondment, performance evidence, service calculation, retirement, separation, re-entry and post-service history.

BP-07 governs how a person's police career develops. It does not own identity/personnel master data (BP-06), institutional rank and position catalogues (BP-05), postings/deployment (BP-08), training delivery (BP-32), HR transactions (BP-33), discipline adjudication (BP-31), finance/payroll (BP-34), time (BP-37), persistence (BP-38/BP-39), or access policy (BP-42). It references authoritative records and consumes their verified outcomes; it must not create competing copies.

The player may begin as a recruit. Player and NPC careers use the same rules. Career advancement is earned, evidenced and constrained by authorised appointments and the simulation's actual elapsed time.

## 2. Scope, boundaries and governing invariants

### In scope
- Career episodes linked to a single BP-06 personnel identity.
- Entry route, application/appointment references, commencement and probation.
- Career state, substantive rank and position history, grade reference and acting/secondment history.
- Eligibility assessments, promotion cases, decisions, appeals/reviews and effective transitions.
- Lateral and specialist pathways, command appointments, acting duties and return.
- Performance evidence and its permitted use.
- Credited service, service breaks, retirement forecast and mandatory retirement.
- Resignation, dismissal, death in service, reinstatement, re-entry and retained history.
- Player career status/actions and NPC career simulation.

### Invariants
1. Each career episode references exactly one persistent personnel identity. A genuine re-entry after separation is recorded as a new episode or formally approved reactivation; it never creates a duplicate person.
2. Rank, position, grade, authority, legal powers, clearance, qualification, appointment, assignment and deployment are separate dimensions. None implies another without an explicit rule.
3. A promotion requires an authorised decision and effective date. Eligibility is not entitlement; vacancy is not promotion; selection is not effective appointment until approved.
4. Acting appointment does not silently change substantive rank. Its delegated authority, scope and expiry are explicit.
5. Career history is append-preserving. Corrections supersede or amend with provenance; they do not erase historical decisions.
6. The same rules apply to player and NPC personnel. Differences arise only from evidence, choices, eligibility, vacancies and policy.
7. No progression is inferred from narrative, wall-clock time, elapsed real-world time or an unverified generated event.
8. No simulation time advances while the player is absent. Probation, acting terms, service duration and career schedules freeze with the simulation clock.
9. Career termination never deletes the person or career history.
10. Police personnel count once inside the uncapped living-person ledger; career entry cannot bypass identity validation or double-count a person.
11. Policy versions and effective dates are retained. A later rule change does not silently rewrite an earlier decision.
12. Career records cannot leak protected case facts or hidden offender identity. In applicable investigations, the exact user command bingo remains the only authorised reveal trigger.
13. The fixed BP-01–BP-44 structure cannot be changed without explicit user approval.

### Ownership boundaries

| Domain | Owner | BP-07 contract |
|---|---|---|
| Person/service identity | BP-06 | Foreign reference; no duplicate identity |
| Rank, position, grade, establishment, command post | BP-05 | Consume controlled catalogues |
| Posting, unit membership, deployment | BP-08 | Emit/consume career-relevant change events |
| Duty rosters and calendar | BP-10/BP-37 | Supply availability and temporal constraints |
| Training and qualification award/expiry | BP-32 | Consume verified outcomes |
| Discipline and final findings | BP-31 | Consume final authorised outcomes, never allegations as findings |
| Recruitment, leave, employment and separation administration | BP-33 | Consume authoritative HR transactions |
| Payroll, grade cost and benefits | BP-34 | Emit approved career-change events; no ledger ownership |
| Simulation clock and pause | BP-37 | Read-only time authority |
| NPC causality | BP-35 | Career triggers only while simulation time advances |
| Persistence and recovery | BP-38/BP-39 | Canonical durable events and rebuildable projections |
| Access and confidentiality | BP-42 | Enforce role/player visibility |
| Testing | BP-43 | Reproducible career and lifecycle tests |

## 3. Core records and fields

All identifiers are stable, opaque, non-semantic and never recycled. All effective dates use BP-37's canonical simulation-time representation.

### 3.1 Career episode

Player and NPC career episodes use the same BP07 career, rank, post and event records. A player episode links to its player profile; an NPC episode leaves `player_id` null and remains anchored to the canonical BP06 `personnel_id`. NPC episode numbering and active-episode uniqueness are enforced against personnel identity, not a fabricated player profile. Proposal `db/proposals/0044_bp07_npc_career_episodes.sql` implements this shared model without creating personnel, careers or appointments by itself.
Required fields:
- career_id, personnel_id, career_sequence;
- entry_route_id and optional recruitment/application reference;
- service_start_at and appointment_start_at (distinct where policy requires);
- current career/service state;
- substantive_rank_id, substantive_position_id and grade_id (references to BP-05; nullable where not yet appointed);
- probation state, start/end and review references;
- service-credit calculation reference and derived credited duration;
- projected retirement due date (derived, not independently authoritative);
- governing policy version, record version, created/recorded timestamps and source event.

One personnel identity may have only one current active career episode unless an explicitly authorised service arrangement defines otherwise. Historical episodes remain linked.

### 3.2 Career event
Every material transition is an immutable, attributable event with:
- event ID, career ID, event type, effective simulation timestamp and recorded timestamp;
- source system, actor/authority, reason code and decision reference;
- prior/resulting state references;
- policy version, evidence references and visibility classification;
- idempotency key and schema version;
- correction/supersedes reference where applicable.

Event types include application outcome, appointment, recruit commencement, probation review/extension/confirmation, posting, transfer, promotion nomination/assessment/approval/effect, acting appointment/extension/end, secondment/return, qualification dependency change, performance review, service-credit award/adjustment, suspension/reinstatement, retirement notice/effect, resignation, dismissal, death-in-service and re-entry.

### 3.3 Eligibility assessment and promotion case
An eligibility assessment stores candidate, target rank/post/pathway, criteria version, criterion-by-criterion result, evidence references, exclusions, reviewer, timestamp and reproducible decision status.

A promotion case stores authorised vacancy/post reference, target rank, eligible pool or nomination basis, published criteria, candidate evidence, assessment stages, panel/recommending decision, approval authority, effective date, notification, appeal/review and final outcome. Confidential deliberations are separately access-controlled.

### 3.4 Acting appointment, secondment and performance
A temporary appointment records substantive rank/position, temporary post, acting authority, delegated powers, scope, start/end, extensions, handover and return condition. A secondment records home/host organisation, supervision, retained/suspended police powers and access, term and return instruction.

Performance evidence references verified supervision, training, operational outcomes, commendations and final conduct outcomes. Every item records source, verification state, relevance period, permitted decision use and correction route. Allegations, untested intelligence, popularity, protected characteristics and unverified narrative are not performance facts.

## 4. Entry, recruit pathway and probation

### 4.1 Entry routes
Support configured entry routes such as recruit intake, experienced-officer entry, specialist appointment, re-entry and other explicitly approved pathways. BP-33 owns recruitment and appointment administration; BP-05 owns establishment and authorised posts.

### 4.2 Recruit start
The player may elect to start as a recruit. The system creates or references a BP-06 personnel identity and creates a linked recruit career episode. Recruit status does not grant independent police powers, operational command, unrestricted system access or a substantive constable rank unless a specific BP-05 rule expressly defines a limited authority. The recruit pathway includes required training, supervision, assessment, restrictions and progression gates.

### 4.3 Preconditions
Career commencement requires valid personnel identity, accepted recruitment/appointment outcome, authorised recruit establishment or post, population registration, effective start date, applicable policy and initial supervision/access arrangements. Missing dependencies block only the transition that needs them; no successful appointment is fabricated.

### 4.4 Probation
Probation has a governed start, expected end, review milestones, evidence, authorised reviewer and decision. Elapsed duration alone never confirms probation. Outcomes include confirmation, extension, remedial pathway, resignation or termination. An extension records reason, authority, duration and next review. Probation duration advances only with BP-37 simulation time.

## 5. Progression and promotion

### 5.1 Principles
Progression uses published criteria, verified competence, relevant service, conduct outcomes, performance evidence, required training/qualifications, vacancies/establishment, selection and approval. Time served alone never guarantees promotion.

BP-05 owns the rank ladder, titles, rank definitions, position and authority catalogues. BP-07 owns each employee's transition. Exact rank titles, minimum time-in-rank, service thresholds, examination formats, panel composition and promotion quotas remain open policy decisions; this draft does not invent them.

### 5.2 Eligibility checks
At the policy-defined assessment point, validate:
- source and target rank are valid and progression-compatible;
- required authorised post/vacancy exists;
- minimum service/time-in-rank is met;
- mandatory training and qualifications are current;
- required experience and competency evidence exists;
- active restrictions and final disciplinary outcomes are handled under policy;
- selection and approval authorities are valid and not conflicted;
- effective date is not earlier than approval unless a documented authorised correction permits it.

An eligibility result is a dated snapshot, not a permanent employee attribute. Reassess when a relevant qualification, restriction, policy or vacancy changes.

### 5.3 Promotion workflow
A configurable workflow comprises: authorised vacancy; published opportunity/nominations; eligibility assessment; application/nomination; evidence validation; required examination/interview/practical assessment; panel recommendation; competent-authority decision; appeal/review where provided; effective appointment; dependent-system updates; and notification. No stage is skipped unless a versioned exception policy permits it and the decision records that basis.

Possible outcomes include selected, not selected, deferred, ineligible, withdrawn, vacancy cancelled, returned for further evidence and appeal upheld/denied. Reasons are recorded at the permitted confidentiality level. Passing an assessment does not guarantee selection.

### 5.4 Lateral, specialist and command pathways
A lateral move may change unit, function, position or specialism without changing rank. Specialist entry may require prerequisites, assessment, training and a valid post. A qualification alone does not assign a specialist role or grant authority.

Command progression requires the rank, appointment, competency, leadership and post prerequisites defined by BP-05 and policy. Police Chief appointment and tenure are subject to section 9. Substantive rank remains distinct from appointment to the Chief position.

### 5.5 Player agency
The player may apply, decline, withdraw or accept a permitted opportunity. A declined promotion is recorded without automatically treating the choice as misconduct. The system must not force a player career decision where the player has a legitimate choice. Mandatory retirement and other binding rules remain binding.

## 6. Acting appointments, temporary duties and secondment

- Acting appointments require an authorised appointing authority, explicit scope, delegated authority, start and end.
- Substantive rank and position remain separately recorded.
- Acting title does not confer every power, clearance, qualification or access right associated with the post.
- Expiry, revocation, replacement and extension are explicit events. No silent extension.
- Each extension requires fresh authority and cannot bypass tenure or appointment limits.
- Temporary duty assignment is not automatically a promotion.
- Secondment preserves the home personnel identity and career record; records host, supervision, term, powers/access retained or suspended, and return conditions.
- Return restores the approved substantive status, not a guessed value.
- Concurrent assignments are allowed only where policy explicitly deems them compatible and authorised.

## 7. Performance and conduct evidence

Distinguish raw activity from verified performance; commendation from competence; allegation from substantiated finding; investigation from final adjudication; training attendance from qualification; temporary restriction from permanent disqualification; and supervisor opinion from formal decision.

Pending allegations are not findings. Any temporary promotion hold or risk restriction requires a separate authorised, proportionate, reviewable and time-bounded decision where policy provides. Final findings affect eligibility only as the governing policy permits. Reversed/expunged findings trigger reassessment of affected career decisions where required. The original event and subsequent correction remain auditable.

## 8. Service calculation and retirement

### 8.1 Ordinary mandatory retirement
Mandatory retirement is after **35 years of police service**, not age 35. Calculate from the authoritative service commencement date plus/minus explicitly approved service-credit and excluded-interval events. The treatment of unpaid leave, suspension, prior service, career breaks, re-entry, part-time service and secondment is an open policy decision; the engine must not invent treatment.

The system produces a reproducible forecast and configurable advance notice. A notice is not itself a status change. At the mandatory retirement effective instant, **every police officer retires**, including the Police Chief, regardless of rank, appointment, acting status, command responsibility or succession circumstances. No Chief tenure or appointment creates an exception, extension or suspension of the 35-year service limit. The event retains calculation inputs and policy version.

### 8.2 No Police Chief retirement exception

The Police Chief is subject to exactly the same compulsory retirement rule as every other police officer. A formal or acting Chief appointment does not extend service, pause the service calculation, reset the service commencement date or permit a further term after completion of 35 years. The Chief selection and succession process must identify a replacement before the incumbent's retirement where operationally possible; succession planning cannot delay the retirement event.

### 8.3 Calculation integrity
Expose a reproducible calculation: service commencement, approved credits, excluded intervals, adjustments, governing policy version and result. No manual override without authorised adjustment event, reason and provenance. The same events and policy version must produce the same result.

### 8.4 Prior-service and interruption credit policy (SW-POL-001)

The default rule is **no automatic prior-service or interruption credit**.

- Prior police service may be credited only when the exact period is independently verified from an authoritative former-employer/personnel record and formally approved by a competent, separately authorised adjudicator under an identified policy version.
- Evidence must establish identity, sworn-police status, employing authority, exact commencement/end dates, any required full-time-equivalent basis, and any already credited or overlapping service. Applicant/NPC assertion, former rank, service number or narrative alone is insufficient.
- The verifier must be separate from the applicant/NPC and the person supplying the evidence. The decision records verifier, adjudicator/authority, evidence reference, policy/version, exact interval, credited service ticks, reason and effective date.
- Unverified, disputed, incomplete or conflicting periods remain unresolved and contribute **zero** credited service until resolved.
- A career break, service gap, unpaid/non-service interval, suspension or other interruption receives **zero automatic credit**. Periods before and after a break may be assessed separately; the break itself is excluded. A different treatment for a legally continuous-service interval requires its own explicit, approved policy rule.
- The same service tick/day cannot be credited twice across employers or career episodes. Overlapping claims are rejected or held for reconciliation.
- Corrections append a linked reversal/replacement decision with provenance; original decisions are never overwritten.
- If an unresolved/conflicting/unauthorised decision could change the retirement boundary, the service-year projection holds at the last defensible result rather than guessing.

The 35-year mandatory-retirement threshold is unchanged. This policy defines what may enter the calculation; it does not permit discretionary extension.

## 9. Separation, re-entry and post-service

Retirement, resignation, dismissal, death in service and other configured separation require an authoritative BP-06/BP-33 outcome and effective date. Separation closes active appointment and future duty eligibility; triggers access revocation and return of resources through owning systems; emits finance/records workflows; and preserves person, career, historical assignments and relevant records.

Re-entry requires a defined route and approval. Prior service is not automatically credited; a service-credit decision is explicit. Dismissal cannot be silently bypassed. An erroneous separation is corrected through an attributable reinstatement/correction event, not deletion of history. Civilian post-service work does not reactivate police powers or count as police service without a new formal appointment.

## 10. State model and transition protocol

Suggested state dimensions include career episode (pending start/active/closed), service standing (recruit/probationary/confirmed/separated/retired/deceased), duty status (available/leave/suspended/restricted), appointment status (substantive/acting/seconded) and review status. These are orthogonal dimensions where necessary; do not force incompatible combinations into one simplistic status field. Controlled vocabularies must reconcile with BP-06 and BP-33.

Every transition:
1. validates identity, current record version and source state;
2. validates permitted transition and effective time;
3. validates authority, reason, evidence and dependency references;
4. checks appointment compatibility, establishment and population constraints;
5. writes an immutable event with idempotency key;
6. updates/derives the current projection transactionally;
7. emits versioned events to dependent systems;
8. records notification and audit outcomes.

Failure leaves no partial transition. Replayed or duplicate delivery cannot duplicate a promotion, service credit or separation. Out-of-order events are held/reconciled against authoritative source versions; the system never guesses.

## 11. Inputs, outputs and event contracts

### Inputs
BP-06 personnel identity/status; BP-05 rank/position/grade/command/establishment catalogues; BP-08 posting outcomes; BP-31 final conduct outcomes/restrictions; BP-32 training and qualification awards/expiry/revocation; BP-33 recruitment, appointment, leave and separation; BP-34 authorised grade/finance consequences; BP-35 NPC triggers; BP-37 clock/calendar/pause; BP-42 permissions and visibility.

### Outputs
Current career projection and event history; rank/position/acting/secondment history for authorised consumers; eligibility snapshots and promotion decisions; probation/retirement forecasts; effective career-change events; player-facing status and available actions; audit evidence and deterministic service calculations.

Every event is uniquely identified, schema-versioned, attributable, timestamped in simulation time and idempotent. Consumers tolerate delayed/replayed delivery. Payloads contain only the minimum necessary data; protected panel deliberations and personnel evidence stay with their authoritative owner.

## 12. Permissions and information boundaries

BP-42 governs access. The player may see their own career status, completed decisions and available actions subject to simulation rules. Supervisors see information required for supervision; panels see authorised candidate materials; HR/command receive defined views. Confidential deliberations, restricted personnel details, protected third-party information and security-sensitive appointments are not exposed by default.

NPC career decisions may be simulated without disclosing private motives. Players receive observable outcomes and authorised reasons, not hidden internal reasoning. Read access does not imply authority to change records.

## 13. Exceptions and edge cases

1. Employee reaches 35 service years while promotion is pending: retirement calculation remains effective; pending promotion does not suspend it.
2. Formal Chief appointment occurs immediately before threshold: eligibility depends on verified effective timestamp and service calculation.
3. Acting Chief reaches threshold: no exception under acting status alone.
4. Chief seeks a third term: reject.
5. Chief first term is informally extended: invalid; one formal renewal only, ten-year ceiling.
6. Chief leaves early: record end/succession; no silent carry-over of remaining term.
7. Candidate passes assessment but vacancy is withdrawn: no promotion.
8. Eligible candidate is not selected: retain reasoned outcome; eligibility is not entitlement.
9. Approval arrives after proposed effective date: no backdating absent authorised correction.
10. Rank changes without position: validate BP-05 compatibility; preserve independent histories.
11. Position changes without rank: transfer/appointment, not promotion.
12. Acting appointment expires during player absence: simulation time has not advanced; no offline expiry.
13. Qualification expires during promotion: reassess at policy checkpoint.
14. Qualification later revoked: reassess affected eligibility/appointment under policy; preserve original decision.
15. Allegation pending: not a proven finding.
16. Finding overturned: reassess affected decisions; retain audit history.
17. Suspension then reinstatement: retain interval and explicit service-credit treatment.
18. Resignation followed by re-entry: approved new episode; no silent service credit.
19. Death while on leave/secondment: close career on authoritative event; retain last valid state.
20. Duplicate promotion/service-credit event: apply once.
21. HR and career events arrive out of order: reconcile source version; no guessed state.
22. Personnel duplicate identities are merged: remap references through canonical identity process with audit.
23. Concurrent assignments: permit only when explicitly compatible.
24. NPC progression trigger occurs while game paused: no progression/time advancement.
25. Policy changes during an open promotion: apply explicit transition rule; retain both policy versions.
26. Population already exceeds 10,000: valid recruit admission still proceeds through BP-03 identity, lifecycle and BP-33 appointment rules; no population threshold blocks entry.
27. Rank/position catalogue retired: preserve historical references; future use requires active or grandfathered rule.
28. Candidate appeals: preserve original decision and pause only affected transition where policy says.
29. Service start corrected: recalculate projections, preserve original and correction provenance, notify affected authorities.
30. Retirement projection conflicts with event history: rebuild from authoritative events and policy.
31. Specialist qualification without specialist post: no specialist appointment by qualification alone.
32. Acting authority conflicts with clearance: no automatic clearance elevation; apply stricter boundary.
33. Player declines promotion: record choice, no automatic misconduct.
34. Player exits recruit path: record actual permitted choice and consequences; do not fabricate completion.
35. Approval authority vacant/conflicted: use authorised alternate from BP-05; no self-approval.
36. Transition attempted while clock paused: administrative correction may be recorded only as a non-time-advancing action if permitted.
37. Retired person takes civilian contract: no police powers/service absent formal reappointment.
38. Occupied position abolished: preserve incumbent/history; route transition through BP-05/BP-08/BP-33.

## 14. Cross-system effects

- BP-03 counts all police employees once in the uncapped living-person ledger.
- BP-05 supplies rank/position/authority definitions and Chief appointment structure.
- BP-06 supplies personnel identity and master employment record.
- BP-08 executes posting/deployment consequences; BP-07 does not dispatch.
- BP-10/BP-37 use career availability and temporal constraints for rosters.
- BP-31 supplies final conduct outcomes, not unproven allegations.
- BP-32 supplies verified training/qualification outcomes.
- BP-33 owns recruitment, leave, appointment and separation administration.
- BP-34 receives approved grade/appointment changes; BP-07 does not post money.
- BP-35 simulates NPC career actions only while time advances.
- BP-38/BP-39 persist and reconstruct events/projections.
- BP-42 filters confidential records.
- BP-43 tests calculations, state transitions and replay deterministically.

## 15. Acceptance tests and evidence

Each test must retain fixture IDs, policy version, input events, expected and actual result, and pass/fail evidence. Use fictional records only.

| ID | Scenario | Acceptance result |
|---|---|---|
| CAREER-001 | Start recruit from valid BP-06 identity | One linked recruit episode; no duplicate person |
| CAREER-002 | Start without personnel identity | Reject; no partial record |
| CAREER-003 | Appointment without authorised establishment | Block |
| CAREER-004 | Recruit access/powers | Recruit restrictions enforced |
| CAREER-005 | Probation while simulation paused | No elapsed duration added |
| CAREER-006 | Complete probation with required reviews | Valid confirmation event |
| CAREER-007 | Probation duration passes without assessment | No automatic confirmation |
| CAREER-008 | Promotion requires vacancy but none exists | Reject |
| CAREER-009 | Eligibility without selection | No promotion |
| CAREER-010 | Approved promotion has future effective date | Rank changes only at effective time |
| CAREER-011 | Lateral transfer | Position/assignment changes; rank does not |
| CAREER-012 | Acting appointment begins | Acting scope recorded; substantive rank unchanged |
| CAREER-013 | Acting appointment expires | Acting authority ends; approved substantive state restored |
| CAREER-014 | Acting extension lacks approval | Reject |
| CAREER-015 | Mandatory qualification missing/expired | Ineligible or held per policy |
| CAREER-016 | Pending allegation | Not treated as finding |
| CAREER-017 | Final finding affects eligibility | Only policy-defined effect applied |
| CAREER-018 | Finding overturned | Reassessment; history retained |
| CAREER-019 | Service reaches 35 years | Retirement based on service, not age |
| CAREER-020 | Age 35, service below 35 years | No age-only retirement |
| CAREER-021 | Formal Chief appointment before 35 service years | Exception eligibility recorded |
| CAREER-022 | Acting Chief only | No exception eligibility |
| CAREER-023 | Chief completes five-year term and valid renewal | One renewal; maximum ten years |
| CAREER-024 | Chief attempts third term | Reject |
| CAREER-025 | Chief tenure ends before 35 service years | Leaves Chief post; ordinary service continues; no third term |
| CAREER-026 | Chief tenure ends after 35 service years | Mandatory retirement applies |
| CAREER-027 | Approved service calculation correction | Recalculate with provenance |
| CAREER-028 | Duplicate service-credit event | Apply once |
| CAREER-029 | Resignation | Close active appointment; retain history |
| CAREER-030 | Re-entry after separation | Approved episode; no automatic prior-service credit |
| CAREER-031 | Death in service | Close career; retain person and history |
| CAREER-032 | Player declines promotion | Choice recorded; no fabricated promotion |
| CAREER-033 | NPC career trigger while game paused | No progression |
| CAREER-034 | Policy changes during open promotion | Explicit version transition; prior basis retained |
| CAREER-035 | Recruitment above the former 10,000 threshold | Admit when valid; reconcile canonical identity and population ledger |
| CAREER-036 | Rank differs from position | Independent values/history preserved |
| CAREER-037 | Acting title conflicts with clearance | No clearance escalation |
| CAREER-038 | Rebuild projection from events | Deterministic same result |
| CAREER-039 | Unauthorised panel-record access | Denied and audited |
| CAREER-040 | Out-of-order career event | No corrupt transition; reconciliation required |
| CAREER-041 | Specialist move without promotion | Assignment changes; rank unchanged |
| CAREER-042 | Occupied position abolished | Preserve history; controlled transition |
| CAREER-043 | Break and re-entry | Service follows explicit approved credit policy |
| CAREER-044 | Player views own career | Only authorised personal data exposed |

Proposal `db/proposals/0047_bp07_sequential_post_occupancy.sql` makes authorised-post occupancy effective-tick aware. It permits a new career post appointment only where the post is available at the appointment's effective tick and the appointment interval does not overlap any existing occupant. A predecessor may end before its successor begins; the vacancy and successor-fill events are retained, and current occupancy is resolved from the appointment timeline rather than treating `authorised_post.post_status` as a timeless vacancy flag. This is required for substantive organisational command handovers in BP-05 and preserves the distinction between current status and future-effective appointments.

## 16. Non-functional and operational requirements

- Determinism: identical event history and policy version produce identical projections/calculations.
- Auditability: every material decision has authority, effective time, evidence and policy version.
- Idempotency: retries/replays cannot duplicate transitions.
- Temporal integrity: all durations use simulation time; no wall-clock advancement.
- Historical integrity: corrections supersede, never erase.
- Privacy: confidential panel, disciplinary and restricted personnel information is permission-filtered.
- Storage efficiency: store canonical facts once; reference personnel, rank, position, qualification, roster and HR records. Projections are rebuildable. Compress representation, never semantic meaning.
- NPC consistency: same rules and event contracts as player.
- Explainability: provide permitted decision reasons without disclosing protected deliberations or hidden facts.
- Recovery: rebuild current projections from durable career events and authoritative references.

## 17. Source traceability

Primary source divisions: S24 police personnel and career simulation; S23 police governance/structure (BP-05-owned rank framework); S25 staffing/deployment (BP-08/BP-10 interface); S26 command/internal governance; S08 employment/professional life (BP-33 HR ownership); S41 time/calendar (BP-37); S42 causality (BP-35); S43 AI/narrative/player agency; S46 database/persistence (BP-38/BP-39); S48 permissions (BP-42); S50 testing (BP-43); S52 canon/versioning (BP-44). Detailed requirement and test IDs remain in SALTWATER-52-TO-44-CROSSWALK.md and must be semantically reconciled before approval.

## 18. Open decisions

1. Exact rank ladder, titles and grade structure (BP-05/user canon).
2. Minimum service and time-in-rank per promotion.
3. Recruit training duration, probation duration, review intervals and assessment standards (BP-32/BP-33).
4. Promotion examinations, panel composition, scoring, tie-break and appeal windows.
5. **Resolved — promotion and post appointment are separate.** Promotion to a higher substantive rank does not, by itself, require a vacant post. A vacant authorised post is required only when the promotion decision also includes appointment to a post whose establishment rules require a vacancy. Rank eligibility/approval and post occupancy must be validated and recorded as separate decisions; one does not imply the other.
6. Exact entry routes and experienced-officer/re-entry rules.
7. Service-credit treatment for prior service, breaks, suspension, unpaid leave, part-time service and secondment.
8. Retirement notice lead times and benefits administration (BP-34).
9. Whether early departure changes a Chief term's cumulative tenure; the five-year term, one renewal and ten-year maximum are fixed.
10. Chief appointment authority, succession and post-Chief placement (BP-05).
11. Appeal effects and whether specific transitions are paused.
12. Permitted performance evidence and weighting; prohibited inputs remain excluded.
13. Acting appointment maximum duration and concurrent-role compatibility.
14. Final state dimensions/vocabularies reconciled with BP-06/BP-33.
15. Medical separation, reinstatement and death-in-service subtypes.

These decisions do not erase the specified invariants. Resolve them before implementing affected policy paths; do not silently invent values.

## 19. Completion criteria

BP-07 may become DESIGNED only after semantic reconciliation of every mapped source requirement/test, resolution or explicit acceptance of canonical open decisions, contract reconciliation with BP-05/BP-06/BP-08/BP-31/BP-32/BP-33/BP-34/BP-35/BP-37/BP-38/BP-39/BP-42, and user review/approval.

Implementation, testing and verification remain separate states. This document authorises no database schema change, migration, seed, import or Neon write.

## 20. Current implementation and evidence snapshot — 2026-12-04

BP-07 is not a greenfield division. Preserve and reuse the following existing source and disposable-test evidence:

- Opening cohort: 500 established NPC career episodes were opened from existing BP06 personnel identities without creating ranks, posts or unit memberships. Disposable workflow [46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055), steps 12–13, passed.
- Career entry/progression integration: the existing NPC recruit-to-probationary-to-established pathway, exact replay, initial Constable rank, authorised-post appointment and career history passed in disposable workflow [47405336649](https://github.com/Joshuaogri/saltwater/actions/runs/47405336649), steps 16–19. The stage writer is currently implemented in the BP06 integration proposal; do not create a second personnel/service ledger in BP07.
- Rank/post history: immutable career rank and post history is defined by proposal 0025; effective rank interval closure and rank/post eligibility guards are supplied by proposals 0088 and 0090. These primitives do not prove the complete promotion decision workflow.
- NPC post lifecycle: controlled appointment, vacancy and inter-unit transfer use proposals 0089, 0091 and 0092. Transfer acceptance [46621229550](https://github.com/Joshuaogri/saltwater/actions/runs/46621229550) verifies exact replay, rank continuity, source vacancy, successor occupancy and BP08 membership handover.
- Retirement/service: proposal 0053 coordinates BP06 service retirement with BP07 career closure at the exact 35-year anniversary; proposal 0054 records append-only service-credit decisions. The positive-path disposable acceptance [46269484012](https://github.com/Joshuaogri/saltwater/actions/runs/46269484012) covers ordinary officer and Police Chief retirement, Chief renewal handover, service-credit replay/conflict/reversal and exact-boundary behaviour.
- Unit/deployment readiness is owned by BP08 and downstream operational divisions. Existing BP07 post-transfer/readiness evidence is an interface proof, not authority to duplicate unit membership or deployment ledgers.

The criterion-to-evidence scenario reconciliation is maintained in `docs/implementation/BP07-CAREER-001-044-traceability-2026-12-04.md`. Its scenario counts are not a completion percentage: the 44 numbered acceptance scenarios are not asserted to be 44 independently enumerated acceptance criteria.

**Next implementation focus:** CAREER-008–010 and CAREER-034, the promotion case and decision lifecycle, after the open policy choices in section 18 are resolved. Do not invent promotion scoring, panel composition, minimum service or quotas. Acting-rank scenarios CAREER-012–014 now have a tested NPC implementation; acting-post and player-controlled acting appointments remain open.


## 21. Acting-rank implementation evidence — 2026-12-04

CAREER-012–014 now have a tested NPC acting-rank slice. Proposal `0117_bp07_controlled_npc_acting_rank_appointment.sql` reuses the immutable BP07 rank-assignment and career-event ledgers. Each acting interval has a finite end tick, decision/authority provenance, explicit scope and delegated-authority reference. The substantive rank remains independently queryable; acting status drops from the current projection at the end tick; an explicit `acting_ended` event is appended by the expiry writer. A consecutive extension reusing the prior authority or decision reference is rejected.

Disposable PostgreSQL acceptance passed in workflow [47416358107](https://github.com/Joshuaogri/saltwater/actions/runs/47416358107).

This does not yet implement acting-post occupancy, player-controlled acting appointments, delegated-power enforcement in BP42, or automatic scheduler invocation of expiry. The reference recorded in the career event is not itself a grant of operational authority or clearance.


## 22. Promotion dependency reconciliation — 2026-12-04

The promotion workflow is not ready for a full decision writer. The institutional rank catalogue, rank order, position definitions, authorised posts and authority framework are BP-05-owned and already defined; BP-07 consumes these and does not create a duplicate rank ladder. BP-06 remains the authoritative personnel/service source. BP-32 remains the authoritative training/qualification source and supplies verified outcomes without deciding promotion.

Existing BP-07 proposals 0047 and 0090 provide effective-tick post occupancy, sequential vacancy, immutable substantive-rank closure and current-rank projection. The rank-transition acceptance proves a future-effective rank boundary using a disposable fixture, not an approved promotion workflow. The BP06 qualification acceptance proves verified qualification evidence gates a controlled operational post appointment, not a career promotion assessment.

The following promotion policy decisions remain open and must not be guessed: minimum service/time-in-rank; examination/practical formats; full Board composition/quorum; the mandatory qualification matrix and competency thresholds (BP-32); and permitted performance evidence/weighting. Numeric scoring and ad hoc tie-breaks are not authorised: where candidates remain indistinguishable under published criteria, the decision is deferred unless a prospective, explicitly approved tie-resolution rule exists. Review filing and determination windows are defined by BP30 §BP07 promotion review service. The vacancy relationship is resolved in section 23: promotion alone does not require a vacant post; a separately governed post appointment may.

Accordingly, CAREER-008 is partial (post vacancy primitives exist, promotion vacancy policy is unresolved); CAREER-009 is not evidenced (no versioned eligibility snapshot/no-side-effect workflow); CAREER-010 is partial (effective rank boundary exists, no approved promotion writer); CAREER-034 is not evidenced (no versioned policy-change workflow). Do not create promotion scoring, quotas, eligibility thresholds or panel rules until their owning policy is resolved.


## 23. Promotion versus post vacancy — user-approved policy — 2026-12-04

**Decision:** Promotion to a higher substantive rank is a career-rank decision and does not, by itself, require a vacant authorised post. A vacancy is required only where the same transaction also appoints the officer to a post for which BP-05's establishment rules require an available authorised post.

**Required separation:**

1. BP-07 assesses and records promotion eligibility, selection and competent-authority approval against the applicable career policy and rank catalogue.
2. BP-05 remains authoritative for authorised posts, establishment and vacancy rules. BP-07 must not infer a post appointment from a rank promotion.
3. If a promotion includes a post appointment, the post leg must independently pass BP-05 vacancy/establishment validation and BP-08 posting/membership interfaces. Failure of the post leg must not silently invalidate or fabricate the rank decision; the authorised decision must state whether the two legs are conditional or independently effective.
4. A promotion without a post change preserves the officer's existing post only if that post remains valid for the new rank under BP-05 rank/position compatibility rules. If it does not, a separate valid reassignment is required; no incompatible appointment may be retained by assumption.
5. Existing rank/post history, vacancy, rank-position guards and immutable effective-tick rank transition primitives are reused. No duplicate rank, position, post or vacancy ledger is created.

**Acceptance interpretation:** CAREER-008 must prove that lack of a vacant post does not block a rank-only promotion, while a bundled post appointment is blocked when its required authorised vacancy is absent. This policy decision does not itself verify the workflow; CAREER-008 remains partial until both paths are tested.

**No other promotion policy is decided here.** Minimum service/time-in-rank, examinations/practicals, panel composition, scoring/tie-break, appeal/review effects, qualification thresholds and performance evidence remain governed by their owning policies and must not be invented.


## 24. Policy-neutral eligibility snapshot contract — 2026-12-04

CAREER-009 is the next implementation slice. It may be implemented without inventing unresolved promotion policy, provided it is strictly a read/evidence snapshot and has no career-transition side effects.

**Snapshot content:**

- Candidate personnel and career episode references; target BP-05 rank; optional target BP-05 post where the proposed opportunity includes a post appointment.
- Assessment simulation tick, recorded tick, assessor/authority references, source and idempotency references.
- Exact criteria-policy/version reference supplied by the owning policy authority. BP-07 must not fabricate a version or substitute an implicit default.
- Criterion identifiers and criterion-level outcomes (met, not_met, not_assessed, or not_applicable), each with evidence references and a concise reason. The snapshot records what the authorised assessment supplied; it does not define thresholds, weighting, scoring, or pass rules.
- An overall assessment disposition only when the referenced policy explicitly defines its meaning. Otherwise the snapshot remains an evidence record without an inferred eligible/ineligible result.

**No-side-effect invariant:** recording or replaying an eligibility snapshot must not alter substantive rank, acting rank, post appointment, vacancy/occupancy, career/service standing, pay, access, clearance, operational authority, or BP-08 membership. It must not reserve a vacancy, open or decide a promotion case, nominate/select a candidate, or create a promotion decision. A later promotion decision must be a separate authorised action that references the exact snapshot and its policy version.

**Temporal and integrity rules:** the snapshot is immutable; exact idempotent replay returns the same snapshot; conflicting reuse of an idempotency key is rejected; a superseding assessment creates a new snapshot and preserves the earlier one. The candidate, rank catalogue reference and any optional post reference must exist and be valid at the assessment tick. Any source facts that change later require a new assessment; historical snapshots are not silently refreshed.

**Policy boundary:** this contract does not decide minimum service/time-in-rank, qualification thresholds, performance weighting, selection method, examination, panel, scoring, vacancy requirement for rank-only promotion, appeal effects, or who has final promotion authority. Those remain owned by BP-05/BP-07/BP-31/BP-32/BP-33 and explicit user-approved policy. A snapshot cannot report a final eligibility conclusion unless the exact governing policy supplies the rule and authorised outcome.

**Acceptance proof for CAREER-009:** create and replay a snapshot; verify its evidence/version is retained; verify a separate candidate's snapshot does not leak confidential details; prove that rank, post, vacancy, career state and dependent access/operational state are byte-for-byte/logically unchanged; prove no promotion decision or rank transition was emitted; reject conflicting replay. This is a disposable acceptance only. No production Neon write is authorised.


## 25. CAREER-009 evidence snapshot implementation — 2026-12-04

Proposal `0118_bp07_policy_neutral_eligibility_snapshot.sql` implements the policy-neutral NPC evidence snapshot specified in section 24. It reuses BP05 rank definitions and BP06 personnel/career records. Criterion outcomes and evidence references are stored as supplied against an explicit policy-version reference; no scoring, thresholds or overall eligibility result are invented. The immutable snapshot is recorded through a command-only writer with exact idempotent replay and conflicting replay rejection. It does not create a promotion decision, alter rank/post/vacancy, reserve a post or grant BP42 access/operational authority.

The existing disposable continuity acceptance fixture checks snapshot replay, conflicting replay rejection, unchanged rank/post/vacancy state and absence of a promotion-decision event. The targeted acceptance passed in workflow [47418718029](https://github.com/Joshuaogri/saltwater/actions/runs/47418718029), step 19; CAREER-009 is Verified for the NPC evidence-only scope. The overall run was later cancelled at an unrelated BP04 acceptance step. The persistence path is NPC-only; player-controlled eligibility assessment remains out of scope pending an explicit player-agency design.


## 26. CAREER-010 future-effective approved promotion — contract boundary — 2026-12-04

CAREER-010 must connect a separately authorised promotion decision to the existing immutable rank-transition primitives. It must not invent unresolved promotion policy. The controlled decision path may be implemented only when the request supplies a valid, versioned policy basis and the authorised decision record supplies all required outcomes; missing or unresolved policy criteria must block approval rather than be silently treated as met.

**Required decision record:** candidate/career identity; current substantive rank assignment; target BP-05 rank; exact CAREER-009 snapshot reference and its policy-version reference; explicit promotion-policy version; competent authority and decision reference; actor, reason and source provenance; approval disposition; approved effective tick; optional target post and a separately stated post-appointment disposition; idempotency key.

**Temporal rules:** the approved effective tick must be strictly later than the committed simulation tick at approval. The approval record is immutable and replay-safe. The rank must remain unchanged before the effective tick; at the effective tick the old substantive rank interval closes and the new rank interval becomes current using the existing proposal 0090 closure/assignment primitives. No backdating or early activation is permitted. A future-dated approval is not itself a current rank change.

**Separate post leg:** rank-only promotion does not require a vacancy. If the decision includes a post appointment, BP-05 establishment/vacancy and BP-08 posting/membership validation run as a separate leg. A failed post leg must not silently create an appointment or mutate the approved rank decision; the decision must explicitly state whether the two legs are conditional or independently effective. Existing post appointment/transfer writers are reused.

**Authority decision — user-approved 2026-12-04:** the **Board of Promotions** is the final approving authority for ordinary officers' substantive-rank promotions. The Board's decision must be attributable to a valid Board decision/reference and the governing authority/policy version. Eligibility assessment remains an evidence input, not approval; a recommendation or panel assessment cannot substitute for the Board's final decision. The Board's membership, quorum, voting rule, conflict handling, appeal/review effects and any delegated exceptions are not defined by this decision and must not be invented.

**Board chair — user-approved 2026-12-04:** the Board of Promotions is chaired by the **next-ranked eligible officer**. Determine the next rank below the Police Chief by the authoritative BP-05 substantive-rank hierarchy; select an eligible officer at that next rank to chair. This is a chairing rule, not a transfer of final promotion authority away from the Board. The user has not yet specified how to choose among multiple eligible officers at that rank, or what temporary chair arrangement applies if no officer at that rank is eligible; do not invent either rule.

**Other policy remains open:** this contract does not define minimum service/time-in-rank, qualification thresholds, examinations/practicals, panel membership, scoring/tie-break, quotas, appeal/review effects or permitted performance evidence. These remain blockers until the owning policy is explicit. No rank writer should be built to guess them.

**Acceptance proof:** create an authorised future-effective approval against a valid policy version and exact eligibility snapshot; verify exact replay/conflict rejection; prove no rank change before the approved tick; advance to the exact tick and prove a single rank transition; verify no post/vacancy mutation for rank-only promotion; separately prove bundled post appointment fails atomically when vacancy is absent; prove unauthorised, stale-snapshot, missing-policy and backdated approvals are rejected without side effects. This contract authorises no production Neon write.


## 27. User-approved minimum time-in-rank standard — 2026-12-04

**Default promotion eligibility standard:** an officer must complete at least **two full years (24 months) in their current substantive rank** before being eligible for promotion to the next substantive rank. Measure this using BP-37 simulation time and the effective-dated substantive-rank history; time spent holding an acting rank does not count as time in that acting rank for substantive promotion eligibility. The clock pauses whenever the underlying simulation clock is paused.

This is a minimum eligibility threshold, not an entitlement, guarantee, selection score or substitute for the other published criteria. The officer must still satisfy the applicable verified training/qualification, competence, conduct, service, assessment and Board approval requirements. A rank-specific policy may prescribe a longer minimum where justified and published before the relevant assessment; it may not silently reduce the two-year default. Any exceptional waiver must be explicitly authorised by a separately versioned policy, reasoned, attributable and auditable, and cannot be inferred by the system. No retrospective rule change may invalidate or rewrite an already-final decision.

Calculate the period from the effective date of the officer's current substantive-rank assignment, not from an acting appointment, temporary duty, post change or real-world elapsed time. A lateral move that preserves substantive rank does not restart the clock. A substantive promotion resets it at the exact effective tick. Treatment of formally credited prior service, breaks, suspension and other excluded intervals remains governed by the applicable service-credit policy; this rule does not invent credits or exclusions.

This default is a policy baseline for Saltwater, not a claim that every real police service uses the same threshold. It authorises specification and future acceptance design only; it does not authorise a production Neon write or complete CAREER-010 implementation.


## 28. Promotion qualifications and competency standard — 2026-12-04

**Recommended default:** promotion eligibility requires every mandatory qualification and competency explicitly mapped to the target substantive rank in a version-controlled BP-05/BP-32-approved rank qualification matrix. BP-32 remains the sole authority for training delivery, assessment outcomes and qualification validity; BP-07 consumes verified results and must not create duplicate certificates or training records.

The matrix must distinguish (a) rank-entry requirements that apply to every promotion to the target rank from (b) post-, unit- or specialist-specific requirements that apply only when the promotion decision also appoints the officer to that post or assignment. A rank-only promotion must not be blocked by a qualification required solely for an optional post the officer is not receiving. Conversely, a bundled post appointment must satisfy every mandatory qualification and currency requirement for that post before its effective date.

For each requirement, retain its stable requirement ID, target rank/post scope, issuing/assessing authority, required proficiency or outcome, validity/expiry and renewal rule, accepted evidence source, effective policy version and any authorised equivalency. Only verified, current outcomes count. Attendance, self-attestation, an unverified certificate, acting service or length of service alone cannot substitute for a required qualification or demonstrated competency. Where a requirement expires, eligibility must be reassessed; no silent grandfathering is permitted unless a published transition rule explicitly allows it.

Leadership/supervisory competencies should be included where BP-05's rank role definition requires them, with assessment evidence owned by the designated competent authority and referenced by BP-07. Do not invent a universal examination, practical format, score, course name, qualification list or pass mark before the owning rank matrix and BP-32 standards define it. No protected characteristic, popularity measure or unverified allegation may be used as a qualification proxy.

A missing, expired, revoked or unverified mandatory requirement makes the officer ineligible for the affected rank/post pathway until cured or an explicit, versioned equivalency/exception is approved by the competent policy owner. Any exception must identify the exact requirement, authority, reason, scope and expiry; it cannot be inferred by the writer. This standard is an eligibility gate, not an automatic selection or promotion. The Board of Promotions remains the final approving authority for ordinary substantive-rank promotions.

This is a specification-level default only. It does not declare a complete rank qualification matrix, implement a promotion decision writer, or authorise a production Neon write.


## 29. Promotion assessment delivery — Academy-owned — 2026-12-04

**User direction:** promotion examinations and practical assessments are delivered through the Saltwater Police Academy. The Academy is the delivery and assessment venue/authority for defined training and examination components; BP-07 consumes its verified outcomes and remains responsible for career eligibility, promotion case workflow and career transition. The Academy does not itself promote, select, appoint or change an officer's substantive rank.

For each target rank, the version-controlled rank qualification matrix specifies the components relevant to that rank: (1) a knowledge assessment of the law, policy, procedure and professional knowledge required; (2) a practical competency assessment using observed or scenario-based demonstration against a published rubric; and (3) a structured leadership/judgement assessment covering decision-making, supervision, communication, ethics and accountability where relevant to the target role. These are assessment categories, not a requirement that every rank sit three separate examinations. The approved rank matrix determines applicable components, format, any weighting, pass standard, permitted attempts, remediation and validity. No scores, pass marks, attempt limits, course titles or rank-by-rank syllabus are invented here.

The Academy records candidate, target rank, policy/matrix version, component, assessor and authority, assessment date/tick, rubric version, outcome, evidence reference, moderation/quality assurance, attempt, remediation and appeal/correction reference. BP-32 owns authoritative training and qualification records; use its existing record where the Academy is represented there rather than creating a parallel BP-07 assessment ledger. Only final verified outcomes count. Attendance or course completion alone is not a pass. A failed or incomplete mandatory component blocks the relevant pathway until approved remediation and reassessment are completed.

Assessment outcomes are evidence, not selection or promotion decisions. BP-07 consumes verified evidence for eligibility; the Board of Promotions remains final approving authority for ordinary substantive-rank promotions. Assessments must be rank-relevant, consistently moderated and based on published criteria. Assessors must declare conflicts and recuse where impartiality is compromised. Detailed assessor appointment, moderation, appeal and conflict procedures remain with Academy/BP-32 policy owners.

This section defines ownership and assessment model only. It does not implement Academy workflows, define detailed rank syllabi or authorise a production Neon write.


## 30. Academy dependency — skeletal institution only

Promotion-related knowledge examinations and practical competency assessments are delivered through the Saltwater Police Academy under BP-32. The Academy is being established only at institutional-skeleton level at this stage; its full remit includes all police learning ranges, including intelligence and specialist training, but detailed faculties, courses, curricula, instructors, assessment systems, facilities and procedures are deferred. BP-07 must consume verified outcomes from BP-32's authoritative records and must not create a parallel assessment or qualification ledger. This dependency does not require detailed Academy design to complete BP-07 policy work. The Board of Promotions remains the final approving authority for ordinary substantive-rank promotions.


## 31. Board of Promotions — decision procedure

The Board of Promotions is the final approving authority for ordinary substantive-rank promotions. It must decide from a controlled, reviewable evidence pack and apply the published, effective-dated criteria for the target rank consistently to every candidate in the same competition or assessment cohort.

### Required decision sequence
1. **Define the exercise:** record the target substantive rank, applicable rank/post distinction, assessment cohort or competition scope, governing policy and criteria versions, effective dates and any post appointment being considered alongside promotion.
2. **Establish the candidate pool:** identify candidates through BP-06 personnel and BP-07 career records. Apply the recorded service, time-in-substantive-rank and verified BP-32 qualification requirements. Acting rank is not treated as substantive rank.
3. **Compile evidence:** provide each candidate's verified eligibility snapshot, substantive career/rank history, relevant performance and conduct findings that are final and lawfully usable, verified Academy/BP-32 assessment outcomes, and any permitted representations. Unverified allegations, popularity, protected characteristics and irrelevant personal information are excluded.
4. **Check procedural fairness:** give candidates notice of the applicable criteria and a reasonable opportunity to correct material factual errors or submit representations under the governing procedure. Apply consistent criteria and reasonable accessibility arrangements.
5. **Deliberate and decide:** the Board evaluates evidence against the published criteria, records its reasons and reaches an explicit outcome for each candidate: approved, not approved, deferred pending a defined matter, or withdrawn/ineligible where supported by the record. A recommendation from an assessment panel is not the Board's decision.
6. **Validate appointment consequences:** where the decision also appoints the candidate to a post, separately verify the BP-05 establishment/vacancy and post prerequisites. A substantive-rank promotion alone does not require a vacant post under the approved BP-07 vacancy rule.
7. **Record and notify:** preserve the Board's membership, chair, quorum/authority reference, conflicts and recusals, evidence references, policy versions, deliberation outcome, reasons, decision tick, effective tick and candidate notification. On approval, the authorised BP-07 career transition process records the substantive-rank change; the Board decision itself must not rewrite history or bypass that controlled transition.

### Decision principles
- Assess candidates against the published target-rank standard, not against undisclosed or retrospectively changed criteria.
- Distinguish minimum eligibility from comparative merit: meeting the eligibility floor permits consideration but does not create an entitlement to promotion.
- Where the exercise is competitive, record the comparative reasons for the outcome. Do not invent a numeric weighting, universal pass mark, quota, tie-break rule or guaranteed promotion timetable in the absence of an approved policy.
- Board members must declare conflicts and recuse where impartiality is compromised. The chair must not determine a case in which they are a candidate or otherwise conflicted.
- The chairing rule already approved remains: the Board is chaired by an eligible serving officer at the substantive rank immediately below Police Chief; acting rank does not qualify. The Police Chief is not the chair under this rule.
- Preserve a review/appeal route under the competent governance policy. The Board must not hear an appeal against its own decision as the sole reviewer. The reviewing authority, grounds and time limits must be established by the appropriate policy owner before operational use.

This is a governance and process standard. Board size, membership beyond the approved chair rule, quorum and voting method remain to be specified by the competent policy owner. A tie has no casting vote or automatic tie-break: it is deferred and cannot produce an approved decision under the same eligibility snapshot; proposal `0270_bp07_promotion_review_persistence.sql` enforces this boundary. BP30 supplies review authority and time limits. No production Neon write is authorised.


## 32. Board of Promotions — membership and governance standard

The following default composition is adopted as the BP-07 design standard to provide collective judgement, an odd-numbered voting body, senior operational credibility and procedural independence.

### Composition
- **Five voting members** in total, including the chair.
- **Chair:** an eligible serving officer holding the substantive rank immediately below Police Chief, as already approved. Acting rank does not qualify. The Police Chief is not the chair.
- **Four additional voting members:** serving officers appointed for demonstrated integrity, sound professional judgement and relevant leadership/operational experience. The appointing authority must seek a balanced spread of command, operational and professional expertise. Members should ordinarily hold a substantive rank at or above the rank under consideration; where that is impracticable, the appointment and rationale must be recorded and the panel must retain sufficient seniority and competence to assess the target rank.
- **Non-voting secretary:** provides administration, records, policy-version control, conflict declarations and decision documentation. The secretary has no vote and does not influence merits.
- **Non-voting specialist advisers:** may provide HR, legal, equality/accessibility, professional standards or Academy/BP-32 clarification when needed. They advise on process or evidence and do not vote or substitute their judgement for the Board's.

### Appointment, tenure and independence
Voting members are formally appointed under the competent BP-30 governance/delegation instrument. Appointments must be recorded with identity, substantive rank, appointment authority, start/end ticks, role and declared expertise. Use staggered, fixed three-year terms, renewable once consecutively; the chair's eligibility is continuously checked against the substantive-rank rule. A member whose substantive rank ceases to meet the chair condition immediately ceases to chair and the Board must use an eligible chair under the same rule. No acting appointment can satisfy the chair requirement.

The Board must be independent of candidate advocacy and must not be dominated by a single unit, command or specialist function. A candidate's direct supervisor, sponsor, mentor, investigating officer or person with a material personal interest must not vote on that candidate's case. Such a person may provide properly documented evidence through the same process available to other evidence providers, but must not participate in deliberation. A member must declare actual, potential or perceived conflicts before receiving restricted candidate material; recusal and replacement are recorded. A recused member is not counted toward quorum for that case.

### Quorum and decisions
- Quorum is **three unconflicted voting members**, including the chair or a formally designated eligible acting chair who independently satisfies the same substantive-rank criterion.
- Decisions are by simple majority of unconflicted members present and voting. Abstentions and recusals are recorded and are not votes.
- The chair has one ordinary vote and **no casting vote**. A tied decision is not an approval; it is recorded as deferred for a fresh, properly constituted reconsideration or referred to the independent review route. No candidate is promoted by default because of a tie.
- No proxy voting, retrospective vote substitution or decision outside a properly convened meeting. Remote participation is permitted only where identity, confidentiality, deliberation and contemporaneous recording are secured under BP-30 rules.
- The secretary records attendance, quorum, conflicts, recusals, evidence considered, policy versions, vote outcome and reasoned decision. Dissenting views may be recorded without suppressing the Board's collective reasons.

### Chair conflict and continuity
The chair must not chair or vote on their own promotion case, a case involving a close personal or material professional conflict, or a case where impartiality could reasonably be questioned. The chair's conflict does not transfer chair eligibility to the Police Chief. The Board must be reconstituted for that case with another eligible officer at the required substantive rank immediately below Police Chief; if no such unconflicted eligible chair is available, the case is deferred until one is appointed under BP-30. The same rule applies if no eligible chair is available for ordinary business.

### Review and accountability
An independent review of process and material error must be available outside the original decision-making panel. The review body must not simply rehear merits as a second promotion board unless the governing policy expressly provides that authority. Review grounds, filing period and remedy are administered under BP-30; until that instrument defines them, no invented deadline applies. Board composition, appointment, recusals, quorum and voting are auditable and subject to periodic governance review.

This standard sets the BP-07 default composition and procedure. BP-30 remains the authority for the formal appointment/delegation instrument and independent review mechanism. No promotion decision is created and no production Neon write is authorised.


## 33. Promotion decision review and appeal safeguards

### Right to seek review
A candidate directly affected by a final Board of Promotions decision may request an independent review under the BP-30 procedure. This includes a decision not to promote, defer, or find the candidate ineligible where that outcome materially affects the candidate's progression. A review request is not a second opportunity to compete on undisclosed or unpublished criteria. Third parties have no standing to appeal another candidate's outcome, although protected reporting channels remain available for misconduct or systemic concerns.

### Permitted review grounds
The review is limited to one or more of the following grounds, supported by specific particulars:
1. **Material procedural error:** a mandatory step, notice, representation opportunity, quorum, conflict rule or required process was materially breached.
2. **Misapplication of governing policy:** the Board used the wrong policy/version, applied a criterion inconsistently, or acted outside its authority.
3. **Material factual or evidential error:** a relevant record was inaccurate, omitted, wrongly attributed, or treated as verified when it was not, and the error could reasonably have affected the outcome.
4. **Bias or conflict:** actual bias, an unmanaged material conflict, or circumstances giving rise to a reasonable appearance of partiality.
5. **Unreasoned or irrational outcome:** the recorded reasons do not address a material criterion or are not rationally supported by the evidence considered.
6. **New material evidence:** evidence that could not reasonably have been supplied earlier and that is credible, relevant and potentially outcome-changing. The reviewer may remit the matter for fresh Board consideration rather than decide merits directly.

Disagreement with a properly reasoned comparative judgement, standing alone, is not sufficient. Review must not introduce retrospective criteria or lower/raise standards for an individual candidate.

### Independent reviewer and separation of functions
The reviewer or review panel must be appointed under BP-30 and must be institutionally and personally independent of the original decision. No original Board member, secretary involved in the disputed decision, candidate advocate or materially conflicted person may determine the review. The reviewer must have appropriate seniority, procedural competence and access to independent legal/governance advice where needed. The reviewer must not be the Police Chief merely by virtue of office; the identity and delegation of the review authority must be explicit in BP-30.

### Notice, reasons and access to records
Each candidate must receive a confidential written outcome notice stating the decision, effective date if applicable, concise reasons against the published criteria, and the applicable review route and deadline. The candidate must be able to inspect the material parts of their own assessment and the evidence relied upon, correct objective factual errors, and submit a reasoned review request. Access to other candidates' personal data, confidential third-party information, protected intelligence, or legally restricted material must be limited or appropriately redacted; the reviewer must still assess whether withheld material was fairly and lawfully relied upon. No candidate is entitled to another candidate's confidential file or comparative personal details.

### Process, outcome and remedies
The review is normally conducted on the recorded decision, contemporaneous evidence and the candidate's submissions. The reviewer may request focused clarification or admit new material only under the new-evidence ground above. The original Board may provide a response but must not control the review. The reviewer issues a reasoned written determination and may:
- uphold the original decision;
- correct a demonstrable record or procedural error that does not require a new merits decision;
- set aside the decision and remit it to a newly constituted, unconflicted Board with directions to reconsider lawfully; or
- where BP-30 expressly delegates the power and the record is complete, substitute a lawful outcome within the reviewer's authority.

The reviewer must not appoint a candidate to a BP05 post, bypass vacancy controls, alter BP32 qualification records, rewrite immutable BP06/BP07 career history directly, or confer BP42 access/authority. Any corrected promotion outcome must use the normal controlled BP07 transition and BP05 post appointment route where applicable.

### Timeliness, interim effect and protection
The candidate's filing period is 10 in-game calendar days from the recorded delivery tick; BP37 converts it to the absolute filing deadline tick. The determination target is 15 in-game calendar days after filing. The NPC Director records the confidential notice reference and appoints the independent NPC reviewer. Filing does not automatically suspend a promotion or appointment. A stay requires a reasoned BP30 authority reference, has an explicit expiry tick no later than the determination deadline, and preserves the existing state without silently rewriting it. The reviewer may uphold, correct a non-substantive record/process error, remit to a newly constituted Board, or substitute only under express delegated authority. One internal review is final; a new case is permitted only for genuinely new material evidence or a material defect in the review and must use a different reviewer. No adverse treatment or retaliation is permitted because a candidate sought review in good faith. Records are access-controlled, retained under BP44, and auditable.

### Independence and finality
The original Board must not be the sole reviewer of its own decision. Review findings, reasons, remedy, reviewer authority and timestamps are recorded as a separate governance event linked to (not overwriting) the original decision. Any further challenge beyond the internal review route follows the applicable external/legal framework; BP07 does not invent a court, tribunal or jurisdictional procedure.

This is the BP07 review design standard. BP30 now supplies the NPC-only independent review service: 10 in-game calendar days to file after notice delivery, a 15-day determination target, independent NPC reviewer appointment, reasoned and time-limited stays, defined remedies, one normal internal review and a new separately authorised case only for new material evidence or a defect in the review itself. BP37 supplies absolute tick deadlines. Proposal `0270_bp07_promotion_review_persistence.sql` persists review events in the existing confidential BP42-protected panel-record ledger, requires BP30 authority, and records acknowledgements from affected BP05/BP06/BP08/BP32/BP42/BP44 owners. The service never edits rank, post, qualification, unit or access records directly. Database acceptance passed in PKG-001 run [48174804397](https://github.com/Joshuaogri/saltwater/actions/runs/48174804397), step 65; the in-memory NPC runtime regression also passed [147854937932](https://github.com/Joshuaogri/saltwater/actions/runs/48172809531/job/147854937932). BP41 delivers the confidential in-game notice and records recipient acknowledgement separately from delivery; the notification reference is retained in the BP30/BP42 review ledger. Durable notification-receipt persistence and an atomic delivery-to-review transaction remain Partial. No production Neon write is authorised.


## 34. Promotion decision notification, recording and effective transition

### Authoritative decision record
A Board decision is not itself a change to substantive rank or post. The final decision must first be recorded as a governed, attributable decision linked to the candidate's existing BP06 personnel identity and BP07 career episode. Reuse the existing career-event and rank-assignment history; do not create a parallel promotion, notification or decision ledger.

The decision record must capture, at minimum: unique decision reference; candidate and career-episode references; target substantive rank; any separately proposed post; decision outcome; reasoned findings; Board exercise and meeting references; voting membership, chair, quorum, conflicts and recusals; applicable policy and qualification-matrix versions; evidence-pack and eligibility-snapshot references; decision and approval authority; decision tick; proposed effective tick; notification status/tick; review status/reference; source and idempotency references. A deferred, refused, withdrawn or ineligible outcome must not create a rank assignment.

### Confidential notification
The candidate receives an individual, confidential written notice through an authorised channel. The notice states the outcome, concise reasons, target rank and any post decision separately, decision date/tick, proposed effective date/tick, conditions still outstanding, review route and applicable deadline once BP30 defines it. A successful candidate must be told clearly whether the decision is rank-only or includes a distinct post appointment. The notice must not disclose other candidates' personal information or restricted evidence.

The secretary records the notice reference, recipient, delivery channel, dispatch tick and delivery/acknowledgement status where available. Failed delivery is retried through an approved alternative channel and escalated under BP30; it does not silently alter the decision or effective tick. Notification is evidence of communication, not the source of rank authority.

### Conditions before an effective promotion
Before the effective tick, the controlled BP07 transition must revalidate that the decision remains valid and authorised; the candidate still has an active eligible career episode and service; the decision has not been withdrawn, stayed or set aside; mandatory rank-entry qualifications remain valid under BP32; and all rank-specific policy conditions remain satisfied. Where a post appointment is bundled, BP05 vacancy, establishment, eligibility and appointment controls are checked separately. A failed check blocks the transition and produces a recorded exception for authorised resolution; it must not be bypassed by editing history.

The effective tick must be explicit and valid in BP37 simulation time. It cannot precede the approval decision tick, cannot be silently backdated, and must not take effect while the simulation clock is paused. If a decision specifies a future effective tick, the controlled transition may be executed only when that tick is reached and the conditions are revalidated. A delayed execution is recorded with its actual processing tick while preserving the authorised effective tick; any discrepancy requiring backdating or retrospective effect needs a separately authorised, versioned and auditable exception under BP30/BP44.

### Career-history transition
At the authorised effective tick, BP07 uses the existing controlled substantive-rank assignment writer to close the prior substantive-rank interval and append the new rank interval and corresponding career event atomically. It must preserve the prior rank history, source decision reference, effective tick, processing tick and actor/authority provenance. The new substantive rank must not be inferred from acting rank, eligibility status, Academy results, a recommendation or the notification itself. An acting-rank assignment remains distinct and must not overwrite the substantive-rank transition.

Where the decision also appoints the candidate to a post, the BP05 controlled post-appointment transition is a separately validated operation. Rank promotion and post appointment must be linked to the same decision reference but must not be represented as the same state change. If either operation fails, the system must not leave a misleading partial outcome: use a transactionally safe coordinated workflow or record a blocked/exception state for authorised resolution without rewriting immutable history.

### Changes after decision
A decision may be corrected, withdrawn, stayed or set aside only by an authority empowered under BP30/BP44. Corrections and review outcomes are appended as linked events; original decision and career-history records are not deleted or overwritten. If a promotion has already taken effect and is later lawfully reversed, the remedy must be a new prospective or expressly authorised corrective career event with a clear legal/policy basis, not erasure of the historical interval. Any pay, access, clearance, unit or deployment consequences remain owned by their respective blueprints and must be triggered only through their authorised interfaces.

### Audit, access and operational boundaries
Only authorised command roles may record, approve, notify or execute the relevant transition. Candidate self-service may expose only the candidate's permitted outcome and review information. Every read or change to restricted decision material is access-controlled and auditable under BP42/BP44. Idempotent replay of the same authorised operation must not create duplicate career events or rank intervals; conflicting replay must be rejected. No direct table edits, manual rank-field overrides or second promotion ledger are permitted.

This section defines the BP07 lifecycle contract and reuses existing career history. It does not claim that the complete notification/effective-transition workflow is implemented or tested. Detailed interfaces and cross-blueprint integrations remain subject to their owning BPs. No production Neon write is authorised.


## 35. Promotion performance evidence and assessment standard

### Purpose and evidence ownership

The Board of Promotions must assess relevant, verified performance evidence against the published requirements of the target substantive rank. Performance is one evidence domain; it is not a substitute for eligibility, mandatory qualifications, conduct due process, Academy assessment or the Board's reasoned judgement.

BP-07 reuses authoritative source records and stores references, assessment context and decision provenance only. It must not create duplicate operational, training, disciplinary, personnel or HR ledgers.

| Evidence domain | Authoritative source | BP-07 use |
|---|---|---|
| Duty, assignment and operational contribution | BP-08 and the owning operational divisions | Consume verified, role-contextual outcomes and contribution references; do not treat raw activity volume as merit by itself |
| Final conduct findings and formal restrictions | BP-31 | Consume only final, currently valid outcomes and only to the extent the published promotion policy permits |
| Training, examination and qualification outcomes | BP-32 / Saltwater Police Academy | Consume final verified outcomes and current qualification status; do not recreate certificates or assessment records |
| Personnel, service and appointment history | BP-06 and BP-07 | Confirm identity, service context, substantive rank and effective-dated career history |
| Formal supervision and HR performance-review records | BP-33, where its authoritative record exists | Consume approved review outcomes and references; do not create a parallel appraisal system |
| Commendations and other formal recognition | The source authority that issued the verified record | Use only where the record is authentic, relevant, attributable and permitted by the published criteria |

Where a required evidence category has no authoritative source or a source cannot be verified, the Board must record the evidence gap and defer or decide only under an expressly approved policy. It must not manufacture a substitute score or duplicate record.

### Evidence quality and relevance

Every item considered must be attributable to the candidate, traceable to its source, verified by the responsible authority, within the policy-defined relevance period, relevant to the target rank and lawfully available to the Board. The evidence pack records source reference, verification status, event/review period, role and assignment context, assessor/source authority, correction status, policy version and permitted decision use.

Distinguish:
- verified performance from raw activity or system-generated counts;
- individual contribution from team or unit outcomes;
- sustained conduct from an isolated event;
- formal commendation from proof of competence;
- final conduct findings from allegations, investigations or pending proceedings;
- Academy assessment outcomes from operational performance;
- supervisor observation from a verified formal review;
- absence of a record from proof that an event did not occur.

Pending allegations, untested intelligence, rumours, anonymous popularity reports, unsupported narrative, protected characteristics, personal relationships, political/religious views, and irrelevant private information are excluded. A pending allegation is not a negative performance finding. Any separate temporary restriction or promotion hold must have its own lawful, proportionate, reviewable authority and must not be disguised as a performance score.

### Fair comparison and role context

The Board must assess performance in the context of the officer's actual opportunities and duties during the relevant period, including substantive role, authorised acting duties, assignment duration, workload and complexity, team contribution, available resources, operational exposure and approved leave or other relevant absence. Officers must not be advantaged or penalised merely because one role generates more countable events, has greater public visibility, or offers more opportunities for commendations or specialist activity.

Raw arrest, stop, detection, charge, case-closure, intelligence-submission, deployment or productivity counts must never be treated as self-explanatory measures of quality or merit. No target or quota may encourage unlawful, unnecessary or unsafe activity. Where a quantitative measure is expressly authorised by a published rank-specific framework, its definition, denominator, context, quality safeguards, limitations and relevance must be stated and applied consistently. No universal weighting, composite score, ranking formula or numerical threshold is created by this section.

Team outcomes may be considered only where the candidate's actual contribution can be fairly established. The Board must not attribute a whole unit's success or failure automatically to one officer.

### Assessment procedure and candidate safeguards

1. Publish the performance criteria, evidence categories, relevance period and assessment method before the promotion exercise begins.
2. Compile evidence from the authoritative sources above and verify provenance, attribution, currency and permitted use.
3. Give the candidate a reasonable opportunity under the governing procedure to inspect the material parts of their own evidence pack and correct factual or attribution errors. Third-party, protected and legally restricted information remains appropriately redacted.
4. Assess each criterion against the published standard and record evidence-based reasons, including material gaps, contradictory evidence and contextual factors.
5. Apply the same rubric to all candidates in the same exercise; record any authorised accommodation or policy exception without lowering the substantive standard by assumption.
6. Require assessors and Board members to declare conflicts and recuse where impartiality is compromised.
7. Preserve the evidence references, policy/rubric version, assessment period, candidate representations, corrections, reasons and final Board decision reference for audit and independent review.

The Board may reach a reasoned conclusion that evidence is insufficient; it must not convert missing evidence into an adverse inference unless a published, lawful rule expressly permits that treatment. A candidate's good-faith correction or review request must not result in retaliation.

### Decision boundary

Performance evidence informs the Board's judgement; it does not itself establish eligibility, confer a qualification, prove misconduct, select a candidate or change substantive rank. The Board of Promotions remains the final approving authority for ordinary substantive-rank promotions. Any approved rank change must use the existing controlled BP-07 transition and immutable career history. Any bundled post appointment remains separately subject to BP-05 and BP-08.

This section is a specification-level standard. It does not define rank-by-rank performance indicators, review frequency, numerical weights, scoring, quotas or a universal performance-management instrument. Those details require an approved policy and the relevant source owners. It creates no duplicate performance ledger, changes no acceptance status and authorises no production Neon write.


## 36. Policy changes during an active promotion exercise

### Policy version lock

When an NPC promotion exercise opens, the system records and locks the exact effective versions of the rank criteria, time-in-rank rules, qualification matrix, performance-evidence standard, assessment rubric, Board procedure and any applicable post requirements. The exercise record identifies its opening tick, cohort, target rank, policy references and planned decision window.

The Board and simulation must assess every NPC candidate in that exercise against the same locked versions. A later policy publication does not silently alter an exercise already in progress. The policy owner must define an explicit effective tick and transition rule under BP-30/BP-44.

### Changes while an exercise is open

A proposed policy change is classified and handled as follows:

1. **Prospective clarification or administrative change:** retain the locked policy for the open exercise; apply the new version to exercises opened on or after its effective tick.
2. **Material change to eligibility, qualifications, assessment, evidence use or comparative criteria:** do not apply it selectively to individual NPC candidates. Complete the current exercise under its locked version, or formally pause and close/restart the entire affected exercise under the new version.
3. **Invalid, unlawful, unsafe or withdrawn policy:** suspend the affected exercise and prevent new decisions under that version. The competent authority determines whether to resume under a corrected version or cancel and restart the entire affected cohort.
4. **Change that benefits or disadvantages only some candidates:** never cherry-pick candidates or apply different versions within one competition. Any transition must be cohort-wide, reasoned and recorded.
5. **Correction of a candidate's source record:** correct the authoritative source through its owning BP, preserve the correction history, and create a new eligibility/evidence snapshot where required. Do not rewrite the locked policy or silently mutate an earlier snapshot.

A restart creates a new exercise/version reference and preserves the original exercise, evidence pack, snapshots, decisions and cancellation reason. No prior record is deleted. The transition must state whether existing verified Academy outcomes remain valid under the new BP32 policy; BP07 cannot decide that validity itself.

### NPC candidate fairness and simulation behaviour

All candidates, Board members, supervisors, assessors and administrators are NPCs. There are no additional human players, player accounts or multiplayer candidate submissions. The system simulates candidate notices, acknowledgements, representations, factual corrections and review requests as in-world NPC career events where the governing rules permit them.

NPCs receive consistent simulated notice and opportunity to respond through the defined in-world process. A candidate's simulated response or non-response is recorded as an NPC event; silence is not automatically treated as consent, misconduct or withdrawal. Any NPC-generated action follows the simulation's established agency, probability, personality and time-advance rules. No promotion progression, deadline expiry or NPC response is fabricated while the simulation clock is paused.

The user remains the sole player. The player may observe and exercise only the command/decision powers expressly assigned to the player's role by the simulation; this does not make the player a promotion candidate, Board member, assessor or additional human administrator. The Board of Promotions remains an NPC institution and the final approving authority for ordinary NPC officer promotions.

### Audit and decision integrity

For every change during an open exercise, retain the old and new policy versions, policy owner and authority, publication/effective ticks, impact assessment, affected exercises and NPC candidates, pause/resume/cancel/restart decision, reasons, notices, representations, reviewer and final disposition. Each Board decision must cite the policy version actually applied.

A change must never retrospectively invalidate a final promotion decision merely because a newer standard exists. A final decision may be reopened only through an authorised review, correction or legal/policy remedy under BP-30/BP-44, with the original decision preserved and any corrective career action recorded through the existing BP07 event path.

### Ownership and boundary

BP-30/BP-44 own policy approval, publication, versioning, transition authority and change-control records. BP-32 owns qualification validity and Academy outcome transitions. BP-05 owns rank/post definitions and establishment rules. BP-06 owns personnel source corrections. BP-07 locks and consumes those versions for the promotion exercise and preserves the resulting career decision provenance.

This is a specification-level NPC simulation rule. It creates no second policy or candidate ledger, no additional player roles, no implementation or acceptance claim, and no production Neon write.


## 37. NPC promotion competition and comparative selection

### Competition model

The Board of Promotions assesses NPC candidates against the published requirements for the target substantive rank. Eligibility is a threshold for consideration, not an entitlement to promotion. Where the number of suitable candidates exceeds the number of promotions authorised for the exercise, the Board conducts a comparative assessment using the same published criteria and evidence rules for every candidate.

An exercise may be:
- **Non-competitive:** each candidate who independently satisfies all mandatory criteria may be approved, subject to the Board's decision and any separately authorised promotion capacity.
- **Competitive:** candidates who satisfy the mandatory threshold are compared against published rank-relevant criteria where a defined number of promotions or opportunities is available.
- **Deferred/insufficient evidence:** no comparative decision is made where material evidence, policy, authority or a fair candidate pool is missing.

The exercise record must state which model applies, the target rank, cohort, authorised capacity (if any), policy versions, eligibility threshold and decision authority before candidate assessment begins. Capacity or quota must come from an authorised establishment/budget/governance decision; BP07 must not invent a quota or infer one from vacancies. Rank-only promotion remains distinct from post vacancy under the approved BP07 rule.

### Comparative criteria

The Board compares only criteria published for the target rank and applicable to the whole cohort. They may include:
- demonstrated performance and sustained contribution, assessed under section 35 and in actual role context;
- verified rank-entry qualifications and Academy/BP32 assessment outcomes;
- leadership, judgement, integrity and professional competence relevant to the target rank;
- final, lawfully usable BP31 conduct outcomes, applying the published policy and due process;
- service and substantive time-in-rank thresholds as mandatory eligibility gates, not automatic merit points;
- relevant career experience and demonstrated capability, where the rank framework expressly defines their relevance.

The Board must distinguish mandatory pass/fail requirements from comparative merit factors. A mandatory requirement cannot be compensated for by a high score elsewhere unless the owning policy expressly provides an authorised equivalency or exception. Conversely, a factor not published before the exercise cannot be introduced during deliberation.

No universal points system, weighted score, numerical ranking, quota, bell curve, forced distribution or automatic seniority preference is established by this section. The target-rank policy may define a transparent scoring/rubric method later, but it must be validated, versioned and applied consistently before an exercise opens.

### Comparative decision and equal outcomes

The Board records a reasoned finding for each candidate against each applicable published criterion, with references to verified evidence and any candidate correction or representation. Where comparative judgement is required, the Board explains why the selected candidate(s) better meet the published rank requirements, and why other eligible candidates were not selected in that exercise. Reasons must be candidate-specific without disclosing another NPC's confidential personal information.

If candidates are materially indistinguishable under the published criteria, the Board must not invent an ad hoc tie-break, use hidden preference, or rely automatically on age, popularity, personal relationships or unannounced seniority. It must record the tie and use only a tie-resolution rule that was expressly approved and published before the exercise. If no such rule exists, the affected decision is deferred for a policy-compliant resolution; no candidate is promoted by default.

The Board may approve fewer candidates than the authorised capacity where the evidence does not support more approvals. It must not lower mandatory standards merely to fill places. It may recommend that a future exercise be opened, but it cannot promise future promotion or carry forward an automatic entitlement.

### NPC simulation and player boundary

All candidates and Board members are NPCs. Candidate interest, applications where required, representations, assessment participation and responses are simulated in-world according to their career state, eligibility, personality and established NPC agency rules. The simulation must not create extra human player accounts or assume that the user is one of the candidates.

The user is the sole player. The player may observe the exercise and use only the command authority assigned to the player's in-game role; the player does not automatically sit on the Board, assess NPC candidates or override a Board decision. Any player intervention must be an explicit, authorised in-world action with provenance, not an invisible change to NPC merit or outcome.

NPC candidates receive equivalent procedural treatment under the same exercise rules. No candidate is silently excluded because an NPC action was not generated while the simulation clock was paused. Deadlines, assessments, deliberation and candidate responses advance only through the simulation's time and event systems.

### Audit and ownership

Retain the exercise model, cohort, policy versions, capacity authority, criteria, evidence references, eligibility findings, comparative reasons, tie status, recusals, Board decision, candidate notifications and any review references. Reuse BP06/BP07 career records, BP08 operational evidence, BP31 conduct findings, BP32 Academy outcomes and BP33 authoritative HR records. Do not create duplicate candidate, appraisal, qualification or operational ledgers.

BP05/BP30/BP32/BP33 and BP44 remain owners of rank requirements, governance/delegation, qualifications, HR evidence and policy control respectively. This section does not set a universal scoring method or tie-break. Those remain explicit policy decisions before competitive selection is operationalised.

This is a specification-level NPC competition standard. It creates no promotion decision, implementation claim or acceptance-status change and authorises no production Neon write.


## 38. NPC promotion readiness and consideration triggers

### Purpose and separation from promotion

BP07 maintains a controlled view of NPC officers who may be approaching or meeting the published requirements for consideration at the next substantive rank. A readiness indication is an administrative career-management signal only. It is not an application, eligibility determination, Board recommendation, selection, promotion decision, appointment to a post or guarantee of advancement.

Only the Board of Promotions, through the authorised exercise and decision process, approves ordinary substantive-rank promotions. A readiness signal must never write to immutable rank history, alter substantive or acting rank, reserve a vacancy, change pay, grant authority or change BP08 unit membership.

### Readiness states

The career view may classify an NPC officer using the following non-decisional states:

- **Not yet approaching:** one or more known mandatory thresholds are not close to satisfaction, or no upcoming consideration window is identified.
- **Approaching:** a published time/service threshold or planned review window is approaching; other requirements may remain outstanding.
- **Evidence review due:** a scheduled career review or material change indicates that authoritative evidence should be refreshed.
- **Potentially ready for eligibility assessment:** available source records suggest the officer may meet the published threshold, but a formal, current eligibility snapshot has not yet confirmed it.
- **Eligibility assessed — not eligible:** a controlled eligibility snapshot records one or more unmet mandatory requirements.
- **Eligibility assessed — eligible for consideration:** a current policy-bound snapshot records that the defined eligibility requirements are met. This still confers no entitlement or promotion.
- **Deferred / insufficient source evidence:** required source data is missing, stale, disputed or awaiting an authoritative correction.
- **Not in scope / inactive:** the NPC is not in an active career state or is outside the scope of the relevant promotion exercise.

These are career-management states, not new ranks or employment statuses. Where an existing authoritative state already expresses the same fact, BP07 references it rather than creating a competing record.

### Permitted triggers

Readiness review may be prompted by:
- approaching or reaching the applicable substantive time-in-rank threshold, using the existing effective-dated career history and BP37 simulation time;
- a scheduled career review under an approved policy;
- verification, completion, expiry or revocation of a mandatory BP32 qualification;
- a material change in authoritative service, appointment, conduct or performance records;
- publication of a new promotion exercise or target-rank policy version;
- a candidate NPC's simulated career event where the governing policy makes it relevant.

Triggers initiate a review or refresh; they do not directly create an eligibility conclusion. Acting-rank service does not satisfy substantive time-in-rank unless an authorised policy expressly provides otherwise. Paused simulation time does not accrue service or cause deadlines to expire.

### Controlled assessment and evidence freshness

When a trigger occurs, BP07 may request or schedule a controlled review of source records. The review must identify the applicable policy version and target rank, verify the active NPC career episode, and reference the authoritative BP05/BP06/BP31/BP32/BP33/BP08 records as relevant.

Where the policy requires a formal eligibility determination, BP07 uses the existing policy-neutral eligibility snapshot mechanism. A snapshot is immutable and time-bound to the source facts and policy version assessed. A material source correction, qualification expiry/revocation, policy change or change in career state may make the snapshot stale for a future decision; it does not rewrite the original snapshot. A new snapshot is recorded through the existing controlled writer when reassessment is authorised.

No readiness algorithm may infer missing qualifications, treat allegations as findings, equate raw operational counts with merit, or convert incomplete evidence into an adverse conclusion. Missing or stale data produces an evidence-review/deferred state, not an invented failure.

### NPC agency and review cadence

NPC career reviews and responses are generated only through established simulation rules and authorised institutional processes. The system may schedule routine review points under a future approved policy, but this section sets no universal review interval, automatic application, notification deadline or numerical readiness score.

NPCs do not all apply for promotion automatically. Where an application or expression of interest is required, it is an in-world NPC action governed by the applicable rank policy, eligibility, career circumstances and NPC agency. Where the system uses a nomination or centrally initiated exercise, that route must be explicitly authorised and applied consistently. The user is the sole player; no additional human applicant, Board member or administrator is assumed.

### Display and audit boundary

A command-facing readiness view may show the NPC identity, current substantive rank, relevant service/time-in-rank facts, target-rank policy version, readiness state, outstanding verified requirements, source freshness and next authorised review action. Sensitive evidence is disclosed only to roles permitted under BP42. The view must distinguish clearly between a preliminary signal and a formal eligibility snapshot.

Retain the trigger, processing tick, policy version, source references, resulting state, reason, reviewer/authority where required, stale-data indicators and any resulting snapshot reference. Reuse the existing career history and eligibility snapshot records; do not create duplicate readiness, application, qualification, performance or promotion-decision ledgers.

### Ownership and boundary

BP05 owns rank requirements and post prerequisites; BP06 owns personnel and service source facts; BP32 owns qualifications and Academy outcomes; BP31 owns final conduct findings; BP33 owns authoritative HR review records; BP08 owns operational source records; BP37 governs simulation time; BP42 controls access; BP44 governs policy/version changes. BP07 coordinates readiness signals and consumes these sources without taking ownership of their underlying records.

This is a specification-level NPC career-management rule. It does not automatically apply for, shortlist, recommend, select or promote an NPC; it creates no new ledger, implementation claim or acceptance-status change and authorises no production Neon write.


## 39. Lateral movement, specialist pathways and career interruptions

### Career movement without promotion

BP07 distinguishes substantive-rank progression from other changes in an NPC officer's career. A lateral transfer, specialist pathway, temporary assignment, secondment, acting appointment, career break or return to duty must not be recorded as a substantive promotion unless an authorised substantive-rank decision has occurred.

The existing controlled transfer and appointment mechanisms remain authoritative. This section defines how BP07 interprets and coordinates those events; it does not create replacement transfer, posting, unit, leave or personnel ledgers.

### Lateral transfers

A lateral transfer moves an NPC officer between authorised posts, units, stations, functions or eligible assignments while preserving substantive rank unless a separate authorised rank decision is recorded.

- The source and destination, effective tick, authority, reason, applicable post requirements and handover status must be recorded through the existing BP05/BP08/BP06 mechanisms.
- A lateral move at the same substantive rank does not reset the time-in-rank clock.
- A transfer does not itself confer acting rank, specialist status, command authority, access or clearance.
- Destination post prerequisites must be verified by the owning BP before the transfer takes effect.
- If the destination cannot lawfully or operationally accept the officer, the transfer is deferred or rejected with a recorded reason; the source assignment is not silently closed.
- A transfer that includes a rank change must contain a separate authorised BP07 substantive-rank decision and transition. One event must not disguise the other.

Existing transfer proposal and acceptance evidence are reused. No parallel transfer writer or transfer history is introduced by this section.

### Specialist career pathways

Specialist pathways provide structured experience and development within the officer's substantive career. Examples may include investigations, intelligence, forensics, digital/cyber, roads policing, public order, safeguarding, training and leadership. The list is illustrative and does not establish new units or posts.

BP08 owns unit membership and deployment; BP05 owns authorised posts and their prerequisites; BP32 owns specialist learning, assessments and qualification validity. BP07 consumes verified career and qualification references to present the NPC's progression history.

A specialist assignment or qualification:
- does not automatically change substantive rank;
- does not guarantee promotion or a future vacancy;
- does not grant powers beyond the officer's separately authorised role;
- must have an effective period and the appropriate source authority;
- may be relevant to a target-rank criterion only where the published rank framework expressly says so.

Specialist designation must be removed or allowed to expire through its owning system when the underlying assignment or qualification ends. BP07 must not retain a stale designation as if it were a current appointment.

### Temporary assignments and secondments

Temporary assignment, secondment, attachment, temporary duty and acting appointment are distinct concepts and must retain their own authorised source records. A temporary assignment may change the officer's work location or duties without changing substantive rank or permanent post.

Every temporary arrangement must identify the NPC, source and host organisation/unit where applicable, scope, effective start and end ticks, authorising authority, reporting/supervision arrangements, return destination and any applicable restrictions. Extension requires a fresh or explicitly renewed authority under the relevant policy; expiry must not be silently extended.

Acting rank remains governed by the existing controlled acting-rank lifecycle. It does not become substantive rank through duration, repeated extensions, specialist work or the temporary assignment itself. An acting-post appointment is separately governed by BP05/BP08 and must not be inferred from an acting-rank record.

### Career breaks and interruptions

A career interruption may include approved leave, parental or caring leave, sickness absence, suspension, unpaid leave, secondment outside the service, or another formally recognised break. The authoritative personnel/absence system determines the NPC's actual service status and dates. BP07 references those records and does not create a competing leave or absence ledger.

The system must distinguish:
- an authorised interruption during continuing employment/service;
- a temporary restriction or suspension with a separately governed status;
- a transfer or secondment that preserves the underlying service relationship;
- resignation, dismissal, retirement or other termination, which ends the relevant career episode under BP06.

A career break must not be treated as termination unless the authorised BP06 process says so. Time-in-rank and service-credit treatment during each interruption is determined only by the applicable approved policy. BP07 must not assume that all leave counts, or that all interruptions pause or reset service. The applicable rule and policy version must be visible in any eligibility assessment. Under SW-POL-001, the interruption interval itself receives no automatic service credit; only separately verified and expressly approved service intervals may contribute.

A break does not erase prior substantive rank, completed qualifications, prior service or immutable career events. Expiry of a time-limited qualification during a break remains governed by BP32's validity rules; a break does not silently extend it.

### Return to duty and reintegration

On return, the owning personnel authority confirms the NPC's service status, fitness/administrative clearance where applicable, current post or destination, restrictions, qualification validity and any required refresher or reintegration steps. BP32 determines training and assessment outcomes; BP05/BP08 determine post and deployment suitability; BP06 records personnel status.

The return event must link to the prior interruption and preserve the full history. A return does not automatically restore a former post, specialist assignment, acting rank or operational authority. Those require current authorisation and verification. Where the NPC's prior post no longer exists or is unavailable, the competent authority records an appropriate placement decision without fabricating a promotion or demotion.

### NPC simulation and player boundary

All officers taking these career paths are NPCs. Transfers, specialist interest, temporary assignment requests where applicable, leave events, career interruptions and return-to-duty behaviour are generated through the established in-world institutional and NPC simulation rules. The user remains the sole player; no human applicant, employee or multiplayer role is created.

NPC actions, review dates and effective changes follow BP37 simulation time. No service accrues and no temporary appointment expires while the simulation clock is paused. Player intervention is possible only through an explicitly assigned in-game authority and must be recorded as an authorised event.

### Record integrity and ownership

Use the existing BP06 career episode/personnel records, BP07 immutable rank and career events, BP05 post/establishment records, BP08 unit/deployment records and BP32 qualification outcomes. Preserve source identifiers, effective ticks, authority, reason, policy version and links between related events. Corrections append authorised linked events; they do not overwrite history.

This section does not duplicate transfer, post, unit, leave, qualification or acting-rank systems. It does not alter the existing substantive-rank time-in-rank rule: a same-rank lateral move does not reset the clock; interruption credit remains policy-specific; acting-rank time does not count as substantive time-in-rank absent an explicit authorised rule.

This is a specification-level NPC career-lifecycle rule. It makes no new implementation or acceptance claim and authorises no production Neon write.


## 40. Career-ending events, closure and possible re-entry

### Governing principle

BP07 records the career consequences of an authorised career-ending event while the owning personnel, conduct, custody or other authority remains responsible for the underlying decision and source facts. A career-ending event closes the relevant NPC career episode only when the competent authority has made the effective decision and BP06's personnel lifecycle records that closure.

Retirement, resignation, dismissal, death, expiry of a fixed-term appointment where applicable, and other legally recognised termination routes are distinct event types. They must not be collapsed into a generic departure reason. A proposed, pending, appealed or stayed termination is not treated as effective termination unless the governing authority and policy expressly provide otherwise.

### Retirement

Retirement reuses the existing BP06/BP07 service and retirement lifecycle, including proposals 0053/0054 and their established acceptance evidence. BP07 must not create a second retirement ledger or duplicate the authoritative service-year calculation.

The retirement record must reference the NPC, career episode, applicable retirement basis and policy version, authority, decision and effective ticks, service calculation reference, notification and any authorised review. The existing Saltwater rule on retirement at the 35th service year remains governed by its approved BP05/BP06 policy and source calculation; BP07 consumes the authoritative result rather than recalculating it independently.

Retirement closes the active career episode at its authorised effective tick. It does not erase rank history, prior service, qualifications, commendations, findings or other immutable career events. Any post-retirement appointment, reserve status, consultancy, honorary designation or re-engagement requires a separate authorised record and must not silently reactivate the former career episode.

### Resignation

Resignation is an NPC-initiated departure request or notice where the applicable policy recognises that route. The simulation records the NPC's request, receipt, notice requirements, competent acceptance or acknowledgement where required, effective date, outstanding handover and property/access return processes owned by the relevant BPs.

A resignation request is not itself an effective career closure if notice, acceptance, investigation, statutory restriction or another required process remains outstanding. The competent authority's decision and effective tick govern closure. No NPC resignation is invented solely because a player has not interacted with that NPC.

### Dismissal and compulsory separation

Dismissal or other compulsory separation must be supported by a final decision from the competent authority under the applicable BP31/BP30 process, with any required appeal, review, stay or reinstatement status correctly represented. Pending allegations, intelligence, arrest, charge or investigation are not by themselves grounds for BP07 to close a career episode.

BP07 records the final decision reference, authority, effective tick, reason category and linked review status without duplicating the disciplinary or legal case record. If a decision is stayed, overturned or replaced, BP07 records the authorised corrective career event and preserves the original event and its history. No career record is silently erased or rewritten.

### Death in service

Where an NPC death is authoritatively recorded by the simulation's designated source, BP07 closes the active career episode using the verified event and effective tick. BP07 must not infer death from absence, inactivity, missing communications or an unverified report.

The death source and any required confirmation remain owned by the relevant world/personnel authority. BP07 records only the career consequence and source reference. Sensitive details are restricted according to BP42 and the applicable governance policy. Any memorial, recognition or family/next-of-kin process belongs to its owning institutional system and is not duplicated in the career ledger.

### Other career-ending events

Other routes may include fixed-term appointment expiry, lawful organisational separation, permanent incapacity determination or another approved termination category. Such a route is recognised only where the responsible BP and governing policy define it, with an authorised decision, reason, source record and effective tick. BP07 must not invent a termination ground or convert an administrative status change into dismissal.

### Finalisation and closure controls

Before closing a career episode, the controlled lifecycle must verify:
- the NPC and active career episode are correctly identified;
- the event type is supported by an authoritative source and current policy;
- the competent decision-maker and delegated authority are valid;
- decision, notice, review, stay and effective-tick conditions are satisfied;
- any linked post, unit, acting appointment and access changes are referred to their owning BPs;
- the closure is idempotent and cannot create duplicate termination events.

At the effective tick, the authorised BP06/BP07 lifecycle closes the active episode and records the reason and provenance. Substantive rank and post history remain immutable historical intervals; no active rank or post is represented beyond the career episode's effective end. BP08 membership/deployment, BP42 access and clearances, BP09 issued assets, BP32 training obligations and other linked states are ended or reviewed only by their respective owners. Career closure must not directly edit those systems. Proposal `0270_bp07_promotion_review_persistence.sql` also blocks an irreversible career-episode closure while a linked promotion review is filed, stayed or awaiting required owner acknowledgements. The gate is tested in disposable PostgreSQL; after review completion the closure writer remains the only authorised lifecycle path.

Any correction, reinstatement or reversal is a new authorised linked event. It preserves the original decision, effective period and audit trail. A correction must not manufacture continuous service where the competent authority has determined a break.

### Re-entry and re-employment

A former NPC officer may be considered for re-entry only if an approved BP05/BP06 recruitment or re-engagement route permits it. Re-entry is a new authorised career episode linked to the former NPC identity and prior episode; it is not reopening or overwriting the closed episode.

The competent authority must assess applicable age/entry limits, vetting, fitness, prior dismissal restrictions, service credit, qualifications, rank-entry rules and any waiting period under the policy in force at the time. BP07 does not presume that a former officer returns at their former substantive rank, retains former authority or automatically receives prior service credit. Any recognition of prior service, rank equivalence or qualification validity must be explicitly authorised and recorded by the owning BP.

A barred or restricted former officer cannot be re-entered through a routine career writer. Any lawful exception must cite the explicit policy, authority and reason. A new career episode must use the existing identity and naming standards; it must not create a duplicate NPC/personnel identity to evade history or restrictions.

### NPC simulation and player boundary

All affected officers and decision-makers are NPCs. Resignation requests, retirement choices where NPC choice applies, death events, review activity, re-entry interest and institutional decisions are simulated in-world under established NPC agency and governance rules. The user is the sole player and does not become an employee, applicant, next-of-kin actor, Board member or administrator by default.

The simulation clock governs effective ticks and notice/service periods. While paused, no career-ending event becomes effective merely through elapsed wall-clock time. An already-authorised event may be recorded with its valid simulation tick when the world advances; no retrospective date is fabricated.

### Ownership and record integrity

BP06 owns personnel episode opening/closure and service source facts; BP07 owns career-event coordination and immutable rank/career history; BP31 owns conduct findings and disciplinary decisions; BP30/BP44 own delegation, policy and change controls; BP05 owns establishment and entry/rank rules; BP08 owns unit/deployment state; BP32 owns qualification records; BP42 owns access/clearance; BP09 owns assets. Existing retirement proposals and successful tests are reused.

No duplicate retirement, resignation, dismissal, death, next-of-kin, asset-return, access-revocation or re-entry ledger is created by BP07. This section defines specification behaviour only; it does not claim that every termination route is implemented or tested, does not change acceptance status, and authorises no production Neon write.


## 41. Career records, access, correction and audit

### Authoritative career record

BP07 maintains the authoritative career-event and substantive-rank history within its defined ownership, reusing the existing BP06 personnel identity and career episode and the established immutable career records. It does not become the master store for every fact about an officer. Each fact remains authoritative in its owning division; BP07 stores the necessary source reference, decision context and effective-dated career consequence.

The career record must support a reliable chronology of recruitment/entry, service episodes, substantive rank, acting-rank references, authorised post/career transitions, eligibility snapshots, promotion decisions, lateral movement references, interruptions, retirement or other closure, and any authorised correction or review. It must distinguish current state from historical events and must never infer a current appointment merely because an old event exists.

### Minimum provenance

Every controlled career event or decision must retain, as applicable:
- stable NPC/personnel identity and career-episode reference;
- event type and stable event identifier;
- source authority, decision-maker or authorised system actor;
- legal/policy basis and exact policy version;
- reason category and concise decision rationale where required;
- effective simulation tick and recorded/processing tick;
- source record, evidence, exercise, decision and review references;
- prior event or superseded/corrected event reference;
- idempotency/source key and outcome;
- access classification and any restriction or retention rule.

Fields not applicable to a particular event are explicitly absent rather than populated with invented values. Corrections and reversals append linked events; they do not erase the original record or falsify its original effective period.

### Access and confidentiality

Access is role- and purpose-based under BP42. A user or NPC role may read only the fields required for its authorised duty. Command access does not imply unrestricted access to confidential personnel, health, family, conduct, vetting, intelligence or third-party information.

The system distinguishes:
- the NPC officer's own permitted career summary;
- line-supervisor and command views limited to legitimate management purposes;
- HR/personnel and authorised career-administration views;
- Board of Promotions evidence packs limited to the current exercise and lawful criteria;
- independent review/audit access;
- restricted source material retained only by its owning division.

The player is the sole human player. NPC self-service views, acknowledgements or representations are simulated in-world capabilities, not additional human accounts. Player visibility is determined by the player's assigned in-game role and BP42 permissions; being the player does not automatically grant unrestricted access to all NPC records.

Board members see only the candidate evidence needed for the exercise. They must not browse unrelated personal history or other candidates' confidential information. Audit and oversight roles receive the minimum information necessary to verify authority, process and record integrity.

### NPC correction and representation

Where an NPC is entitled under the applicable policy to inspect or challenge a factual career record, the system simulates notice and the NPC's response through the established in-world process. The response is recorded with its simulation tick, source and outcome. It is not a human-player form or multiplayer workflow.

A correction request does not itself alter the authoritative record. It is routed to the division that owns the disputed fact:
- personnel identity, service and episode facts to BP06;
- rank and career-event facts to BP07;
- post and establishment facts to BP05;
- unit and deployment facts to BP08;
- training and qualification outcomes to BP32;
- conduct findings to BP31;
- formal HR performance-review facts to BP33;
- access and clearance facts to BP42.

The owning authority verifies the source, records an authorised correction or reasoned refusal, and preserves the original value/event and correction history. BP07 then consumes the corrected source and, where necessary, records a new eligibility snapshot or linked career event. It must not silently edit another division's data or change a final Board decision without an authorised review/remedy.

### Auditability and monitoring

Career-record reads, exports, changes, correction requests, decision actions and privileged access must be auditable in accordance with BP42/BP44. Audit records should identify actor/role, action, target record, purpose or authority where required, simulation/recorded tick, outcome and correlation reference. Sensitive values should not be copied unnecessarily into general logs.

Audit controls must detect or make reviewable:
- unauthorised or unusual access to NPC career records;
- attempted direct mutation or deletion of immutable history;
- duplicate or conflicting event submissions;
- career events without a valid authority or policy reference;
- inconsistent effective dates or overlapping substantive-rank intervals;
- stale source evidence used in a current decision;
- access retained after a career episode or appointment ends;
- unexplained differences between source-owner records and BP07 projections.

Monitoring does not itself decide misconduct or alter a career record. Alerts are referred to the authorised governance/security process. Audit retention and review intervals are defined by BP30/BP42/BP44, not invented here.

### Retention, export and disclosure

Retention, archival, disclosure, redaction and lawful deletion rules are set by the competent records-governance authority under BP30/BP42/BP44 and applicable policy. Immutable career history is not a licence to retain every underlying sensitive source document indefinitely. BP07 retains only its required career facts and references; source divisions retain their own evidence under their retention schedules.

Any authorised export must be scoped, purpose-bound, access-controlled and logged. It must preserve stable identifiers, provenance, policy versions and effective ticks while applying necessary redactions. A career summary or export is a view of authoritative records, not a new master record. No external publication of NPC personnel information is permitted merely because it exists in the simulation.

### Integrity and ownership boundary

BP07 reuses the existing immutable career-event and rank-assignment mechanisms, eligibility snapshots and promotion decision references. It must not create duplicate personnel, performance, discipline, qualification, unit, post, access or audit ledgers. BP06 remains owner of personnel identity and career episode status; BP42 owns permissions and access enforcement; BP44 governs change control; the source divisions remain authoritative for their own facts.

Any schema, permission, retention or audit implementation change must follow the established BP44 process and relevant acceptance tests. This section defines the required behaviour only; it does not claim that every access view, correction workflow, export or monitoring control is implemented or tested. No acceptance status is changed and no production Neon write is authorised.


## 42. Cross-blueprint interfaces and ownership boundaries

### Interface contract

BP07 is the career-lifecycle coordination authority for the career facts and decisions explicitly assigned to it. It is not a general personnel database, command authority, training system, operational deployment system or policy owner. Each connected blueprint remains authoritative for its own records and exposes only the approved facts or commands BP07 needs.

Every interface must define:
- owning blueprint and authoritative record;
- stable identifier and relationship key;
- permitted read/write direction and authorised caller;
- event or query purpose;
- effective simulation tick and recorded tick where relevant;
- source policy/version and authority reference;
- validation, idempotency and error behaviour;
- access classification under BP42;
- correction, reversal and audit responsibility;
- acceptance evidence and dependency status.

A reference to another blueprint is not permission for BP07 to write into it. BP07 may request an authorised operation through that blueprint's controlled interface, consume its verified result, or record a link to its source event. It must not bypass the owner's rules with direct table mutation.

### Core ownership map

| Blueprint / owner | Authoritative responsibility | BP07 interaction |
|---|---|---|
| BP01 — foundational governance/identity context | Foundational simulation and institutional identity rules | Consume stable institutional/NPC identifiers and governing context; do not create duplicate identities |
| BP02 — operational geography | Geographic and address/property source data | Consume location references only where a career assignment requires them |
| BP03 — population/person records | NPC/person identity and population source | Link career episodes to the existing NPC identity; never create a duplicate person |
| BP04 — naming and property-world records | Naming registry and property/address records | Consume validated names and location references; do not own address/property data |
| BP05 — ranks, posts and establishment | Rank catalogue, rank definitions, authorised posts, establishment and appointment prerequisites | Consume rank/post rules; request authorised post appointment or establishment checks; do not define establishment |
| BP06 — personnel and service lifecycle | Personnel identity linkage, recruitment/service episodes, personnel status and service facts | Coordinate career episode and service transitions using existing authoritative records; do not duplicate personnel history |
| BP07 — career system | Career events, substantive-rank history, acting-rank references, promotion exercises/decisions, eligibility snapshots and career projections within its approved scope | Own only these career responsibilities |
| BP08 — units and deployment | Unit membership, operational assignment and deployment | Consume verified operational history; request unit/deployment changes through BP08 |
| BP09 — assets and facilities | Issued assets, facilities and asset accountability | Notify/request end-of-career asset reconciliation; never close asset records directly |
| BP30 — policy/governance instruments | Policy authority, delegation, review and governance instruments as assigned | Consume valid policy/delegation; submit policy questions and review references; no self-authorised policy changes |
| BP31 — professional standards/conduct | Conduct cases, findings and disciplinary outcomes | Consume final authorised findings and decisions only; never store duplicate conduct cases |
| BP32 — training and Academy | Training delivery, assessment and qualification records/validity | Consume verified outcomes and qualification status; never issue or amend certificates |
| BP33 — HR/performance records | Authoritative HR review/performance records within its remit | Consume permitted final verified evidence; do not create duplicate appraisal records |
| BP37 — simulation time | Simulation clock, ticks, pause/resume and time progression | Use authoritative simulation ticks; never advance time or expire career events independently |
| BP42 — access and security | Roles, permissions, clearance and access enforcement | Request controlled access changes; never grant or revoke access directly |
| BP44 — configuration/change control | Versioned configuration, change approval, release and audit governance | Follow approved change/version controls; do not silently change live career rules |

For blueprint identifiers not described above, BP07 must use the current BP01–BP44 registry and the owning blueprint's approved interface contract. This section does not infer ownership from a division's number or invent responsibilities for unverified blueprints.

### Event-driven coordination

Where supported by the owning blueprint, BP07 consumes versioned, idempotent domain events rather than polling or copying entire source ledgers. Relevant event families include:
- personnel entry, service-state change and career-episode closure from BP06;
- rank/post catalogue or establishment change from BP05;
- approved post appointment, transfer or unit-membership result from BP05/BP08;
- final conduct finding or review outcome from BP31;
- qualification achieved, expired, suspended or revoked from BP32;
- verified HR performance-review outcome from BP33;
- policy publication, delegation change or review result from BP30/BP44;
- simulation pause/resume and tick progression from BP37;
- permission/access decision from BP42.

These are interface examples, not a claim that every event publisher or subscriber is already implemented. The owning blueprint defines its event schema and publication guarantees. BP07 records the source event identifier and handles replay idempotently. Duplicate delivery must not create duplicate career transitions; out-of-order or stale events must be rejected, quarantined or reconciled under the owner's documented rules.

### Command and write boundaries

BP07 may write only to its approved career-owned records through controlled, authorised writers. It may issue a request to another blueprint only where that blueprint exposes a documented command and the caller has the necessary authority. Cross-blueprint operations that must succeed together require an explicitly designed transaction/orchestration contract; BP07 must not pretend that independent writes are atomic.

Examples:
- promotion approval is recorded by BP07; substantive rank transition uses the controlled BP07 career writer; bundled post appointment is separately authorised through BP05 and operationally reflected by BP08;
- transfer/career move is coordinated with BP05/BP06/BP08; BP07 does not directly rewrite a unit roster or post assignment;
- qualification verification is read from BP32; BP07 cannot create, renew or revoke it;
- dismissal is sourced from the competent BP31/BP30 process; BP07 records its career consequence only after final authority and effective conditions are verified;
- career closure triggers referrals to BP08/BP09/BP32/BP42 owners; it does not directly terminate deployments, reclaim assets, invalidate qualifications or revoke access.

If one dependent operation fails, the system records the partial outcome and a recoverable reconciliation task under the relevant owner. It must not silently report the entire cross-blueprint transition as complete.

### Failure, reconciliation and version compatibility

Each interface defines timeout/retry, duplicate-event, stale-version, missing-reference and partial-failure behaviour. Retries are safe only where the command is idempotent. Failed source-owner operations remain pending with a correlation reference and responsible owner; BP07 must not manufacture success or bypass the dependency.

When a source policy or schema version changes, BP07 follows the owner's compatibility and migration notice. Existing historical career events retain the version under which they were made. A new policy does not rewrite historical outcomes. Material incompatibility blocks affected new decisions until an approved migration or transition rule is available.

Reconciliation compares BP07's projections with authoritative source records and repairs only BP07-owned derived views through controlled rebuild/replay. Source facts are corrected by their owners. Reconciliation must not reopen completed audits or repeat already-passing acceptance tests without a specific defect or changed requirement.

### NPC and sole-player boundary

All personnel, officers, candidates, Board members, supervisors, assessors and administrators represented by these interfaces are NPCs. Interface events describe in-world simulation actors and institutional processes, not separate human users or multiplayer participants. The user is the sole player. Player access and command actions remain limited to the authority assigned to the player's current in-game role and enforced by BP42.

NPC behaviour, effective dates, retries that depend on world events and institutional progression follow BP37 simulation time. A paused simulation does not advance NPC career progression or expire appointments merely because wall-clock time passes.

### Verification and governance

Each BP07 interface must be traceable to the relevant owner contract, schema/version, controlled command, permission grant and targeted acceptance test. Test evidence must identify the exact disposable workflow/run and tested scope; a targeted pass must not be represented as a full end-to-end workflow pass. Production Neon changes remain subject to the user's explicit approval after the upload/import size is stated in MB.

This section is an ownership and interface specification, not evidence that all interfaces are implemented. It creates no duplicate ledgers, makes no blanket completion claim for the other blueprints, changes no acceptance status and authorises no production Neon write.


## 43. Operational scenarios, acceptance criteria and test strategy

### Test and evidence principles

BP07 acceptance is assessed against the existing BP07 acceptance-criteria register and its 44-scenario traceability matrix. The scenario count is not an acceptance-criteria denominator and must not be used to calculate a completion percentage. Existing passing implementation evidence is reused at its proven scope; tests are not rerun merely to produce newer timestamps or duplicate evidence.

Every test record must identify the criterion, scenario, source/target component, exact migration/proposal or code version, disposable database/workflow run, step and result. A targeted test pass proves only the behaviour it exercised. A workflow that later fails or is cancelled for an unrelated division does not become a full-workflow pass. No test is marked passed from specification text, a code review alone or an unexecuted test file.

### Required operational scenario families

The acceptance suite must cover the following end-to-end families when the relevant components are implemented. Existing passing evidence is reused where explicitly identified; remaining scenarios are future test requirements, not claims of current implementation.

1. **Career entry and continuity:** NPC identity linkage, recruitment/service episode, probationary progression, establishment and initial substantive rank; reject duplicate identity or overlapping active episode.
2. **Substantive rank integrity:** effective-dated rank transitions, immutable history, one valid substantive rank at a time, authorised promotion writer, exact replay idempotency and conflicting replay rejection.
3. **Acting rank:** controlled finite appointment, eligibility and authority validation, no overlap, extension requiring fresh authority, automatic end-of-window projection behaviour, explicit expiry event and no conversion to substantive rank.
4. **Eligibility snapshots:** policy/version-bound criteria and evidence, immutable snapshot, exact replay, conflicting replay rejection, no side effects on rank/post/vacancy/promotion state.
5. **Promotion exercise governance:** cohort and policy lock, NPC candidate evidence, Board composition/quorum/conflict/recusal, final approval authority, recorded reasons and no unauthorised decision.
6. **Comparative selection:** mandatory gates separated from merit, only pre-published criteria, no invented scoring or quota, reasoned candidate outcomes and controlled handling of unresolved ties.
7. **Review and appeal:** eligible NPC review request, independent reviewer, permitted grounds/remedies, stays and corrected outcomes linked to but not overwriting the original decision.
8. **Notification and effective transition:** confidential individual notification, revalidation before effective tick, paused-clock behaviour, atomic BP07-owned rank transition, separate post appointment and safe replay.
9. **Performance and qualification evidence:** source ownership, final/verified evidence only, contextual fairness, qualification expiry/revocation and no duplicate BP32/BP33/BP31 ledgers.
10. **Readiness and career movement:** readiness signals do not promote or reserve vacancies; lateral movement preserves substantive rank/time-in-rank; specialist/temporary assignments remain separate; interruption credit follows approved policy.
11. **Career closure and re-entry:** retirement/resignation/dismissal/death source validation, stay/review handling, immutable closure, dependent BP08/BP09/BP32/BP42 referrals and new linked episode for authorised re-entry.
12. **Security, audit and interfaces:** role-based access, restricted evidence packs, append-only corrections, audit of reads/exports/privileged actions, source-owner boundaries, idempotent event delivery, partial-failure reconciliation and version compatibility.
13. **NPC-only simulation:** all officers, candidates, Board members, assessors and administrators are NPCs; no extra human-player accounts; player actions are limited to the assigned in-game role; NPC progression and deadlines stop when simulation time is paused.

### Existing implementation evidence to reuse

The following evidence remains valid only for its demonstrated scope:

- **Acting-rank controlled appointment:** proposal `0117_bp07_controlled_npc_acting_rank_appointment.sql`; targeted acceptance passed at workflow `47416358107`, step 19. Reuse the existing test and workflow path. The workflow's later BP04 activity is not a separate BP07 failure or proof of all BP07 scenarios.
- **Acting-rank extension guard:** commit `076b40519cad4f6f1387aebb482a5c0f9750daa2`; reuse its existing guard and acceptance coverage.
- **Acting-rank test correction:** commit `a171acc1ed96ca5469b86e1b2e34086038db37e5`; do not recreate the same test correction.
- **Eligibility snapshot:** proposal `0118_bp07_policy_neutral_eligibility_snapshot.sql`; targeted acceptance passed at workflow `47418718029`, step 19. Reuse the existing acceptance file and workflow. The overall workflow was later cancelled at an unrelated BP04 20,000-name step; do not report it as a complete workflow pass.
- **Career continuity:** reuse `tests/pkg001/bp06_service_career_continuity_acceptance.sql` and the existing disposable PostgreSQL workflow rather than creating a duplicate continuity suite.
- **Prior-service credit:** proposal `0269_bp07_independent_service_credit_authority_guard.sql` guards the existing append-only writer with exact-scope BP30 approval and independent verifier attestation. `tests/pkg001/bp07_service_credit_authority_acceptance.sql` proves the positive path, missing/revoked/expired BP30 rejection, verifier/proposer/approver/subject separation, self-approval rejection and overlapping credit/exclusion conflict detection. PKG-001 disposable PostgreSQL run [48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038) passed. The test runs after the disposable world tick advances so the expired approval is rejected by the actual writer.
- **Promotion review and handover:** proposal `0270_bp07_promotion_review_persistence.sql` reuses the existing BP42-protected confidential panel-record ledger and BP30 exact-scope authority for durable review filing, stay, determination and six-owner acknowledgement. The same proposal blocks career closure while a review/stay/handover is open and prevents approval under a tied eligibility snapshot. PKG-001 disposable run [48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038) passed the tie-deferral, review, closure-gate and owner-handover steps. BP41 in-game notices and recipient acknowledgements are tested by governance job [147870947892](https://github.com/Joshuaogri/saltwater/actions/runs/48177394003/job/147870947892). Durable BP41 provider receipts and a transactional delivery-to-review/cross-owner outbox remain Partial.
- **Criterion register:** `docs/implementation/BP07-criterion-evidence-register-2026-12-08.md` decomposes the 13 §43 operational families into 73 explicit criteria and links each to evidence. The 44 CAREER scenario rows remain separate and are not used as the criterion denominator.
- **Retirement:** reuse existing proposals `0053`/`0054` and positive-path workflow `46269484012` for their proven scope; do not create another retirement lifecycle or duplicate its tests.

The existing workflow `.github/workflows/pkg001-disposable-postgres.yml` remains the disposable validation route for the relevant BP07 proposals. Extend it only for a genuinely new criterion or changed behaviour, and keep tests focused so unrelated BP04/BP06 work does not obscure BP07 results.

### Acceptance rules

A criterion is **Verified** only when:
- the implementation exists in the authoritative repository path and is on the approved `main` branch;
- the relevant controlled writer/interface and permission boundary are present;
- positive, negative, replay/idempotency and immutability cases are tested where applicable;
- the exact targeted disposable test passes against the current code/migration version;
- cross-blueprint dependencies are tested or explicitly recorded as outstanding;
- evidence is linked to the criterion and exact run/step.

A criterion is **Partial** when only part of the behaviour is implemented or only a narrower targeted path has passed. It is **Not evidenced** when there is no adequate implementation/test evidence. Specification completeness alone does not change these states.

Do not infer a global BP07 percentage from the 44 scenario rows, section count, number of commits or number of tests. Report verified/partial/not-evidenced counts only from the authoritative acceptance-criteria denominator, with the denominator and evidence date stated. Do not reopen already verified criteria unless a code change, failed regression, changed policy or identified defect affects them.

### Release and production boundary

All development acceptance tests use disposable PostgreSQL environments. No production Neon schema/data write, migration application, import or upload is authorised by this section. Before any later production upload/import, state the exact estimated size in MB and obtain the user's explicit approval. The current QA/release-candidate evidence is recorded in `docs/implementation/BP07-release-candidate-manifest-2026-12-08.md`. It is explicitly NOT RELEASED: the normalized register has 64/73 Verified, 9 Partial and 0 Not evidenced; durable provider-receipt persistence and the remaining dependency/reconciliation gates are open. Release readiness still requires all mandatory acceptance criteria, cross-blueprint dependencies, rollback/recovery plan and BP44 change approval to be satisfied.

This section defines the test strategy and future acceptance requirements. It does not mark any new criterion verified, claim that all 44 scenarios pass, change BP07 completion status or authorise a production Neon write.

## 44. Release governance, migration controls, rollback and handover

BP07 release is a controlled, evidence-led transition from specification and disposable implementation to an authorised operational release. This section defines BP07's release obligations; BP44 remains the authority for repository-wide configuration, change approval, release records and rollback governance. BP38/BP39 remain authoritative for persistence, backup and recovery mechanisms, BP42 for access/security, BP37 for simulation time, and each source blueprint for its own data and interfaces.

### Release gates

A BP07 release candidate must have:
1. A frozen release scope identifying the exact BP07 requirements, code paths, migration files, dependent blueprint interfaces and intentionally deferred functionality.
2. A criterion-to-implementation-to-test evidence map using the authoritative BP07 acceptance catalogue. Specification sections, commit count, scenario rows and workflow completion alone are not acceptance evidence.
3. A clean, reproducible disposable PostgreSQL validation against the exact candidate commit and migration order. Targeted tests must report their own outcome separately from unrelated workflow jobs.
4. Reviewed dependency compatibility for BP05, BP06, BP08, BP30, BP31, BP32, BP33, BP37, BP38/BP39, BP42 and BP44 as applicable. An unavailable dependency is an explicit release blocker or documented non-production limitation, never an assumed success.
5. A security and permissions review covering controlled writers, role grants, immutable records, idempotency, audit, confidential evidence and NPC/player boundaries.
6. A release manifest, operator procedure, backup/recovery reference, rollback decision path, known limitations and named in-world NPC authority/responsibility assignments.
7. BP44 change approval and any separately required user approval for a production Neon write/import.

### Migration and deployment controls

- Use only the canonical repository migration mechanism and immutable, ordered migration identifiers. Never edit an already-applied production migration to change its meaning; issue a forward corrective migration under BP44.
- Validate migration dependencies, preconditions, postconditions, transaction boundaries, locks, expected row impact and repeat/recovery behaviour in disposable environments before release.
- Do not mix unrelated blueprint migrations merely to make a release appear complete. Preserve ownership and isolate BP07 changes from unrelated BP04/BP06 work.
- Record the exact source commit, migration list/checksums, schema version before and after, environment, execution identity, start/end simulation or operational timestamps as applicable, result and any exception.
- Apply least-privilege deployment credentials. Runtime command roles must not inherit migration-owner privileges. No public access to restricted career or Board records.
- Production deployment is a separate authorised operation. This specification and a successful disposable test do not authorise a production write.

### Backup, rollback and recovery

Before any production migration or import, the responsible persistence authority must confirm a usable, appropriately scoped backup/recovery point and a tested restoration route. Record the recovery point identifier, creation time, scope, retention and restoration owner.

Prefer a forward-fix or reversible, additive migration where safe. Do not promise that destructive DDL or data transformations can be reversed by simply rolling back a transaction after commit. For each migration, classify rollback as transaction rollback, compensating migration, restore-and-reconcile, or not safely reversible; state the trigger, authority, data-loss window and dependent-system consequences.

If a release fails:
- stop further rollout and prevent duplicate/replayed commands from creating additional career events;
- preserve logs, migration state, idempotency references and the exact failing step;
- determine whether the database change committed and whether dependent systems observed its events;
- invoke the BP44-approved recovery path with the persistence owner; do not manually delete or rewrite immutable career history;
- reconcile dependent BP05/BP06/BP08/BP32/BP42 state through each owning interface;
- verify restored schema/data and career invariants before resuming; and
- record the incident, corrective action and any required re-acceptance.

A rollback must not silently erase a valid career decision, rewrite historical policy, duplicate a service/rank event or leave a dependent blueprint falsely reporting success.

### Controlled rollout and operational readiness

Use a staged rollout appropriate to the release risk: isolated disposable validation, release-candidate review, authorised non-production deployment where available, then a separately approved production window. A canary or limited cohort may be used only where the data model and policy permit it; never expose a subset of NPCs to inconsistent promotion rules or policy versions.

Before enabling a BP07 capability, confirm operator/NPC role permissions, source-owner availability, event monitoring, reconciliation procedures, support/escalation ownership, simulation pause behaviour and a safe disable/suspend control. Promotion exercises must retain their locked policy versions and consistent cohort treatment throughout rollout.

The release handover must identify:
- delivered and deferred capabilities;
- exact commits and migrations;
- verified acceptance criteria and their evidence;
- partial/not-evidenced criteria and known limitations;
- cross-blueprint dependencies and owners;
- backup/recovery and rollback instructions;
- monitoring, incident and reconciliation responsibilities; and
- the authority and conditions for resuming a paused or failed release.

All officers, Board members, candidates, assessors, operators and other institutional roles remain NPCs. The user is the sole player; player-facing controls are limited to the authority assigned to the user's in-game role. No additional human accounts or multiplayer approval workflow is implied.

### Production data and approval boundary

The planned BP01–BP05 data upload/import remains deferred until the agreed end-of-build release point. BP07 work must not trigger an early Neon import or create a second Neon project. Before each proposed production Neon upload/import, provide the estimated size in MB for that specific upload, identify its contents and target, and obtain explicit user approval. If the estimate is unavailable or materially changes, do not write; recalculate and seek approval again.

### Section 44 completion boundary

This section completes BP07's specification sequence through release governance and handover requirements. It does not claim that BP07 is fully implemented, fully tested, release-ready, or approved for production. No production Neon write, migration, import or upload is authorised by this section. Existing passing evidence remains scoped to the exact behaviour it tested; no already-verified criterion is reopened without a relevant change or defect.
