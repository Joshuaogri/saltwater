> **HISTORICAL CONSOLIDATION SPECIFICATION — superseded as the active acceptance authority on 2026-12-01 by [SW-CANON-003](decisions/SW-CANON-003-restore-44-blueprint-framework.md).** The approved active structure is BP01–BP44. This BP06–BP15 document and its 33-test suite are retained for historical traceability and supporting evidence only. They do not merge the 44 divisions or waive, reduce or replace any original acceptance catalogue. Map evidence to exact BP01–BP44 requirements before counting it.

# Historical BP06–BP15 Consolidated Gameplay Requirements and Acceptance

**Status:** HISTORICAL — not active blueprint authority  
**Effective:** 2026-11-30  
**Historical authority:** 2026-11-30 streamlined BP01–BP15 scope decision; superseded 2026-12-01  
**Preserved:** BP01–BP05 without change  
**Acceptance policy:** 3 essential tests per BP; shared end-to-end tests at programme level

## 1. Purpose and simplification decision

This document is the active consolidated requirements and acceptance baseline for BP06–BP15. It replaces the former expectation that every legacy BP06–BP44 catalogue must be implemented and individually tested.

The former specifications contain large, overlapping catalogues of approximately 30–230 scenarios each. Those catalogues are not the active acceptance target. Their useful gameplay requirements are consolidated below. Legacy source documents, implementation, migrations and evidence remain in the repository for reference and reuse; they are not independent active workstreams.

**Acceptance target:** exactly three essential acceptance tests for each active BP06–BP15 division (30 total), plus three shared whole-game tests. This is a target suite, not a claim that the tests have already passed.

## 2. Global rules

- Saltwater is a single-player simulation. The user is the only player; everyone else is an NPC.
- Test actual player-visible gameplay and authoritative state outcomes, not internal architecture for its own sake.
- Prefer one realistic end-to-end scenario that proves several connected requirements over many microscopic cases.
- Do not test every field, state permutation, event type, or hypothetical edge case separately.
- Add a separate test only when a failure could corrupt the save, expose hidden truth, lose evidence, assign an officer impossibly, or break the core gameplay loop.
- Existing unit and regression tests may remain in the codebase. They are implementation safeguards, not extra blueprint acceptance obligations.
- A green workflow is evidence only for the assertions it actually runs.
- Do not mark a test passed until there is a reproducible result linked to its source commit and run.
- No production Neon writes or imports are authorised by this document.

## 3. Active division requirements and minimum acceptance

### BP06 — Police Personnel and Careers
**Consolidates:** former BP06 Police Personnel; BP07 Career System; selected BP31 Professional Standards; selected BP32 Training and Development; essential BP33 Human Resources.

**Keep:** officer/personnel dossiers; service status; rank and career progression; appointments; recruit/probation pathway; eligibility; essential qualifications; supervision; availability and leave; limited recruitment and disciplinary outcomes where they affect gameplay.

**Do not build:** full HR/payroll/benefits administration, a large academy-management platform, elaborate performance-management bureaucracy or standalone professional-standards case administration.

**Acceptance tests**
1. **Personnel-to-career gameplay:** create or recruit an NPC officer and progress that officer through the minimum service, rank and appointment lifecycle; the personnel record and career display agree.
2. **Operational eligibility integration:** an officer who is inactive, unavailable or lacks a required qualification cannot be assigned to a role that requires active, available and qualified service; an eligible officer can be assigned.
3. **Continuity and history:** a promotion, transfer, leave, suspension or separation changes the current view without erasing the officer's prior career/service history.

### BP07 — Police Units, Deployment and Resources
**Consolidates:** former BP08 Units and Deployment; BP09 Police Resources; essential BP30 governance interfaces.

**Keep:** operational unit catalogue; command/supervision; staffing; shifts and rosters; unit availability; dispatch/deployment; essential vehicles and equipment readiness.

**Do not build:** detailed procurement, budgets, stores accounting or a separate asset-management enterprise. Track only resources that affect whether a unit can perform gameplay tasks.

**Acceptance tests**
1. **Deployable unit gameplay:** create a valid staffed unit with required basic resources and make it available for deployment.
2. **BP06/BP08 integration:** deployment selects only eligible personnel and a unit that is available and appropriately equipped; unavailable or unstaffed units are not deployable.
3. **Deployment continuity:** dispatch, acknowledgement, status change and return/closure produce one coherent unit/deployment history without double-booking the same officers or vehicle.

### BP08 — Patrol, Communications and Incident Response
**Consolidates:** former BP10 Patrol Operations; BP11 Emergency Communications; BP12 Incident Management.

**Keep:** emergency call intake; incident creation; prioritisation; dispatch; radio/status updates; patrol and field activity; arrival, observations, scene attendance and incident closure.

**Do not build:** a separate call-centre workforce simulator or exhaustive radio/telephony infrastructure. Simulate only enough communications detail to support credible player decisions and NPC response.

