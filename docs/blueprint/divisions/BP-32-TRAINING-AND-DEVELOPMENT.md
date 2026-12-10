# BP-32 — Training and Development

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** EXPANDED — APPROVED  
**Implementation:** EXPANDED ACADEMY CORE IMPLEMENTED — ACCEPTANCE VERIFICATION IN PROGRESS  
**Status:** IN PROGRESS — expanded curriculum, recruit programme, recurrent learning, specialist progression, practical simulators and honours workflows implemented; formal acceptance remains
**Earlier baseline verification:** PASSED — compact BP32 domain and player-interface tests, plus compile, in GitHub Actions run 48557408804. This does not verify the expanded Academy.

## Governing expanded Academy design\n\nThe authoritative institutional design is [BP-32 Saltwater Police Academy — Behemoth Institutional Design](../../design/BP-32-SALTWATER-POLICE-ACADEMY-BEHEMOTH-DESIGN.md). It defines Recruit School and graduation, universal mandatory continuing training through Chief, Supervisory Development School, Command College, the deep Intelligence College, Detective and Investigations School, Forensic and Scientific School, Aviation and Flight School, Traffic and Road Policing School, Public Order and Major Incident School, Specialist Operations School, advanced electives and credits, and the Honours and Decorations Office. Major-operation completion can create an individual honours referral; the Academy assesses contribution, records a decision and citation, issues an approved medal and notifies the officer. The formal acceptance catalogue is capped at 14 criteria.\n\nThe previous compact course workflow remains the shared foundation and is not being discarded. It is not sufficient to declare the expanded Academy complete.\n\n## Compact operating model retained

BP32 handles police courses, enrolment, attendance, completion, assessment and qualification awards. The player directs their own officer's participation. The NPC Director controls NPC learners, instructors, assessors and training staff.

## Ownership

- BP03 owns canonical person identity.
- BP04 owns training-provider and facility identity.
- BP05 owns rank, position, authority and role requirements.
- BP06 owns the personnel qualification register; BP32 supplies exact award evidence.
- BP07 owns career decisions; BP08 owns unit posting and deployment.
- BP09 owns training equipment and facilities.
- BP30 approves qualification definitions and award authority.
- BP31 may refer remedial training; BP32 records the learning.
- BP37 owns simulation time; BP38/BP39 own future durable records and persistence.

## Compact workflow

1. Register an approved, versioned course.
2. Enrol a person against the exact course version.
3. Record session attendance or absence; absence is not an automatic failure.
4. Record course completion separately.
5. Record an assessment outcome: PASS, FAIL or DEFERRED, with assessor and evidence references.
6. Award a qualification only after a passing assessment and explicit authority. Record validity/expiry.

## Rules

- Enrolment is not attendance; attendance is not completion; completion is not competence; a pass is not an award.
- Qualification awards do not grant rank, appointment, legal authority, clearance, unit membership or deployment.
- BP06 receives the exact verified award through its own personnel process; BP32 does not duplicate personnel records.
- Historical course versions, attempts and events are preserved.
- All actions have unique event IDs, NPC/player attribution and monotonic in-game ticks.
- No off-screen progression, hidden-truth access, unsolicited investigation hints, media or real-world identity checks.
- Text-only compact runtime. No Neon writes, migrations or persistence.


---

## BP17–BP44 formal acceptance catalogue authority

The expanded Academy design defines a BP32 formal acceptance catalogue capped at **14 criteria** (ACA-01–ACA-14). The detailed curriculum remains traceability and regression material, not a reason to inflate the formal denominator. These criteria are not yet verified. The earlier compact workflow tests do not establish expanded Academy completion.

## Player-facing compact training workflow

The existing BP32 runtime is connected to the text-first player interface through `training`. NPC Director-controlled training staff register courses, confirm completion, assess learners and issue authorised qualifications. The player enrols their own officer and records attendance.

- `training list` and `training show <record-id>`
- `training course <course-ref> <version> <title> <approval-ref> <qualification-ref|-> <qualification-version|-> "<reason>"`
- `training enrol <record-id> <person-ref> <course-ref> <course-version> "<reason>"`
- `training attendance <record-id> <session-ref> <ATTENDED|MISSED> "<reason>"`
- `training complete <record-id> <completion-authority-ref> "<reason>"`
- `training assess <record-id> <assessment-ref> <PASS|FAIL|DEFERRED> <evidence-ref> <assessor-ref> "<reason>"`
- `training award <record-id> <award-ref> <authority-ref> <issuer-ref> <valid-to-tick|-> "<reason>"`

The workflow requires the exact course version, keeps absence separate from failure, requires attendance before completion, requires completion before assessment, and requires a passing assessment plus authority before qualification award. Completion authority, assessor, evidence, award authority and issuer references are retained in the learner record. Qualification expiry is checked against the simulation tick. An award does not grant rank, appointment, legal authority or deployment.

Focused verification run `48557408804` passed compilation and both BP32 domain/player-interface suites. Records remain in-session only; no Neon writes or durable restart persistence are claimed.


