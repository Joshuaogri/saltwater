# BP-32 — Training and Development

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** EXPANDED — APPROVED  
**Implementation:** COMPLETE — EXPANDED ACADEMY VERIFIED  
**Status:** COMPLETE — all 10 official BP32-AT criteria passed; expanded Academy verified in GitHub Actions run 48598029124
**Final expanded verification:** PASSED — 55 tests, including 14 supplementary scenarios mapped to BP32-AT-01–10, in GitHub Actions run 48598029124. Evidence: [BP32 expanded Academy acceptance record](../../implementation/test-evidence/BP32-EXPANDED-ACADEMY-ACCEPTANCE-RUN-0001.md). Earlier compact verification run 48557408804 is retained as historical evidence.

## Governing expanded Academy design

The authoritative institutional design is [BP-32 Saltwater Police Academy — Behemoth Institutional Design](../../design/BP-32-SALTWATER-POLICE-ACADEMY-BEHEMOTH-DESIGN.md). It defines Recruit School and graduation, universal mandatory continuing training through Chief, Supervisory Development School, Command College, the deep Intelligence College, Detective and Investigations School, Forensic and Scientific School, Aviation and Flight School, Traffic and Road Policing School, Public Order and Major Incident School, Specialist Operations School, advanced electives and credits, and the Honours and Decorations Office. Major-operation completion can create an individual honours referral; the Academy assesses contribution, records a decision and citation, issues an approved medal and notifies the officer. The formal acceptance catalogue is capped at 10 official criteria.

The previous compact course workflow remains the shared foundation and has been extended. Completion is established by the expanded Academy acceptance evidence linked above.

## Compact operating model retained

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

The official BP32 acceptance catalogue contains **10 criteria (BP32-AT-01–BP32-AT-10)**. The 14 ACA-labelled checks in the Academy design are supplementary scenario groups mapped to those ten criteria, not additional formal criteria. The detailed curriculum remains traceability and regression material.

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


## Historical phase 2 checkpoint — Academy shell (superseded)

**Historical checkpoint status: PARTIALLY IMPLEMENTED.** A compact read-only Academy shell now exposes the institutional catalogue through the player command interface:

- `academy` — Academy overview and institutional remit.
- `academy schools` — all 14 schools/offices.
- `academy school <school-ref>` — school purpose and pathway.
- School references include `RECRUIT`, `GENERAL`, `CPD`, `SUPERVISORY`, `COMMAND`, `INTELLIGENCE`, `INVESTIGATIONS`, `FORENSIC`, `AVIATION`, `TRAFFIC`, `PUBLIC-ORDER`, `SPECIALIST-OPS`, `EXCELLENCE` and `HONOURS`.

Implementation reuses the existing BP32 training engine. The Academy catalogue is static game content and does not create separate school services, databases or course engines. Recruit School is currently a catalogue entry only: recruit cohorts, curriculum completion and graduation gates are not yet implemented. The catalogue and player shell have focused tests in `tests/pkg001/test_bp32_academy.py`; the BP32 focused workflow now includes them.

**Next phase:** implement Recruit School as a simple progression over the existing training records, with a recruit learning plan, required modules, examinations/practical assessments and an authorised graduation decision. Do not replace the existing recruitment or personnel systems.


### Historical Phase 3 snapshot — superseded by the expanded Recruit School

At the earlier Phase 3 checkpoint, Recruit School created an eight-module learning plan. This historical checkpoint has since been expanded to 24 mandatory modules and a twelve-month calendar. The player/NPC Academy interface supports:

- `academy recruit-start <cohort-id> <person-ref>` — creates the cohort and enrols the recruit on all eight mandatory modules.
- `academy recruit-show <cohort-id>` — shows module-by-module progress.
- `academy recruit-graduate <cohort-id> <authority-ref> "<reason>"` — records graduation only after every required module has a PASS assessment.

The eight modules cover role/ethics, law/powers, communication/de-escalation, reports/records, radio/dispatch/patrol, incident/evidence awareness, investigation/safeguarding foundations, and an integrated practical/final examination. Each module is a versioned course and learner record in the existing training engine. Attendance, completion and assessment remain separate steps. A missed or incomplete module blocks graduation; no parallel training engine or database was added.