**Acceptance tests**
1. **Call-to-response gameplay:** a call creates an incident, receives a sensible priority, is assigned to a suitable unit and progresses through dispatch, en-route, arrival and resolution.
2. **World integration:** incident location, people, available units and travel/arrival status agree with BP02, BP03, BP06, BP07 and BP14.
3. **Incident continuity:** the incident retains its call source, dispatches, material updates and outcome after the player leaves the screen or saves and resumes.

### BP09 — Crime Model and Crime Generation
**Consolidates:** former BP13 Crime Architecture; BP14 Crime Generation.

**Keep:** understandable crime/offence categories; crime occurrence; causal context; victim, suspect and location links; NPC motives/opportunities; clues and discoverable facts; fair and consistent hidden case truth.

**Do not build:** a vast legal taxonomy or a separate autonomous crime-economy simulator. Use enough offence coverage and causal variety to produce compelling, solvable cases.

**Acceptance tests**
1. **Crime occurrence gameplay:** the simulation can create a coherent crime with a location, time, involved people and offence classification.
2. **Case-world integration:** generated facts, NPC knowledge, witnesses, physical clues and incident records agree; NPCs do not know facts they could not know.
3. **Fair hidden-truth integrity:** the case has a fixed internally consistent solution before investigation; player-visible outputs do not disclose concealed culprit/solution data prematurely.

### BP10 — Casework and Investigations
**Consolidates:** former BP15 Case Management; BP16 Investigation; BP17 Victims and Witnesses; BP18 Suspects and Offenders; BP19 Interviews and Interrogations; BP20 Surveillance; BP21 Intelligence; BP22 Crime Scenes.

**Keep:** case creation and ownership; investigative objectives and leads; victim/witness/suspect roles; statements and interviews; proportionate surveillance/intelligence; scene examination; investigative decisions; case review and closure.

**Do not build:** separate large enterprise systems for each investigative technique. These are tools/actions within one casework workflow. The player must remain free to ask unusual, indirect and unexpected investigative questions.

**Acceptance tests**
1. **Investigation gameplay:** open a case and use several different investigative actions (for example witness enquiry, interview, CCTV review or scene follow-up) to obtain relevant results and progress a lead.
2. **Evidence and NPC-knowledge integration:** findings retain their source and certainty; witness accounts, intelligence, allegations and confirmed facts remain distinguishable; NPC knowledge is bounded.
3. **Case continuity and solvability:** case actions and findings persist; the player can reach a defensible conclusion using available evidence without a forced linear path or hidden answer leakage.

### BP11 — Evidence and Forensic Examination
**Consolidates:** former BP23 Evidence Management; BP24 Forensics; evidence-related BP22 Crime Scenes.

**Keep:** record and collect relevant evidence; source and collector; basic packaging/storage; continuity of custody; examination requests; forensic results and limitations.

**Do not build:** a full laboratory staffing, equipment-calibration, accreditation or specialist procurement simulator. Add forensic disciplines only when they support an actual gameplay case.

**Acceptance tests**
1. **Evidence gameplay:** collect or register an item from a scene and request a relevant examination; the result provides a useful finding or a clear inconclusive result.
2. **Case integration:** evidence and examination results link to the correct scene, case and person/property source, and can be considered in investigative decisions.
3. **Evidence integrity:** source, collector, transfers and examination history remain intact; the game does not silently alter, duplicate or misattribute an item.

### BP12 — Arrests, Warrants and Custody
**Consolidates:** former BP25 Arrests and Warrants; BP26 Custody Management.

**Keep:** player decision to arrest; basic grounds/reasons; warrant pathway where needed; arrest execution; booking; custody status; essential custody events; release or transfer.

**Do not build:** a detailed custody-facility staffing, healthcare-provider or prison operations simulator. Model only the custody decisions and events that matter to police gameplay.

**Acceptance tests**
1. **Arrest-to-custody gameplay:** the player initiates a supported arrest, an officer executes it, and the person is booked into custody with a linked case and reason.
2. **Authority and availability integration:** arrest/warrant actions use the appropriate game authority and eligible officers; custody outcomes update the person's and case's current state.
3. **Custody continuity:** arrest, booking, status changes and release/transfer remain chronologically linked and cannot create contradictory simultaneous custody states.

### BP13 — Legal Proceedings and Outcomes
**Consolidates:** former BP27 Legal Processes; BP28 Courts and Outcomes; only essential BP29 Corrections outcomes.

**Keep:** case referral/charging decision; prosecution progression; hearing; verdict/disposition; sentence; basic sentence/release outcome returned to police records.

**Do not build:** full prison, probation, rehabilitation, parole or correctional institution management. A concise post-sentence status is sufficient for police-world continuity.