## 2026-12-10 implementation update — Academy shell

**Phase 2: PARTIALLY IMPLEMENTED.** A compact read-only Academy shell now exposes the institutional catalogue through the player command interface:

- `academy` — Academy overview and institutional remit.
- `academy schools` — all 14 schools/offices.
- `academy school <school-ref>` — school purpose and pathway.
- School references include `RECRUIT`, `GENERAL`, `CPD`, `SUPERVISORY`, `COMMAND`, `INTELLIGENCE`, `INVESTIGATIONS`, `FORENSIC`, `AVIATION`, `TRAFFIC`, `PUBLIC-ORDER`, `SPECIALIST-OPS`, `EXCELLENCE` and `HONOURS`.

Implementation reuses the existing BP32 training engine. The Academy catalogue is static game content and does not create separate school services, databases or course engines. Recruit School is currently a catalogue entry only: recruit cohorts, curriculum completion and graduation gates are not yet implemented. The catalogue and player shell have focused tests in `tests/pkg001/test_bp32_academy.py`; the BP32 focused workflow now includes them.

**Next phase:** implement Recruit School as a simple progression over the existing training records, with a recruit learning plan, required modules, examinations/practical assessments and an authorised graduation decision. Do not replace the existing recruitment or personnel systems.


### Phase 3 — Recruit School: IMPLEMENTED AND FOCUSED-TESTED

Recruit School now creates a mandatory eight-module learning plan over the existing BP32 training engine. The player/NPC Academy interface supports:

- `academy recruit-start <cohort-id> <person-ref>` — creates the cohort and enrols the recruit on all eight mandatory modules.
- `academy recruit-show <cohort-id>` — shows module-by-module progress.
- `academy recruit-graduate <cohort-id> <authority-ref> "<reason>"` — records graduation only after every required module has a PASS assessment.

The eight modules cover role/ethics, law/powers, communication/de-escalation, reports/records, radio/dispatch/patrol, incident/evidence awareness, investigation/safeguarding foundations, and an integrated practical/final examination. Each module is a versioned course and learner record in the existing training engine. Attendance, completion and assessment remain separate steps. A missed or incomplete module blocks graduation; no parallel training engine or database was added.

**Verification:** BP32 focused GitHub Actions run [48566116064](https://github.com/Joshuaogri/saltwater/actions/runs/48566116064) — compile passed and all 24 domain, player-interface, Academy catalogue and Recruit School tests passed.

**Remaining:** recruit intake integration with the existing recruitment/career process; recurring all-rank mandatory training; supervisory and command programmes; Intelligence College progression; remaining specialist schools including Aviation; elective credits; and operation-linked individual honours/medal workflow. BP32 remains **IN PROGRESS**.


## 2026-12-10 expanded implementation update

The expanded BP32 runtime now includes a 210-course catalogue across 14 schools/offices,
15 cadres, five course levels, mandatory/elective/specialist/leadership categories,
delivery and assessment metadata, and a shared-engine Academy enrolment route.

Practical training includes 100 range-simulator scenarios and 100 drone-simulator
scenarios. Recruit School now has 24 mandatory modules, six Academy months, six
supervised field months, seven practical pass gates and an authorised graduation
decision. Recurrent learning includes ten requirement families with all-rank coverage,
Chief/executive requirements, due/overdue/booked/remedial/deferred/renewed states.
Qualified catalogue courses can add credits to an officer's transcript. Individual
operation-linked honours referrals require separate contribution and criteria
assessment and authorised citation/issue. NPC staff, school timetables, monthly NPC
Director cycle reports and five-level specialist pathway prerequisites are exposed
through the Academy command interface.

The expanded core is implemented in-session over the existing BP32 training engine.
It does not claim durable restart persistence or production Neon integration.
The 14 formal ACA criteria still require focused acceptance verification and
cross-blueprint reconciliation before BP32 can be marked COMPLETE.


The expanded Academy now has a dedicated formal acceptance suite at
\`tests/pkg001/test_bp32_acceptance.py\` covering ACA-01–ACA-14, in addition to
domain, player-interface and curriculum regression tests. Formal status remains
IN PROGRESS until the new workflow run passes and evidence is recorded.


### NPC Director simulation extension

The NPC Director now advances 13 representative NPC learners through the same
course engine used by the player. The monthly cycle assigns a school course,
registers the exact course version, records enrolment and attendance, records
completion, assesses the learner, issues qualifications after a pass, and retries
failed courses on the next cycle. NPC instructor, registrar and assessor attribution
is recorded in each learner's training events. The monthly cycle is idempotent:
re-inspecting the same month does not duplicate the NPC learner events.

The representative NPC group spans Recruit, General Police, CPD, Supervisory,
Command, Intelligence, Investigations, Forensic, Aviation, Traffic, Public Order,
Specialist Operations and Instructor development. This is a playable NPC simulation
sample, not a claim that every one of Saltwater's 500 officers has been individually
materialised. All such learner state remains in-session until an authorised
persistence integration is deliberately completed.