**Verification:** BP32 focused GitHub Actions run [48566116064](https://github.com/Joshuaogri/saltwater/actions/runs/48566116064) — compile passed and all 24 domain, player-interface, Academy catalogue and Recruit School tests passed.

**Historical checkpoint note:** this remaining-work list was accurate at the earlier eight-module Recruit School checkpoint and is superseded by the expanded implementation and passing acceptance record below.


## 2026-12-10 expanded implementation update

The expanded BP32 runtime now includes a 210-course catalogue across 14 schools/offices,
15 cadres, five course levels, mandatory/elective/specialist/leadership categories,
delivery and assessment metadata, and a shared-engine Academy enrolment route.

Practical training includes 100 range-simulator scenarios and 100 drone-simulator
scenarios. Recruit School now has 24 mandatory modules, a detailed twelve-month calendar, six Academy months, six supervised field months, seven practical pass gates, an authorised graduation decision and a BP07 career-handoff reference. Recurrent learning includes ten requirement families with all-rank coverage,
Chief/executive requirements, due/overdue/booked/remedial/deferred/renewed states.
Qualified catalogue courses can add credits to an officer's transcript. Individual
operation-linked honours referrals require separate contribution and criteria
assessment and authorised citation/issue. NPC staff, school timetables, monthly NPC
Director cycle reports and five-level specialist pathway prerequisites are exposed
through the Academy command interface.

The expanded core is implemented in-session over the existing BP32 training engine.
It does not claim durable restart persistence or production Neon integration.
All ten official BP32-AT criteria have passed in run 48598029124. Cross-blueprint ownership remains intact: BP32 issues a BP07 handoff reference, BP06 owns the personnel qualification register, BP41 owns department-wide notifications, and BP38/BP39 own durable persistence. These boundaries do not create duplicate BP32 systems.


The expanded Academy has a dedicated formal acceptance suite at `tests/pkg001/test_bp32_acceptance.py` covering the Academy scenario groups mapped to BP32-AT-01–10, in addition to domain, player-interface and curriculum regression tests. All passed in run 48598029124: 55 tests in 0.078 seconds.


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
materialised. NPC learner progress, eligibility, course results, recruit cohorts and
monthly cycle idempotency are snapshotted through the existing BP38 RecordStore
interface. The default adapter is in-memory; the existing PostgresRecordStore can be
injected for durable saves. No production Neon connection is configured.


## Final BP32 completion record — 10 December 2026

**Status: COMPLETE**

**Accepted scope:** Saltwater's fictional, text-first, single-player Police Academy.
**Evidence:** GitHub Actions run [48598029124](https://github.com/Joshuaogri/saltwater/actions/runs/48598029124).
**Result:** 55/55 tests passed; BP32-AT-01–BP32-AT-10 passed.

The completed Academy contains 210 courses, 14 schools/offices, 15 cadres,
five course levels, mandatory and elective categories, 100 range simulator
scenarios, 100 drone simulator scenarios, a 24-module twelve-month Recruit School,
all-rank recurring training, specialist pathway prerequisites, qualification-linked
credits, individual honours decisions and medal notifications, NPC staff and
monthly NPC Director progression for 13 representative NPC learners.

The recruit graduation record creates a BP07 career-handoff reference. BP32 does
not itself promote or post the graduate. All records remain in-session; no
production Neon writes or Vercel operations were used.


## 2026-12-10 200-family Academy expansion

The Academy curriculum has been extended on `main` through
`runtime/bp32_academy_expansion.py`, using the existing BP32 course and
qualification workflow rather than creating another training engine.

- 200 populated skill families in 20 departments, with cadre, purpose, curriculum
  topics, practical focus and assessment method.
- 1,000 versioned skill courses (five levels per family) registered in the existing
  BP32 course catalogue and shared enrolment/assessment engine; each course has a
  four-module syllabus, creating 4,000 detailed lesson blocks. The full catalogue
  now contains 1,210 courses including the original 210.
- 2,000 staged skill scenarios (10 per family), plus the unchanged 100 range and
  100 drone exercises, for 2,200 practical scenarios in total.
- Twelve gamified physical-education programmes: jogging, intervals/sprints,
  swimming, gym strength, jumping/coordination, obstacle course, mobility,
  cycling, team sport, trail endurance, core conditioning and wellbeing.
- A six-day weekly university-style timetable with lectures, seminars, tutorials,
  library/research, practical laboratories, simulator blocks, fitness, assessments,
  mentoring, remedial clinics and optional Saturday enrichment.
- Fourteen institutional governance offices covering commandant, registrar,
  deans, faculty/examination boards, student support, library/research and honours.
- Player commands: `academy skills [department]`, `academy skill <skill-ref>`,
  `academy skill-scenarios <skill-ref>`, `academy fitness`,
  `academy fitness-session <person-ref> <programme-ref> <score-0-100>`,
  `academy university-timetable` and `academy governance`.

The Intelligence College is a high-level fictional academic pathway in source
evaluation, structured analysis, link and trend analysis, chronology, geospatial
and financial analysis, threat/harm assessment, strategic assessment, analytical
challenge, confidence language, information governance and executive briefings.
It is designed as advanced analytical education, not covert operational tradecraft.
The original 100 range and 100 drone simulator exercises remain unchanged.

The expanded Academy and instructor extension are verified by focused GitHub Actions run
[48609783356](https://github.com/Joshuaogri/saltwater/actions/runs/48609783356):
compilation passed and all 66 BP32 domain, player-interface, curriculum and
acceptance tests passed (0.044 seconds). The original 10/10 BP32-AT completion
evidence remains valid. No production Neon operation or Vercel operation.

### Context-aware NPC instructors and graduation conversation summaries

The new `runtime/bp32_academy_instructors.py` module adds a varied NPC instructor
roster and compact knowledge topics for patrol, field exercises, classroom,
driving, swimming, fitness/gym, rescue, intelligence, investigation, range and
drone sessions. The player can use
`academy instructor <person-ref> <activity> "<message>"` to start a contextual
conversation. The instructor receives a concise profile built from the learner's
existing BP32 training records, recruit cohort, practical results and fitness
progress. Responses vary by instructor, subject and conversation turn.

At graduation, the system retains only a short 3–6 sentence learning summary for
the cohort and clears the in-session conversation transcript. The summary is
available through `academy graduation-summary <cohort-id>`. Formal training
results, assessments, qualifications and recruit records remain governed by
their existing BP32 records. This is a local fictional NPC dialogue system, not
a claim of a live external ChatGPT/LLM connection or a new student database.