**Acceptance tests**
1. **Case-to-court gameplay:** a completed investigation can be referred for a charge decision and progress to a hearing and recorded outcome.
2. **Evidence-to-outcome integration:** the court outcome references the case and relevant evidence; a verdict does not rewrite the underlying investigative record.
3. **Outcome continuity:** verdict, sentence and basic post-sentence status persist and are visible in the relevant person/case record.

### BP14 — Simulation Runtime, Time and NPC Behaviour
**Consolidates:** former BP35 Simulation Engine; BP36 Relationships and Social Context; BP37 Time and Scheduling; runtime aspects of BP01.

**Keep:** controlled game clock; pause/resume/advance; scheduled events; NPC routines and decisions; basic relationships/motives/knowledge; causal event processing; coherent consequences over time.

**Do not build:** a complete society simulator, exhaustive social-network analysis or a complex event orchestration platform. Simulate NPC/world behaviour to the level needed for believable police gameplay.

**Acceptance tests**
1. **Time-and-world gameplay:** advancing the clock causes due schedules and relevant NPC/world events to occur; paused time does not advance.
2. **Cross-system behaviour:** officers, calls, crimes, witnesses and cases respond coherently to time, location, availability and NPC knowledge.
3. **Deterministic continuity:** saving/resuming or replaying a supported operation does not duplicate a consequential event or produce contradictory world state.

### BP15 — Player Interface, Records and Game Continuity
**Consolidates:** former BP38 Records and Databases; BP39 Persistence and Recovery; BP40 Interface; BP41 Notifications and Reporting; essential BP42 Security; BP43 test infrastructure; BP44 configuration/change control.

**Keep:** clear player command interface; search and record views; useful notifications; authoritative records; save/load; recovery from ordinary interruption; protection of hidden truth and game-state integrity; a small regression suite.

**Do not build:** multi-user account/permission administration for NPCs, enterprise analytics, elaborate notification channels, release bureaucracy or a general-purpose configuration platform.

**Acceptance tests**
1. **Player command gameplay:** the player can inspect the world, issue supported commands, receive clear results/errors and navigate between the essential police workflows.
2. **Save/resume integration:** save during active gameplay, resume, and continue with the same clock, people, incidents, cases, evidence and deployments.
3. **Player-boundary and integrity:** the interface exposes only information the player is entitled to know; invalid commands or interrupted operations do not corrupt authoritative records.

## 4. Shared whole-game acceptance

These three tests are run across the integrated game, not repeated as separate tests in every BP.

1. **Complete police gameplay loop:** start/resume the simulation → receive or discover an incident → dispatch/respond → investigate → collect evidence → arrest where justified → progress the case to an outcome.
2. **NPC/world continuity:** advance time across multiple shifts; NPCs, units, calls, cases and schedules evolve coherently and respect what each character knows.
3. **Save/load integrity:** save during the complete loop, restart/resume and verify that critical state and history remain consistent without duplicated events or lost records.

## 5. Acceptance result vocabulary

For each of the 33 tests, record only:
- **Not run**
- **Pass**
- **Fail**
- **Blocked**

A test is **Pass** only with a reproducible test run or a directly inspectable, repeatable manual scenario and a recorded evidence link. **Blocked** means a named dependency prevents execution; it is not a pass. Do not calculate percentages from partial test execution.

A BP is **Gameplay accepted** only when all three of its tests pass. The whole game is **Core-loop accepted** only when all ten BPs are gameplay accepted and all three shared whole-game tests pass. This does not imply every optional feature is complete.

## 6. Legacy catalogue treatment

The following former catalogues are consolidated and no longer independent acceptance targets:

| Former source | New owner |
|---|---|
| BP06–BP07 | BP06 |
| BP08–BP09 | BP07 |
| BP10–BP12 | BP08 |
| BP13–BP14 | BP09 |
| BP15–BP22 | BP10 |
| BP23–BP24 | BP11 |
| BP25–BP26 | BP12 |
| BP27–BP29 | BP13 |
| BP35–BP37 | BP14 |
| BP38–BP44 | BP15 |
| BP30–BP34 | Selected essentials distributed across BP05–BP07; non-gameplay administration deferred |

The old acceptance IDs remain available for traceability and historical evidence, but do not create additional active pass/fail obligations. Existing tests may remain in CI where they protect current code. Retire redundant tests only through a separate reviewed code change; this document does not authorise deleting test files or weakening critical integrity checks.

## 7. Work sequence

1. Create the new BP01–BP15 dashboard using these 33 acceptance tests.
2. Map current implementation and existing workflow evidence to these tests; do not assume legacy test counts equal completion.
3. Reconcile BP06 first, then BP07, continuing in numerical order.
4. For each BP, reuse existing passing evidence where it actually proves the new test; implement only the missing gameplay slice.
5. Preserve BP01–BP05 and do not reopen their completed acceptance solely due to this consolidation.
6. Keep all repository work on main. Production Neon writes/imports remain separately gated and are not part of this acceptance programme.
