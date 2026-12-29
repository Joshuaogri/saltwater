> **Policy supersession — SW-CANON-003 (2026-12-17):** Earlier population-cap recruitment tests in this traceability record are historical and superseded. CAREER-035 is updated below to use current uncapped BP06 disposable evidence. Other dated workflow results remain historical evidence for their own criteria.

# BP-07 Career System — CAREER-001–044 Traceability

**Snapshot:** 2026-12-08  
**Authority:** Original active BP-07 Career System specification.  
**Branch:** `main`  
**Scope:** Evidence reconciliation only. No production Neon write, migration or import.

## Status key

- **Verified:** a named existing acceptance assertion directly demonstrates the scenario.
- **Partial:** a relevant primitive or adjacent integration is tested, but the complete scenario is not.
- **Not evidenced:** no sufficient direct acceptance evidence was identified in the existing source/workflow records inspected for this snapshot.

The 44 numbered scenarios are the BP-07 acceptance catalogue. These counts are not an acceptance-criteria denominator and must not be converted into a division completion percentage.

## Scenario traceability

| ID | Scenario | Status | Existing evidence / remaining proof |
|---|---|---|---|
| CAREER-001 | Start recruit from valid BP-06 identity | **Verified** | `bp06_npc_recruit_progression_acceptance.sql`: recruit dossier, shared career episode and supervisor link; disposable workflow [47405336649](https://github.com/Joshuaogri/saltwater/actions/runs/47405336649), step 17. |
| CAREER-002 | Start without personnel identity | **Verified** | Extended `bp06_npc_recruit_progression_acceptance.sql` to call the controlled BP06 NPC recruitment writer with a non-existent BP03 person identity and valid supervisor/authorising NPC context. It proves the writer rejects the request before creating any personnel dossier, career episode or simulation event. Full PKG-001 run [47793108077](https://github.com/Joshuaogri/saltwater/actions/runs/47793108077) passed.
| CAREER-003 | Appointment without authorised establishment | **Verified** | Extended `bp06_npc_recruit_progression_acceptance.sql` to attempt a substantive appointment for a fully eligible NPC against a post ID absent from BP05's authorised establishment. The controlled BP07 writer rejects with `unknown authorised post` before creating a career-post appointment, BP08 unit membership or simulation event. Full PKG-001 run [47793636618](https://github.com/Joshuaogri/saltwater/actions/runs/47793636618) passed.
| CAREER-004 | Recruit access/powers | **Verified** | Extended `bp06_npc_recruit_progression_acceptance.sql` to prove a recruit NPC has no individual BP42 principal, active session or direct permission grant; a non-existent session returns no matching grants. This preserves the single-player/NPC Director model instead of inventing per-NPC login identities. Full PKG-001 run [47794055620](https://github.com/Joshuaogri/saltwater/actions/runs/47794055620) passed.
| CAREER-005 | Probation while simulation paused | **Verified** | Extended `bp06_npc_recruit_progression_acceptance.sql` to derive probation elapsed ticks from the BP37 world tick and the probation-review event. Pausing the runtime freezes the tick and elapsed probation count, and the career-stage writer rejects confirmation while paused. After resume, elapsed ticks advance one tick at a time and progression can continue. Full PKG-001 run [47794928876](https://github.com/Joshuaogri/saltwater/actions/runs/47794928876) passed.
| CAREER-006 | Complete probation with required reviews | **Verified** | Proposal `0218_bp07_npc_probation_review_gate.sql` adds an append-only, evidence-referenced probation review recorded by the NPC Director and a gate on probationary-to-established transition. Acceptance proves confirmation is rejected without a review and succeeds only after the review record is committed. Full PKG-001 run [47795720399](https://github.com/Joshuaogri/saltwater/actions/runs/47795720399) passed.
| CAREER-007 | Probation duration passes without assessment | **Verified** | The integrated acceptance advances two active BP37 simulation ticks after probation begins, records no probation review, and proves the career remains probationary with no `probation_confirmed` event. Elapsed simulation time alone cannot confirm probation. This test duration is a temporal challenge, not a newly invented probation policy length. Full PKG-001 run [47795720399](https://github.com/Joshuaogri/saltwater/actions/runs/47795720399) passed.
| CAREER-008 | Promotion without vacancy; bundled post appointment without vacancy | **Verified** | Proposal 0238 records explicit manual Board decisions. PKG-001 disposable run [48011638905](https://github.com/Joshuaogri/saltwater/actions/runs/48011638905), step 52, approves a rank-only promotion while preserving the incumbent's occupied post, and proves a bundled appointment cannot claim that occupied post. The separate BP05 post-appointment guard remains authoritative for vacant-post requirements. |
| CAREER-009 | Eligibility without selection | **Verified** | Proposal 0118 adds immutable policy-versioned NPC evidence snapshots. The existing disposable continuity acceptance proves create/exact replay, conflicting replay rejection, unchanged substantive rank/post/vacancy and no promotion-decision event. Targeted step 19 passed in workflow [47418718029](https://github.com/Joshuaogri/saltwater/actions/runs/47418718029); later workflow cancellation occurred at the unrelated BP04 20,000-name step. |
| CAREER-010 | Approved promotion has future effective date | **Verified** | Proposal 0238 records a manual Board approval against the immutable eligibility snapshot, closes the prior substantive rank at the approved future tick, appends the target rank at that tick, and proves the current-rank reader switches only when the clock reaches it. PKG-001 disposable run [48011638905](https://github.com/Joshuaogri/saltwater/actions/runs/48011638905), step 52 passed. |
| CAREER-011 | Lateral transfer | **Verified** | Controlled NPC post transfer acceptance [46621229550](https://github.com/Joshuaogri/saltwater/actions/runs/46621229550): same career/personnel, different authorised post, rank preserved, unit membership handover and exact replay. |
| CAREER-012 | Acting appointment begins | **Verified** | Controlled finite NPC acting-rank writer records authority, decision, scope, delegated-authority reference and effective interval; substantive rank remains unchanged. Disposable acceptance passed in workflow [47416358107](https://github.com/Joshuaogri/saltwater/actions/runs/47416358107). |
| CAREER-013 | Acting appointment expires | **Verified** | Acting-rank projection expires at the committed end tick; explicit expiry event is append-only and replay-safe; substantive rank is restored in current projection. Workflow [47416358107](https://github.com/Joshuaogri/saltwater/actions/runs/47416358107) passed. |
| CAREER-014 | Acting extension lacks approval | **Verified** | A consecutive same-rank interval reusing the prior authority or decision reference is rejected; a conflicting replay is also rejected. Disposable acceptance passed in workflow [47416358107](https://github.com/Joshuaogri/saltwater/actions/runs/47416358107). |
| CAREER-015 | Mandatory qualification missing/expired | **Verified** | The BP06/BP32 live-tick acceptance directly exercises the BP07 authorised Investigator-post appointment writer: a published, verified specialist award is valid through its expiry tick and blocks a new Investigator appointment on the following tick. Full PKG-001 run [47792735846](https://github.com/Joshuaogri/saltwater/actions/runs/47792735846) passed.
| CAREER-016 | Pending allegation | **Verified** | BP31 disposable acceptance records a pending complaint and allegation, proves no final finding or downstream finding reference exists, confirms BP06 conduct-outcome reader returns zero rows, and proves BP06 service plus BP07 career/rank/post histories remain unchanged. Full BP05 disposable workflow [47817144090](https://github.com/Joshuaogri/saltwater/actions/runs/47817144090), step 15 passed. |
| CAREER-017 | Final finding affects eligibility | **Verified** | The BP07 eligibility snapshot writer now requires every current BP31 final finding/overturn outcome to be included as a professional_standards_final_finding evidence criterion with outcome not_assessed. Omission is rejected; the original immutable snapshot retains its earlier outcome and a later snapshot records the overturned current outcome. This forces Board consideration without inventing an automatic promotion bar. PKG-001 disposable workflow [47965237503](https://github.com/Joshuaogri/saltwater/actions/runs/47965237503), step 83 passed. |
| CAREER-018 | Finding overturned | **Verified** | BP31 disposable acceptance records an independent authorised overturn, proves exact replay is idempotent, confirms the BP06 current conduct-outcome reader and downstream reference switch to the replacement outcome, preserves the original final finding unchanged, and rejects mutation of the overturn ledger. Full BP05 disposable workflow [47817144090](https://github.com/Joshuaogri/saltwater/actions/runs/47817144090), step 15 passed. |
| CAREER-019 | Service reaches 35 years | **Verified** | Exact-boundary service projection and coordinated retirement writer; positive-path disposable acceptance [46269484012](https://github.com/Joshuaogri/saltwater/actions/runs/46269484012). |
| CAREER-020 | Age 35, service below 35 years | **Verified** | Disposable acceptance creates a confirmed synthetic birth-date claim making the NPC age 35 at the test calendar year while service is below 35 years, attempts mandatory retirement, and proves the writer rejects without changing active service/career state or adding an event. Full BP05 disposable workflow [47817144090](https://github.com/Joshuaogri/saltwater/actions/runs/47817144090), step 36 passed. |
| CAREER-021 | Formal Chief appointment before 35 service years | **Verified** | BP07 retirement positive-path acceptance explicitly anchors the formal Chief post and Chief term at the canonical service engagement's tick-zero commencement (zero completed service years), then exercises the same incumbent through the exact 35th service-year retirement boundary. Full BP05 disposable workflow [47817790760](https://github.com/Joshuaogri/saltwater/actions/runs/47817790760), step 36 passed. |
| CAREER-022 | Acting Chief only | **Verified** | BP05 acting-command acceptance attempts an acting appointment against the canonical Chief post and proves the database rejects it with the dedicated formal Chief selection-procedure guard; no acting appointment row is created. Chief succession cannot be obtained through acting-only command. Full BP05 disposable workflow [47818355673](https://github.com/Joshuaogri/saltwater/actions/runs/47818355673), step 9 passed. |
| CAREER-023 | Chief five-year term and one valid renewal | **Verified** | The BP05 runtime/database E2E asserts the initial Chief term ends on the exact fifth BP37 calendar anniversary and a player-approved renewal creates a contiguous second term for the same incumbent. BP05 disposable workflow [47960305965](https://github.com/Joshuaogri/saltwater/actions/runs/47960305965) passed. |
| CAREER-024 | Chief attempts third term | **Verified** | A concurrency-safe guard locks the canonical Chief post and rejects any third term for the same incumbent after two terms. The revised database E2E preserves one player-approved renewal, then attempts a third term directly and asserts the database rejects it. BP05 disposable workflow [47960305965](https://github.com/Joshuaogri/saltwater/actions/runs/47960305965) passed. |
| CAREER-025 | Chief tenure ends before 35 service years | **Verified** | The revised runtime/database E2E serves one player-approved renewal, rejects a third term, records the player's rejection of further renewal at the second term's final tick, opens succession at the exact ten-year boundary, excludes the capped incumbent from the new shortlist, and proves the career and BP06 service remain active while the Chief post is vacant. BP05 disposable workflow [47961584639](https://github.com/Joshuaogri/saltwater/actions/runs/47961584639) passed. |
| CAREER-026 | Chief tenure ends after 35 service years | **Verified** | The same exact-boundary retirement writer retires the Police Chief; positive-path disposable acceptance [46269484012](https://github.com/Joshuaogri/saltwater/actions/runs/46269484012). |
| CAREER-027 | Approved service calculation correction | **Verified** | The BP05 retirement runtime/database E2E captures a resolved baseline, records an authorised erroneous credit decision, proves the service-year reader holds as unresolved, reverses the decision with provenance, and proves the same completed-service-years and 35th-anniversary projection are deterministically restored. BP05 disposable workflow [47961584639](https://github.com/Joshuaogri/saltwater/actions/runs/47961584639), step 38 passed. |
| CAREER-028 | Duplicate service-credit event | **Verified** | Proposal 0054 append-only decision ledger; positive-path fixture proves exact replay, conflict detection and reversal in [46269484012](https://github.com/Joshuaogri/saltwater/actions/runs/46269484012). |
| CAREER-029 | Resignation | **Verified** | BP07 proposal `0235_bp07_authoritative_career_closure_and_reentry.sql` closes an NPC career only from the corrected authoritative BP06 `separated` service event, preserves the old episode, closes BP08 membership and releases its occupied post. Exact replay is tested in `bp06_service_career_continuity_acceptance.sql`. PKG-001 disposable workflow [47961089818](https://github.com/Joshuaogri/saltwater/actions/runs/47961089818) passed. |
| CAREER-030 | Re-entry after separation | **Verified** | The same proposal creates a new recruit-stage episode after an authorised BP06 rehire, retaining the same person/personnel identity but not restoring the prior rank or post. The integrated PKG-001 acceptance proves episode 2 is active and has no inherited rank/post assignment. PKG-001 workflow [47961089818](https://github.com/Joshuaogri/saltwater/actions/runs/47961089818) passed. |
| CAREER-031 | Death in service | **Verified** | After BP06 records the terminal `deceased` service event and BP03 records canonical death, the BP07 closure writer ends the active career episode while retaining the canonical person/personnel and career history. Integrated PKG-001 acceptance [47961089818](https://github.com/Joshuaogri/saltwater/actions/runs/47961089818) passed. |
| CAREER-032 | Player declines promotion | **Verified** | The authenticated player-session command records an idempotent decline against the bound officer's active career. The acceptance proves the career remains active, rank and post are unchanged, no adverse inference is recorded, and the decision ledger cannot be written directly by game roles. BP05 disposable run [48013361337](https://github.com/Joshuaogri/saltwater/actions/runs/48013361337), step 54 passed. |
| CAREER-033 | NPC career trigger while game paused | **Verified** | The integrated probation test pauses BP37, attempts NPC career progression, and proves the writer rejects while paused with no stage change, no confirmation event and no elapsed-tick advance. Full PKG-001 run [47795720399](https://github.com/Joshuaogri/saltwater/actions/runs/47795720399) passed.
| CAREER-034 | Policy changes during open promotion | **Verified** | The eligibility snapshot is immutable and carries policy version v1. A Board decision attempting to use v2 is rejected; a valid decision must remain bound to v1 or the candidate must be reassessed under a new snapshot. PKG-001 disposable run [48011638905](https://github.com/Joshuaogri/saltwater/actions/runs/48011638905), step 52 passed. |
| CAREER-035 | Recruitment remains valid above 10,000 living people | **Verified** | `bp06_uncapped_population_acceptance.sql` proves a valid police-service appointment takes the canonical distinct living-person count from 10,000 to 10,001, preserves the personnel/service engagement/event records, and confirms account/role creation does not mint another person or permit an orphan identity. BP43 disposable PostgreSQL run [52544811553](https://github.com/Joshuaogri/saltwater/actions/runs/52544811553), step 10 passed. |
| CAREER-036 | Rank differs from position | **Verified** | `bp07_npc_rank_transition_acceptance.sql` captures the current authorised position appointment, performs the immutable substantive-rank transition, and proves the same appointment identity/post/position remains unchanged; position rank-range eligibility is independently enforced on appointment. BP05 disposable workflow [47957242263](https://github.com/Joshuaogri/saltwater/actions/runs/47957242263), step 48 passed. |
| CAREER-037 | Acting title conflicts with clearance | **Verified** | `bp06_service_career_continuity_acceptance.sql` snapshots the complete JSON rows of BP42 permission grants and principal-role assignments before an acting-rank appointment and proves both remain unchanged afterward. PKG-001 run [47956113366](https://github.com/Joshuaogri/saltwater/actions/runs/47956113366), step 13 passed. This proves the tested grant/role boundary, not every conceivable external clearance mechanism. |
| CAREER-038 | Rebuild projection from events | **Verified** | `career_current_rank` and `career_current_post` are ordinary views over immutable rank/post history, not mutable cached projections; every read recomputes from the source ledgers. The integrated acceptance asserts both are views with the correct source dependencies and that repeated reads at the same effective tick return identical rank/post projections after transfer and abolition. BP05 disposable workflow [47962659759](https://github.com/Joshuaogri/saltwater/actions/runs/47962659759), step 50 passed. |
| CAREER-039 | Unauthorised panel-record access | **Verified** | Proposal 0237 stores confidential panel evidence separately from career history. Direct game-role table reads are revoked; the BP42 session reader permits a matching session grant, denies a player session without a grant, and audits both allowed and denied attempts. PKG-001 disposable workflow [47965237503](https://github.com/Joshuaogri/saltwater/actions/runs/47965237503), step 83 passed. |
| CAREER-040 | Out-of-order career event | **Verified** | `bp06_service_career_continuity_acceptance.sql` inserts a late historical rank event with an earlier effective tick, proves it remains in append-only career history, and proves current substantive-rank and post projections do not regress. PKG-001 run [47956113366](https://github.com/Joshuaogri/saltwater/actions/runs/47956113366), step 13 passed. |
| CAREER-041 | Specialist move without promotion | **Verified** | `bp07_npc_post_transfer_acceptance.sql` transfers the same NPC career from Patrol to Traffic (the BP07 specialist-pathway example of roads policing), preserves the substantive rank, records the new authorised post/effective tick, and proves BP08 membership handover plus exact replay. BP05 disposable workflow [47957242263](https://github.com/Joshuaogri/saltwater/actions/runs/47957242263), step 50 passed. Scope: this verifies the roads-policing assignment pathway; it does not claim a separate specialist qualification is required or that every specialist discipline is implemented. |
| CAREER-042 | Occupied position abolished | **Verified** | Proposal `0236_bp07_controlled_occupied_post_abolition.sql` reuses the controlled transfer/vacate writer to move the incumbent into a same-position vacancy before abolishing the vacated post. Acceptance proves career and substantive rank continuity, BP08 membership handover, exact replay and rejection of a new appointment to the abolished post. BP05 disposable workflow [47962659759](https://github.com/Joshuaogri/saltwater/actions/runs/47962659759), step 50 passed. |
| CAREER-043 | Break and re-entry | **Verified** | Integrated BP06/BP07 acceptance proves separation, a genuine service break, authorised rehire, a new linked career episode, and no automatic restoration of prior rank, post or service credit. The new episode has no service-credit decision; prior service can only be counted after a separate explicit adjudication, and the reader remains guarded rather than inferring credit. PKG-001 disposable workflow [47963458087](https://github.com/Joshuaogri/saltwater/actions/runs/47963458087), step 27 passed. |
| CAREER-044 | Player views own career | **Verified** | Proposal `0219_bp07_player_own_career_reader.sql` adds a command-only SECURITY DEFINER reader that resolves the active single-player identity binding and returns only that person's career episodes, current substantive rank and current authorised post. `bp07_player_own_career_read_acceptance.sql` proves the bound player's career is returned, no other person's career is exposed, unbound identities are rejected, and grants are scoped. BP05 disposable workflow [47958805158](https://github.com/Joshuaogri/saltwater/actions/runs/47958805158), step 53 passed. |

## Reconciliation summary

- BP05 disposable PostgreSQL workflow [47818355673](https://github.com/Joshuaogri/saltwater/actions/runs/47818355673): full workflow passed. CAREER-022 acting-only Chief appointment rejection passed in the positive-path NPC succession/acting-command acceptance, step 9.


- BP05 disposable PostgreSQL workflow [47817790760](https://github.com/Joshuaogri/saltwater/actions/runs/47817790760): full workflow passed. CAREER-021 explicit formal-Chief-at-service-start assertion passed inside step 36; all subsequent BP05 runtime/database, post lifecycle, staffing and readiness steps also passed.


- BP05 disposable PostgreSQL workflow [47817144090](https://github.com/Joshuaogri/saltwater/actions/runs/47817144090): full workflow passed. Step 36 verifies age 35 with fewer than 35 years of service does not trigger retirement; step 37 verifies the coordinated BP06/BP07 mandatory-retirement contract; step 52 verifies Patrol staffing/supervision/resources while correctly keeping dispatch blocked until approved qualification policy exists. BP31 acceptance step 15 also passed.


- PKG-001 disposable PostgreSQL workflow [47792735846](https://github.com/Joshuaogri/saltwater/actions/runs/47792735846): full workflow passed; CAREER-015 verified specialist-qualification expiry blocks BP07 Investigator-post appointment after the inclusive expiry tick.
- PKG-001 disposable PostgreSQL workflow [47956113366](https://github.com/Joshuaogri/saltwater/actions/runs/47956113366): full workflow passed. The BP06 service/career continuity step verifies CAREER-037's BP42 grant/role invariance and CAREER-040's out-of-order event projection boundary; the former BP06 population-cap step is historical and superseded; current CAREER-035 uncapped admission is verified by BP43 disposable PostgreSQL run [52544811553](https://github.com/Joshuaogri/saltwater/actions/runs/52544811553), step 10.
- PKG-001 disposable PostgreSQL workflow [47795720399](https://github.com/Joshuaogri/saltwater/actions/runs/47795720399): full workflow passed; CAREER-033 paused BP37 state rejects NPC career progression without side effects.


- PKG-001 disposable PostgreSQL workflow [47795720399](https://github.com/Joshuaogri/saltwater/actions/runs/47795720399): full workflow passed; CAREER-006 evidence-referenced probation review gate and CAREER-007 no-automatic-confirmation-after-elapsed-ticks assertions passed.


- PKG-001 disposable PostgreSQL workflow [47794928876](https://github.com/Joshuaogri/saltwater/actions/runs/47794928876): full workflow passed; CAREER-005 BP37 paused-clock probation elapsed-time freeze and progression denial assertions passed.


- PKG-001 disposable PostgreSQL workflow [47794055620](https://github.com/Joshuaogri/saltwater/actions/runs/47794055620): full workflow passed; CAREER-004 recruit NPC individual-principal/session/permission denial assertions passed.


- PKG-001 disposable PostgreSQL workflow [47793636618](https://github.com/Joshuaogri/saltwater/actions/runs/47793636618): full workflow passed; CAREER-003 unauthorised-establishment rejection and no-partial-appointment assertions passed.


- PKG-001 disposable PostgreSQL workflow [47793108077](https://github.com/Joshuaogri/saltwater/actions/runs/47793108077): full workflow passed; CAREER-002 missing-canonical-person rejection and no-partial-record assertions passed.


| Status | Scenarios |
|---|---:|
| Verified | 44 |
| Partial | 0 |
| Not evidenced | 0 |
| Total | 44 |

**No completion percentage is assigned.** The 44 scenarios are test cases, not an independently normalised acceptance-criteria denominator.

## Next work, in dependency order

1. CAREER-008–010 and CAREER-034: promotion case/decision lifecycle after the open policy choices in BP-07 section 18 are resolved. Do not invent scoring, panel composition, minimum service or promotion quotas.
2. CAREER-027–028 and CAREER-043: complete service-credit calculation policy before applying unresolved intervals to service totals. The existing ledger is persistence, not a policy engine.
3. CAREER-029–031: separation, death-in-service and re-entry with BP06/BP33 ownership preserved.
4. CAREER-017, CAREER-027, CAREER-038–039 and CAREER-042–043: final-finding eligibility integration, service recalculation, deterministic projection rebuild, confidential panel access, occupied-position abolition and break/re-entry policy.

Existing successful work is retained. No production Neon change was made by this reconciliation.

- BP05 disposable PostgreSQL workflow [47958805158](https://github.com/Joshuaogri/saltwater/actions/runs/47958805158): full workflow passed. Step 53 verifies CAREER-044's authenticated single-player own-career read and cross-person confidentiality boundary.

- BP05 disposable PostgreSQL workflow [47957242263](https://github.com/Joshuaogri/saltwater/actions/runs/47957242263): full workflow passed. Step 48 verifies CAREER-036 rank/position independence; steps 44–52 also passed Chief succession/renewal, paused-clock lifecycle, concurrent appointment, post vacating/transfer, BP08 membership handover and supervisory-readiness integration.


## Acting-rank lifecycle evidence — 2026-12-04

Proposal `0117_bp07_controlled_npc_acting_rank_appointment.sql` adds controlled finite acting-rank appointment and expiry on the existing immutable `career_rank_assignment` and `career_event` records. It records authority, decision, scope, delegated-authority reference and reason; preserves a separate substantive-rank projection; prevents overlapping acting intervals; and requires fresh authority and decision references for a consecutive acting extension. Expiry is derived from the effective interval and an explicit replay-safe `acting_ended` event is appended when processed.

The extended disposable acceptance in `tests/pkg001/bp06_service_career_continuity_acceptance.sql` passed in workflow [47416358107](https://github.com/Joshuaogri/saltwater/actions/runs/47416358107). It verifies appointment, exact replay, substantive-rank preservation, rejection of an extension reusing prior authority/decision, expiry, restoration and permission boundaries.

**Scope limitation:** this verified slice implements acting *rank* for NPC personnel. Acting-post appointment, player-controlled acting appointments, operational delegated-power enforcement and automated expiry scheduling remain separate integration work; recording a delegated-authority reference does not grant BP42 access or operational powers.


## Promotion dependency reconciliation — 2026-12-04

The existing authoritative boundaries have been checked before extending promotion logic:

- **BP-05:** owns the nine-rank institutional catalogue, rank order, position definitions, authorised posts and authority framework. BP-07 must consume those definitions; it must not add a second rank ladder. The existing BP07 rank/position guard validates substantive rank against the target position at the appointment's effective tick.
- **BP-06:** owns personnel identity and service engagement. The tested service-availability and personnel qualification-reference bridge is not a promotion decision engine.
- **BP-32:** owns training outcomes and verified qualification validity. Its specification explicitly says BP-32 supplies evidence to BP-07 but does not promote or decide career outcomes. The BP06 qualification acceptance proves verified versus unverified evidence affects a controlled operational post appointment; it does not prove a BP07 promotion assessment.
- **BP-07 existing primitives:** proposal 0047 supplies effective-tick post occupancy and sequential vacancy; proposal 0090 supplies immutable substantive-rank closure and effective rank projections. The rank-transition acceptance demonstrates a future-effective rank boundary, but the fixture appends the next rank directly as a test fixture. It is not an approved promotion workflow.

### Promotion scenarios — correct evidence boundary

- **CAREER-008:** partial, not complete. Existing post occupancy guards prove a post cannot be double-filled and that a successor can take a vacated post. BP07 section 18 still leaves open whether every promotion requires a vacant post; no promotion-specific vacancy policy is inferred.
- **CAREER-009:** not evidenced. There is no complete versioned eligibility assessment/case writer proving that eligibility is only a snapshot and cannot itself promote or appoint.
- **CAREER-010:** partial. Effective-dated rank closure and current-rank projection are tested, but there is no controlled promotion approval writer connecting decision authority, criteria version, approved effective date and future rank transition.
- **CAREER-034:** not evidenced. No versioned promotion case policy-transition workflow was found.

### Policy blockers retained (no assumptions added)

1. Minimum service/time-in-rank by rank.
2. ~~Whether every promotion requires a vacant authorised post.~~ **Resolved by user-approved BP07 section 23:** promotion alone does not require a vacancy; a bundled post appointment does where BP05 rules require one.
3. Examination/practical assessment formats, panel composition, scoring and tie-break.
4. Appeal/review windows, effects and whether a transition is paused.
5. Mandatory course/qualification matrix by rank/post and competency threshold (BP-32 source policy).
6. Permitted performance evidence and weighting.

No promotion scoring, time threshold, quota, panel composition or vacancy rule was invented. The vacancy relationship is resolved by user-approved BP07 section 23. BP07 section 24 now specifies a policy-neutral eligibility snapshot contract for CAREER-009. Proposal 0118 and the disposable acceptance fixture are implemented; targeted CAREER-009 acceptance passed in workflow 47418718029. Rank-only promotion remains independent of post vacancy, while any bundled post appointment is validated separately. Rank-only promotion remains independent of post vacancy, while any bundled post appointment is validated separately. Other unresolved promotion policies remain open.


## CAREER-009 implementation — 2026-12-04

Proposal `0118_bp07_policy_neutral_eligibility_snapshot.sql` adds an immutable NPC eligibility evidence snapshot and controlled writer. It consumes the existing BP05 rank catalogue and BP06 personnel/career identity, records the exact supplied policy-version reference and criterion outcomes/evidence, and does not infer an overall eligible/ineligible result. It creates no promotion decision, rank transition, post appointment, vacancy reservation, access or authority grant. Snapshot table access is not granted to ordinary command/read-only roles; the controlled writer is command-only. Exact replay returns the original snapshot; conflicting replay is rejected.

The existing disposable BP06 service/career continuity fixture now exercises snapshot creation, exact replay, conflicting replay rejection, unchanged substantive rank/post/vacancy state and absence of a promotion-decision event. Workflow integration applies proposal 0118 before the fixture. The targeted acceptance step passed in workflow [47418718029](https://github.com/Joshuaogri/saltwater/actions/runs/47418718029), step 19. The overall workflow was later cancelled at the unrelated BP04 20,000-name step; this does not invalidate the completed targeted CAREER-009 step. CAREER-009 is Verified for the NPC evidence-only scope. No production Neon write.


**Validation note:** the first disposable run (47418470824) stopped while applying proposal 0118 because its initial guarded JSON-array validation expression was syntactically invalid. The proposal was corrected on `main` in commit `302c970` by separating type and length checks and validating evidence arrays only after confirming their type. That failed run predates the correction; CAREER-009 is not marked Verified. A corrected run subsequently passed the targeted CAREER-009 acceptance step (workflow 47418718029, step 19); the later cancellation was at an unrelated BP04 step.


## User-approved promotion authority — 2026-12-04

The user has confirmed that the **Board of Promotions is the final approving authority for ordinary officers' substantive-rank promotions**. CAREER-010's approval path must therefore require an attributable Board decision/reference and the applicable governing authority/policy version. Eligibility snapshots, panel assessments and recommendations are not final approval. This decision does not define Board membership, quorum, voting, conflict handling, appeals/reviews or delegated exceptions; those remain open and must not be assumed. The other unresolved promotion policy inputs (minimum service/time-in-rank, qualification thresholds, examinations/practicals, panel composition, scoring/tie-break, quotas, appeal/review effects and permitted performance evidence) remain blockers. No implementation or production Neon write is authorised by recording this policy decision alone.


## User-approved Board chair — 2026-12-04

The user has specified that the Board of Promotions is chaired by the **next-ranked eligible officer**. Apply the authoritative BP-05 substantive-rank hierarchy to identify the rank immediately below the Police Chief, then select an eligible officer at that rank as chair. This chairing rule does not displace the Board's final approval authority. Selection among multiple eligible officers at that rank, and any temporary chair arrangement if none is eligible, remain unspecified; no fallback has been invented. No implementation or production Neon write is authorised by this governance decision alone.


## User-approved minimum time-in-rank standard — 2026-12-04

The user requested the recommended standard and accepted the proposed BP07 default: **24 full months in the current substantive rank** before promotion eligibility. The measure uses BP37 simulation time and the effective-dated substantive-rank assignment. Acting-rank time does not count as time in the acting rank; a lateral move preserving substantive rank does not reset the period; a substantive promotion resets it at its effective tick; and paused simulation time does not accrue.

This is an eligibility floor, not an entitlement or guarantee. Other published criteria and the Board of Promotions' final approval remain mandatory. A rank-specific policy may set a longer period; reducing the default or granting an exception requires an explicit, versioned, authorised and auditable policy. Service-credit treatment for breaks, suspension and prior service remains with the applicable policy and is not inferred here. The user authorised the manual promotion implementation. These acceptance runs use disposable PostgreSQL only; no production Neon write or deployment is claimed.


## Recommended promotion qualification standard — 2026-12-04

The BP07 default is that promotion eligibility requires all mandatory, verified and current qualifications/competencies mapped to the target substantive rank in a version-controlled BP05/BP32-owned matrix. Rank-entry requirements are distinct from post/unit/specialist requirements: a rank-only promotion is not blocked by a qualification required solely for an optional post; a bundled post appointment must satisfy that post's requirements. BP32 owns training, assessment and qualification validity; BP07 consumes verified outcomes without duplicating training records. Expired, revoked, missing or unverified mandatory evidence blocks the affected pathway unless the competent policy owner approves an explicit versioned equivalency/exception. No universal exam, score, course or practical format is invented. This is a policy/specification standard, not implementation evidence; no acceptance scenario is marked verified and no production Neon write is authorised.


## Academy-owned promotion assessment decision — 2026-12-04

The user confirmed that promotion examinations and practical assessments will be conducted through the Saltwater Police Academy. BP07 records the Academy as the delivery/assessment route, with BP32 retaining authoritative training and verified qualification outcomes. The Academy assesses; BP07 consumes evidence for eligibility and promotion workflow; the Board of Promotions remains final approving authority. A rank matrix determines which written knowledge, practical competency and leadership/judgement components apply. Not every rank is assumed to require every component. Formats, syllabi, scores, pass marks, attempt limits, remediation and validity remain with the Academy/BP32 policy owner and are not invented here. No implementation or acceptance status is claimed; no production Neon write.


## Board of Promotions decision procedure — 2026-12-04

BP07 now defines a controlled Board decision sequence: define exercise and policy versions; establish candidate pool from authoritative BP06/BP07 records; compile verified eligibility, career and Academy/BP32 evidence; provide procedural fairness; deliberate against published criteria; separately validate any bundled post appointment under BP05; record reasons and decision provenance; then use the controlled BP07 career transition for any approved rank change. Eligibility is not entitlement. Comparative merit must be reasoned where competitive. No numeric weighting, quota, tie-break, board size, quorum, voting method, appeal authority or deadline has been invented. The previously approved chair rule is preserved. This is specification only; no scenario status or implementation claim changes and no production Neon write is authorised.


## Board composition and governance standard — 2026-12-04

Adopted BP07 default: five voting members including the previously approved chair (eligible serving officer at substantive rank immediately below Police Chief); four additional experienced serving officers appointed under BP30 with balanced command/operational/professional expertise, ordinarily substantive rank at or above the target rank. Non-voting secretary and non-voting specialist advisers support process. Voting appointments use staggered three-year terms, renewable once consecutively. Candidate supervisors/sponsors/mentors and materially conflicted persons do not vote on that case; recusals are recorded and removed from case quorum. Quorum is three unconflicted voters including an eligible chair. Decisions are simple majority; chair has no casting vote; tie means no approval and deferral/reconsideration. No proxy voting. Chair conflicts require another eligible officer at the same substantive-rank threshold; if unavailable, defer. Independent process review sits outside the original panel under BP30. BP30 must formalise appointment/delegation and review instruments. No implementation or acceptance status is claimed; no production Neon write.


## Promotion decision review and appeal safeguards — 2026-12-04

BP07 now defines candidate standing; six limited review grounds (material procedural error, policy misapplication, material factual/evidential error, bias/conflict, unsupported/unreasoned outcome, and genuinely new material evidence); independent reviewer separation from the original Board; confidential outcome notices and reasoned decisions; proportionate access to own evidence with third-party/privacy redaction; review procedure and remedies (uphold, correct non-merits record error, remit to a fresh Board, or substitute only where BP30 expressly delegates); non-interference with BP05 vacancy/post, BP06/BP07 immutable history, BP32 qualification records or BP42 authority; anti-retaliation and audit safeguards. BP30 must still define reviewer/delegation, filing periods, extensions, stays, target times and escalation before operational use. No implementation or acceptance status is claimed; no production Neon write.


## Promotion notification and effective career transition — 2026-12-04

BP07 now specifies the end-to-end contract for authoritative decision recording, confidential candidate notification, pre-effective revalidation, explicit BP37 effective ticks, controlled substantive-rank history transition, separate BP05 post appointment, append-only correction/reversal, role-based access and idempotency. Existing career-event/rank-assignment history is reused; no duplicate promotion ledger is introduced. Notification is not rank authority; Board approval alone does not mutate rank; effective rank changes occur only through the controlled BP07 transition after conditions are revalidated. Cross-blueprint pay/access/clearance/deployment effects remain with their owning BPs. Specification only: implementation and acceptance are not claimed; no production Neon write.


## Promotion performance evidence and assessment standard — 2026-12-04

BP07 section 35 now defines evidence quality, authoritative source ownership, role-contextual fairness, prohibited inputs, candidate correction safeguards and the Board's decision boundary. It reuses BP06 personnel/career history, BP08/operational source records, BP31 final conduct findings, BP32/Academy verified outcomes, BP33 formal HR performance-review records where authoritative, and verified recognition from its issuing source. BP07 stores references and decision context, not duplicate operational, training, discipline or appraisal ledgers. Raw activity counts, untested intelligence, pending allegations, popularity and protected/private characteristics are excluded. No universal performance score, weighting, indicator set or review frequency is invented. Specification only: no implementation or acceptance status changes; no production Neon write.


## Policy changes during an active promotion exercise — 2026-12-04

BP07 section 36 establishes policy-version locking at promotion-exercise opening; consistent cohort-wide treatment; prospective application of ordinary changes; pause/cancel/restart controls for material or invalidated policies; preservation of original evidence and decisions; and authoritative-source correction without rewriting snapshots. It explicitly applies to an NPC-only simulation: all candidates, Board members, assessors and administrators are NPCs; notices, representations and review requests are simulated in-world events; NPC progression and responses obey simulation-time rules; the user is the sole player and does not become an assumed candidate or Board member. BP30/BP44 own policy change authority, BP32 owns qualification validity, BP05 owns rank/post rules and BP06 owns personnel corrections. Specification only; no implementation or acceptance status changes; no production Neon write.


## NPC promotion competition and comparative selection — 2026-12-04

BP07 section 37 defines non-competitive, competitive and deferred exercise models; requires the exercise model, cohort, policy versions and any authorised capacity to be set before assessment; separates mandatory eligibility gates from comparative merit; and prohibits invented scores, weights, quotas, bell curves, forced distributions and ad hoc tie-breaks. Where candidates are indistinguishable and no pre-published tie rule exists, the decision is deferred rather than resolved by hidden preference or automatic seniority. It confirms all candidates and Board members are NPCs, NPC activity follows simulation-time and agency rules, and the user is the sole player with only explicitly assigned in-game authority. It reuses authoritative BP06/BP08/BP31/BP32/BP33 records without duplicate ledgers. Specification only; no implementation or acceptance status changes; no production Neon write.


## NPC promotion readiness and consideration triggers — 2026-12-04

BP07 section 38 defines non-decisional NPC career-readiness states and permitted triggers, separating preliminary signals from formal eligibility snapshots and Board approval. It reuses existing career history, BP07's immutable policy-bound eligibility snapshot mechanism and authoritative BP05/BP06/BP08/BP31/BP32/BP33 records. It prevents automatic applications, shortlisting, selection, promotion, vacancy reservation, pay/authority changes or rank-history writes from readiness signals. Missing/stale evidence is flagged for review rather than inferred as failure; acting rank does not substitute for substantive time-in-rank absent explicit policy; paused simulation time does not accrue service or expire deadlines. NPC career actions follow simulation rules; the user remains the sole player. Specification only; no implementation or acceptance status changes; no production Neon write.


## Lateral movement, specialist pathways and career interruptions — 2026-12-04

BP07 section 39 distinguishes substantive promotion from lateral transfer, specialist pathways, temporary assignments/secondments, acting appointments, career interruptions and return to duty. It reuses existing BP06/BP07 career and transfer history, BP05 post/establishment authority, BP08 unit/deployment records and BP32 qualification outcomes; no duplicate transfer, leave, unit, post or qualification ledger is created. Same-rank lateral movement does not reset substantive time-in-rank. Career-break service credit is policy-specific and must not be inferred; a break is not termination unless BP06 records an authorised termination. Acting rank remains separate from substantive rank and acting-post appointment. NPC career events follow simulation-time rules, and the user remains the sole player. Specification only; no implementation or acceptance status changes; no production Neon write.


## Career-ending events, closure and possible re-entry — 2026-12-04

BP07 section 40 distinguishes retirement, resignation, dismissal/compulsory separation, verified death in service and other policy-authorised career-ending events. It reuses the existing BP06/BP07 retirement lifecycle and proposals 0053/0054 rather than creating duplicate records. Career closure requires an authoritative source, competent authority, valid effective tick and satisfied review/stay conditions; allegations, inactivity or unverified reports cannot terminate an NPC career. Closure preserves immutable rank/career history and delegates unit, access, assets, qualifications and other linked-state changes to BP08/BP42/BP09/BP32 and their owners. Re-entry, where permitted, opens a new linked career episode under BP05/BP06 rules; former rank, authority or service credit is not automatically restored. All affected persons and decision-makers are NPCs; the user is the sole player; event timing follows simulation time. Specification only: no claim that all routes are implemented or tested, no acceptance status change and no production Neon write.


## Career records, access, correction and audit — 2026-12-04

BP07 section 41 defines authoritative career chronology and minimum provenance while preserving source ownership across BP05/BP06/BP08/BP31/BP32/BP33/BP42. It requires role- and purpose-based access, restricted Board evidence packs, NPC-only simulated self-service/correction representations, source-owner correction workflows and append-only correction history. Audit covers reads, exports, privileged access, changes and decision actions without unnecessarily copying sensitive values. Retention, disclosure, archival and access enforcement remain with BP30/BP42/BP44 and source owners. The user remains the sole human player; player access is limited to assigned in-game permissions. Specification only: no claim that all controls are implemented or tested, no acceptance status change and no production Neon write.


## Cross-blueprint interfaces and ownership boundaries — 2026-12-04

BP07 section 42 defines explicit owner contracts, read/write boundaries, event provenance, idempotency, partial-failure handling, version compatibility and reconciliation across connected blueprints. It identifies core responsibilities for BP01–BP09 and BP30/BP31/BP32/BP33/BP37/BP42/BP44, and requires use of the current BP01–BP44 registry rather than guessing ownership for unverified divisions. BP07 writes only its career-owned records; other owners retain authority over personnel, posts, units, conduct, qualifications, HR, time, access, assets and policy. Cross-blueprint operations must not be misrepresented as atomic or complete when a dependent step fails. All actors are NPCs; the user is the sole player; player actions remain role-authorised. Specification only; no claim that interfaces are implemented, no acceptance status change and no production Neon write.


## Operational scenarios, acceptance criteria and test strategy — 2026-12-04

BP07 section 43 defines the scenario families and evidence standard for acceptance without treating the 44 scenario rows as an acceptance denominator. It explicitly reuses existing evidence: proposal 0117 acting-rank targeted pass (workflow 47416358107 step 19), extension guard commit 076b405, test correction commit a171acc, proposal 0118 eligibility-snapshot targeted pass (workflow 47418718029 step 19), existing continuity acceptance test and retirement proposals 0053/0054 with workflow 46269484012. It preserves the limitation that the 0117/0118 workflows were not full end-to-end passes due to later unrelated BP04 activity. Future coverage includes promotion governance, comparative selection, review, notifications, career movement/closure, interfaces/security and NPC-only paused-time behaviour. Acceptance status changes only with criterion-linked implementation and exact targeted test evidence. No tests were rerun, no acceptance status changed and no production Neon write was made or authorised.


## Release governance, migration controls and handover — 2026-12-04
BP07 section 44 records the release boundary and operational handover requirements: criterion-linked release gates; exact-commit disposable validation; dependency and permission review; immutable ordered migrations and forward corrections; deployment identity and manifest; backup/recovery confirmation; rollback classification and dependent-system reconciliation; staged rollout; monitoring/escalation ownership; and a release handover identifying verified, partial and not-evidenced criteria. BP44 remains the repository-wide change/release authority, BP38/BP39 own persistence and recovery, BP42 owns access/security, BP37 owns simulation time, and source BPs retain their records and interfaces. The planned BP01–BP05 Neon upload remains deferred until the agreed end-of-build point. Each production Neon upload/import requires its own MB estimate and explicit user approval; this section authorises no production write. Section 44 closes the BP07 specification sequence only: it does not claim implementation completeness, full acceptance, release readiness or production approval. Existing passing evidence remains limited to its demonstrated scope; no tests were rerun and no acceptance statuses changed.


### CAREER-002 closeout — 2026-12-07

CAREER-002 is **Verified** at the BP06/BP07 recruit-intake boundary. The controlled NPC recruitment writer is given a non-existent BP03 person identity while the simulation, supervisor and NPC authorising context are valid. It rejects with the missing canonical identity error before creating any personnel, career or appointment-event record. Full PKG-001 disposable PostgreSQL run [47793108077](https://github.com/Joshuaogri/saltwater/actions/runs/47793108077) passed. No Neon writes were made.


### CAREER-003 closeout — 2026-12-07

CAREER-003 is **Verified** at the BP05/BP07/BP08 appointment boundary. A fully eligible NPC with an established career and substantive rank is deliberately offered a post ID that is absent from BP05's authorised establishment. The controlled BP07 writer rejects before writing the appointment event; the test confirms no career-post appointment or BP08 unit membership is created. Full PKG-001 disposable PostgreSQL run [47793636618](https://github.com/Joshuaogri/saltwater/actions/runs/47793636618) passed. No Neon writes were made.


### CAREER-004 closeout — 2026-12-07

CAREER-004 is **Verified** at the NPC/BP42 access boundary. The recruit remains a game NPC under NPC Director control and receives no individual authenticated principal, session or direct BP42 permission grant. The BP42 grant reader returns no grants for an unverified/non-existent session. Full PKG-001 disposable PostgreSQL run [47794055620](https://github.com/Joshuaogri/saltwater/actions/runs/47794055620) passed. No Neon writes were made.


### CAREER-005 closeout — 2026-12-07

CAREER-005 is **Verified** at the BP37/BP07 tick boundary. The acceptance derives elapsed probation ticks from the probation-review event and authoritative world tick, pauses the runtime using BP37's paused state, and proves the elapsed count and career stage do not advance. A confirmation attempt is rejected while paused; after resumption, one-tick-at-a-time clock advancement increases elapsed probation ticks and normal progression resumes. Full PKG-001 disposable PostgreSQL run [47794928876](https://github.com/Joshuaogri/saltwater/actions/runs/47794928876) passed. No Neon writes were made.


### CAREER-006/007 closeout — 2026-12-07

CAREER-006 and CAREER-007 are **Verified** at the BP37/BP07 probation boundary. The new append-only NPC Director review record requires an evidence reference, reason, source reference and current simulation tick; a trigger blocks probationary-to-established transitions unless the latest review confirms completion. The acceptance also advances two active simulation ticks without recording a review and proves elapsed time alone does not confirm probation. Two ticks are used only as a test challenge, not as a policy-defined probation duration. Full PKG-001 disposable PostgreSQL run [47795720399](https://github.com/Joshuaogri/saltwater/actions/runs/47795720399) passed. No Neon writes were made.


### CAREER-015 and CAREER-033 closeout — 2026-12-07

CAREER-015 and CAREER-033 are **Verified** using existing integrated acceptance evidence. CAREER-015 reuses the BP32 approved award publication and BP06 effective-tick qualification reader, then proves the BP07 Investigator-post appointment writer rejects after expiry. CAREER-033 reuses the paused-clock probation acceptance, which rejects NPC career progression while paused and proves no career stage/event or elapsed tick changes. Full PKG-001 runs [47792735846](https://github.com/Joshuaogri/saltwater/actions/runs/47792735846) and [47795720399](https://github.com/Joshuaogri/saltwater/actions/runs/47795720399) passed. No Neon writes were made.


### CAREER-020 age-only retirement boundary — 2026-12-07

CAREER-020 is **Verified**. A synthetic NPC has a confirmed 2000-01-01 birth-date claim and the disposable calendar year is 2035, giving age 35 with zero years of police service. The mandatory-retirement writer rejects the age-only attempt, leaving service and career active and recording no retirement event. The full BP05 disposable PostgreSQL workflow [47817144090](https://github.com/Joshuaogri/saltwater/actions/runs/47817144090) passed, including CAREER-020 step 36 and coordinated retirement step 37. No Neon writes were made.


### CAREER-021 formal Chief appointment before service threshold — 2026-12-07

CAREER-021 is **Verified**. The BP07 retirement acceptance anchors the formal Chief appointment and Chief term to tick zero of the canonical police service engagement, proving appointment at service commencement rather than creating an exception after the 35-year limit. The same fixture then exercises the mandatory retirement boundary. Full BP05 disposable PostgreSQL workflow [47817790760](https://github.com/Joshuaogri/saltwater/actions/runs/47817790760) passed. No Neon writes were made.


### CAREER-022 acting-only Chief boundary — 2026-12-07

CAREER-022 is **Verified**. The BP05 acting-command validator rejects an acting appointment targeting the canonical Chief post and requires the dedicated formal Chief selection procedure. The disposable acceptance proves the attempt leaves no acting appointment row. Full BP05 disposable PostgreSQL workflow [47818355673](https://github.com/Joshuaogri/saltwater/actions/runs/47818355673), step 9 passed. No Neon writes were made.


### 2026-12-08 service-credit and review closeout evidence

The user-approved SW-POL-001 prior-service rule is now enforced at the existing BP07 append-only ledger boundary by proposal `0269_bp07_independent_service_credit_authority_guard.sql`. The insert trigger requires a current BP30 decision authorising the exact BP07 decision and scope. A credit additionally requires a separate NPC verifier attestation matching personnel, engagement, exact interval, evidence and policy. The disposable E2E acceptance exercises a valid credit; missing, expired and revoked BP30 approval rejection; missing verification; verifier collisions with proposer, approver and subject; proposer/approver self-approval; and overlapping credit/exclusion conflict detection. PKG-001 disposable PostgreSQL run [48172365105](https://github.com/Joshuaogri/saltwater/actions/runs/48172365105) passed. The test runs after the manual promotion fixture advances the disposable BP37 tick, so expiry is tested through the actual service-credit writer. No production Neon write was made.

The BP30 runtime includes NPC-only promotion review filing, independent reviewer separation, permitted grounds/outcomes, explicit stay, BP37 deadline boundaries and owner acknowledgements. Durable filing, stay, determination and handover events reuse the existing confidential BP42-protected panel-record ledger through proposal `0270_bp07_promotion_review_persistence.sql`, with exact-scope BP30 authority. PKG-001 disposable PostgreSQL run [48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038) passed conflicted reviewer and late filing rejection, stay, remittal, six-owner acknowledgements, immutable-history, review-gated career closure, tie deferral and no-direct-rank-change checks. The existing BP41 notification service delivers candidate and affected-owner in-game notices with idempotent replay and recipient acknowledgement distinct from delivery; fast-feedback governance job [147870947892](https://github.com/Joshuaogri/saltwater/actions/runs/48177394003/job/147870947892) passed. Durable provider receipts and an atomic delivery-to-review/cross-owner outbox remain Partial; no production Neon write was made.

The normalized 73-criterion register and non-released candidate manifest are recorded separately:
- [BP07 criterion-to-evidence register](BP07-criterion-evidence-register-2026-12-08.md)
- [BP07 release candidate manifest](BP07-release-candidate-manifest-2026-12-08.md)

These records do not convert the 44 scenario catalogue into a criterion denominator and do not mark BP07 released.
