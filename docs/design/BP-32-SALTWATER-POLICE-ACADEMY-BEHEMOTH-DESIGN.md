# BP-32 — Saltwater Police Academy: Behemoth Institutional Design

**Project:** Saltwater — fictional, text-first, single-player police simulation  
**Blueprint:** BP32 — Training, Education, Professional Development, Honours and Decorations  
**Design status:** APPROVED DESIGN BASELINE  
**Implementation status:** COMPLETE — 10/10 official BP32-AT criteria passed; 55 focused tests passed in GitHub Actions run 48598029124.  
**Player model:** One player-controlled officer. All other learners, instructors, assessors, commanders and institutional personnel are NPCs operated by the NPC Director.

---

## 1. Institutional purpose

The Saltwater Police Academy is the department's central institution for entry training, continuing professional education, leadership development, specialist education, aviation training, professional recognition and preservation of learning achievements.

It is deliberately a major institution: a behemoth in breadth, prestige, course variety and career influence. It is not merely a course-registration screen. It shapes an officer's development from first recruitment through senior command, while remaining playable through concise text commands.

The Academy has six responsibilities:

1. Prepare recruits for service through foundational learning, examinations, practical exercises and graduation.
2. Maintain competence through recurring mandatory training for every serving officer, at every rank, including the Chief.
3. Develop careers through supervisory, command, specialist, advanced and elective learning.
4. Build specialist professions, especially Intelligence and Aviation, alongside investigations, forensics and operational specialisms.
5. Recognise exceptional service through individual medals, decorations, citations and commendations.
6. Maintain a coherent learning history and transcript across an officer's career.

The Academy teaches and records learning. It does not independently appoint officers, promote them, grant operational authority, post them to units, issue warrants, command investigations or determine legal outcomes. Those remain owned by their respective blueprints.

## 2. Design principles

- **One player, many NPCs:** the player manages their own officer's choices and career participation. The NPC Director operates Academy leadership, instructors, assessors, cohorts, school heads, boards and award panels.
- **A living institution, not a second police department:** the Academy has a commandant, school heads, instructors, examiners, mentors, registrars and honours staff. These are institutional roles, not duplicated police command structures.
- **Career-long learning:** recruit graduation is the beginning of service education, not the end.
- **Rank-inclusive obligations:** mandatory refreshers apply to constables, specialists, supervisors, senior command and the Chief. Rank does not exempt an officer.
- **Distinct schools, shared academic core:** schools own their curricula but use one common course, enrolment, attendance, assessment, credit and award foundation.
- **Evidence before qualification:** enrolment, attendance, completion, assessment, qualification and operational authorisation are distinct.
- **No automatic promotion:** training and qualifications may make an officer eligible for consideration elsewhere; they never create promotion or posting by themselves.
- **Individual recognition:** a major operation may create an honours referral, but medals depend on an individual's contribution and award standard, not mere presence.
- **Playable depth, not infrastructure bloat:** reuse existing BP32 course records and simple state transitions. Do not create a separate service for every school.
- **Text-first:** all important functions are accessible through commands and readable records. No audio, bodycam, mandatory graphics or external learning platform.
- **Historical record:** preserve course versions, attempts, results, awards and citations in the game record. Existing in-session storage remains the baseline until persistence blueprints provide a deliberate integration.

## 3. Academy command and organisation

### 3.1 Leadership

The Academy is headed by an Academy Commandant, supported by:

- Deputy Commandant — academic delivery and daily administration.
- Director of Recruit Education — recruit intake, foundational curriculum and graduation.
- Director of Continuing Professional Development — mandatory recurring learning and remedial/rebooking.
- Director of Specialist Education — specialist schools and advanced pathways.
- Director of Leadership and Command Education — supervisory programmes and Command College.
- Director of Assessment and Standards — examinations, practical assessment and moderation.
- Registrar — course catalogue, enrolments, attendance, credits, qualifications and transcripts.
- Chief Instructor — instructor allocation and teaching quality.
- Director of Honours and Decorations — award referrals, assessments, citations and presentation.
- School heads and programme leads — curriculum ownership for each school.

The player does not manage every post. The NPC Director fills and operates NPC positions. These posts provide institutional life and clear NPC ownership while the player interacts through a small number of commands and meaningful decisions.

### 3.2 Academic and honours governance

A compact Academic Board approves course families, major curriculum revisions, entry standards, assessment rules and qualification recognition. A separate Honours Board reviews significant decoration recommendations. They may share administrative support but must not merge their decisions.

Use existing BP30 authority references for approvals. The Academy records decisions and scope; it does not duplicate BP30's governance engine.

### 3.3 Academy records

The Academy logically maintains:
- school and programme register;
- course catalogue and immutable course versions;
- recruit cohort and intake records;
- learner enrolments and individual learning plans;
- session attendance and practical exercise records;
- examination and assessment attempts;
- completion and graduation decisions;
- qualification awards, validity and renewal status;
- mandatory training obligations and due/overdue state;
- elective credits and academic achievements;
- specialist pathway progress;
- instructor and assessor assignments;
- honours referrals, recommendations, decisions, citations and presentations;
- transcript and service-learning summary.

These are logical game records, not a demand to build a new database immediately. Reuse current BP32 records and add only the minimum state needed for each playable increment.

## 4. Schools and colleges

### 4.1 Recruit School

The Recruit School is the universal entry point for new police recruits. Every newly appointed recruit enters a cohort and receives an individual training record. Recruit training is structured and mandatory, not an optional course selection.

Core curriculum:
- police role, public service and departmental organisation;
- law, powers, limits, rights and responsibilities at the level required by the fictional game;
- ethics, integrity, impartiality and professional conduct;
- communication, listening, de-escalation and conflict management;
- report writing, note-taking and accurate records;
- radio procedure and dispatch interaction;
- patrol foundations, observation and situational awareness;
- traffic and road-safety foundations;
- incident response, scene preservation and evidence awareness;
- interviewing foundations and safeguarding;
- first-response and emergency-care awareness;
- teamwork, discipline, resilience and professional standards;
- scenario exercises and supervised practical assessments.

Recruit learning uses classroom modules, guided exercises, written examinations, scenario assessments and a final graduation review. The game can represent these through narrative events, scores, outcomes and instructor feedback; it need not simulate every classroom minute.

**Graduation gate:** all mandatory modules must be completed, attendance requirements met, required examinations and practical assessments passed, deferred assessments resolved, and an authorised graduation decision recorded. A failed module leads to remedial learning and reassessment, not automatic expulsion. An ungraduated recruit cannot be treated as a fully trained operational officer by BP32.

Graduation evidence is passed to the relevant personnel/career process. BP32 does not itself appoint or promote the recruit.

### 4.2 General Police School

Delivers foundational and cross-department learning after recruit graduation, for newly graduated officers, experienced officers changing roles and officers returning from extended absence.

Curriculum families include patrol and public contact; incident management; investigation foundations; evidence continuity; interviewing; safeguarding; traffic and collision response; custody welfare awareness; court preparation; community engagement; professional conduct; digital systems and departmental procedures.

It also owns common refresher modules used by continuing professional development.

### 4.3 Continuing Professional Development School

Administers mandatory recurrent learning for **all serving officers, including the Chief**.

Each mandatory course defines its audience, version, validity period, due interval or date, attendance requirement, assessment requirement, renewal rule and recorded outcome.

Status model:
- NOT YET DUE
- DUE
- BOOKED
- IN PROGRESS
- COMPLETED
- OVERDUE
- REMEDIAL REQUIRED
- REBOOKED
- RENEWED

Missing a session is not automatically a failed assessment. It creates an overdue obligation and rebooking requirement. A failed assessment creates remedial learning and reassessment. A deferred assessment remains unresolved until reassessed.

Overdue training may be surfaced to the officer's supervisor or command through existing BP08/BP30 interfaces. Any restriction on duties must be decided by the appropriate command/qualification owner; the Academy must not silently remove operational authority.

Recurring subjects include legal and policy updates, professional standards, communication, first response, evidence handling, report quality, information handling, safety, specialist refreshers and role-specific recertification.

### 4.4 Supervisory Development School

Prepares officers for first-line supervision and develops existing supervisors. Programmes cover transition from peer to supervisor; task allocation; workload management; briefing, debriefing and handover; coaching; welfare and development; report review; incident supervision; complaint awareness; fair decisions; team leadership and conflict resolution.

Completion may be recorded as a supervisory-development qualification. BP07/BP08 remain responsible for career selection, rank and actual appointment.

### 4.5 Command College

The senior leadership institution for inspectors, senior officers, command staff, prospective senior leaders and the Chief.

Curriculum:
- command judgement and accountability;
- strategic planning and operational priorities;
- resource allocation and organisational capacity;
- incident command and multi-unit coordination;
- intelligence-led decision-making;
- institutional performance and public confidence;
- governance, policy and departmental reform;
- crisis leadership and continuity;
- interagency coordination;
- ethics, scrutiny and decision review;
- executive communication and briefing;
- succession planning and leadership development.

The Chief may attend, teach, sponsor or complete programmes. The Chief is not exempt from mandatory Academy learning. Command College completion does not appoint someone as Chief or extend an appointment.

### 4.6 Intelligence College — flagship specialist institution

The Intelligence College is a deep, prestigious specialist pathway, not a short awareness course. It develops officers from basic intelligence literacy through specialist analysis, intelligence support and senior intelligence leadership.

**Level I — Intelligence Foundations**
- intelligence versus evidence and information;
- source reliability and information evaluation;
- basic recording, grading and handling;
- intelligence requirements and collection gaps;
- chronology, association and linkage awareness;
- analytical objectivity and uncertainty;
- proportionate information handling in the fictional setting;
- concise intelligence briefings.

**Level II — Intelligence Practitioner**
- structured analytical thinking;
- hypothesis development and testing;
- source assessment and corroboration;
- pattern and trend analysis;
- entity, event and relationship analysis;
- timeline construction;
- intelligence report writing;
- confidence statements and alternative explanations;
- intelligence dissemination and tasking;
- avoiding bias, assumption and confirmation error.

**Level III — Senior Analyst**
- complex multi-source analysis;
- competing hypotheses and analytical challenge;
- network and association analysis;
- threat and risk assessment;
- strategic and tactical intelligence products;
- analytical quality assurance;
- briefing senior decision-makers;
- intelligence gaps and collection prioritisation;
- analytical review after major incidents;
- mentoring junior analysts.

**Level IV — Specialist pathways**
- organised-crime intelligence;
- serious-crime intelligence;
- public-safety and threat assessment;
- financial and economic intelligence;
- missing-person and vulnerability analysis;
- digital intelligence foundations;
- counter-corruption and integrity intelligence;
- geographic and temporal analysis;
- intelligence liaison and interagency products.

**Level V — Intelligence Leadership**
- intelligence unit leadership;
- intelligence requirements management;
- prioritisation and resource allocation;
- quality, timeliness and usefulness of products;
- intelligence governance and oversight;
- strategic assessment;
- briefing the Chief and command;
- institutional learning and analytical culture.

Progression requires prerequisite learning, attendance, assessed analytical products, scenario exercises and an authorised award. Use fictional datasets and generated NPC case material. Emphasise analytical judgement, evidence quality and decision support rather than detailed real-world surveillance tradecraft.

The College may offer foundation certificate, practitioner certificate, senior analyst diploma and intelligence leadership award. These are Academy qualifications, not automatic unit postings.

### 4.7 Detective and Investigations School

Develops investigators across introductory, intermediate, advanced and leadership levels. Subjects include investigation planning, lines of enquiry, interview planning and evaluation, witness and victim care, evidence assessment, case-file preparation, disclosure, court readiness, decision logs and complex case coordination.

Integrates with existing investigation and court workflows by reference. It does not create a second case-management system.

### 4.8 Forensic and Scientific School

Covers scene and exhibit awareness, evidence recognition and preservation, forensic submission and result interpretation, laboratory liaison, forensic reporting and limitations, contamination awareness, scientific reasoning and specialist forensic leadership. It does not replace evidence or forensic systems owned elsewhere.

### 4.9 Aviation and Flight School

A distinct Academy school and prestigious specialist pathway.

It provides aviation induction and eligibility assessment; ground school; aviation theory examinations; simulator and practical flight assessments; basic pilot progression; aircraft-type familiarisation and qualification; flight crew role training; navigation and mission-planning education at a game abstraction level; aviation safety and emergency-response exercises; recurrent flight checks; advanced electives; instructor and examiner development; and aviation leadership.

Fictional progression states may include Aviation Candidate, Flight Student, Qualified Pilot, Advanced Pilot, Flight Instructor and Aviation Examiner. These are Academy progression states, not police ranks.

Flight qualifications have issue dates, validity, renewal dates and assessment history. A lapsed qualification becomes expired and requires the appropriate refresher or reassessment before the relevant game role can be treated as current. BP06 or the relevant personnel interface remains authoritative for the personnel qualification register.

Aircraft access, assignment, dispatch and operational mission authority remain outside BP32. Passing flight school does not automatically assign an aircraft or authorise a mission.

### 4.10 Traffic and Road Policing School

Covers traffic law foundations, road safety, collision investigation foundations, vehicle examination awareness, pursuit decision-making at a high-level game abstraction, road-network coordination and specialist traffic supervision.

### 4.11 Public Order and Major Incident School

Covers crowd and event management, communication, public safety planning, incident coordination, de-escalation, command roles, multi-unit exercises and post-incident review. It focuses on decision-making and safe game abstractions, not detailed real-world tactical instruction.

### 4.12 Specialist Operations School

Supports specialist pathways such as search, response support, specialist incident coordination, protective-operations awareness and other fictional department-defined capabilities. Course content respects the ownership boundaries of operational blueprints.

### 4.13 Leadership, Excellence and Professional Development College

Provides advanced electives and high-prestige academic opportunities. Options include advanced report writing, analytical communication, negotiation, mentoring, instructor development, organisational improvement, strategic research, policy, specialist law updates, advanced investigation analysis, leadership and public administration.

Electives may award credits. Credits appear on the Academy transcript and may contribute to an Academy diploma or distinction. They do not automatically change rank, pay, appointment or deployment.

### 4.14 Honours and Decorations Office

Administers formal recognition for exceptional service, bravery, professionalism, leadership, distinguished contribution and major-operation achievement.

It maintains an award catalogue, criteria, operation-linked referrals, individual contribution summaries, recommendations, decisions, citations, issue records and service-record notification references.

The Office does not automatically award every participant in a major operation. A completed major operation creates an honours referral opportunity. Each nominated individual's contribution is assessed against the relevant award criteria. Different people on the same operation may receive different outcomes.

## 5. Major-operation medal workflow

This is a core Academy feature:

1. **Operation completion:** the owning operation/case/command system records that a major operation is complete.
2. **Referral:** a completion event or simple honours referral references the existing operation ID. No duplicate operation record is created.
3. **Nomination:** the player or NPC Director nominates an individual and records a concise contribution summary with supporting event/evidence references.
4. **Eligibility:** the Honours Office checks the award's stated criteria and the person's contribution.
5. **Assessment:** NPC assessors and the Honours Board evaluate NPC nominations. Where the player's officer is nominated, the player receives a meaningful decision/update.
6. **Decision:** approve, decline, defer for information, or recommend a different award level. Record the reason.
7. **Citation:** every approved award receives an individual citation explaining what the recipient did and why it met the criteria.
8. **Issue:** the Academy records the unique award reference, award date and issuing authority.
9. **Notification:** the officer is notified. The award and citation appear in the service/achievement record through the appropriate personnel interface.
10. **Presentation:** the NPC Director may stage a ceremony, commendation event or parade. Ceremony is flavour and does not block the award record.

Possible award classes:
- Letter of Commendation;
- Departmental Commendation;
- Meritorious Service Medal;
- Distinguished Service Medal;
- Bravery or Gallantry Decoration;
- Exceptional Leadership Decoration;
- Chief's Special Recognition.

The final catalogue and criteria are configurable game content. Each award has a clear standard, approving authority and citation requirement. A high award requires stronger evidence and exceptional contribution. Operation importance alone is insufficient.

A declined recommendation is not misconduct. A referral may be returned for more evidence. An issued award is never silently removed; correction requires a recorded review decision.

## 6. Course catalogue and academic model

The existing BP32 versioned course workflow remains the shared foundation.

Each course definition contains:
- unique course reference;
- school and programme;
- title and description;
- version;
- mandatory, elective or specialist classification;
- intended learner group and prerequisites;
- estimated duration or game-time requirement;
- attendance rule;
- learning outcomes;
- examination/practical assessment requirements;
- pass standard;
- credit value, if applicable;
- qualification awarded, if any;
- validity and renewal rule, if applicable;
- approval reference and responsible school.

A revised course creates a new version. Existing enrolments and historical awards remain tied to the version completed.

Course types: mandatory; recruit core; foundation; specialist; advanced; elective; refresher; remedial; instructor/examiner.

Assessment outcomes: PASS, FAIL, DEFERRED and NOT ATTEMPTED. Attendance remains a separate fact. A missed session does not itself mean the learner failed. A deferred assessment requires a further attempt or authorised resolution. A failed assessment may trigger remedial enrolment and reassessment.

Elective and advanced programmes may award credits. A diploma or distinction may require a defined combination of credits and required courses. Credits are academic recognition only; do not build a complex university credit-transfer engine.

## 7. Career-long learning lifecycle

1. Recruit intake and baseline learning plan.
2. Recruit School enrolment.
3. Mandatory attendance and practical exercises.
4. Examinations and assessments.
5. Graduation decision.
6. Foundation and role-specific development.
7. Recurring mandatory training cycles.
8. Supervisory or specialist pathway enrolment as appropriate.
9. Advanced electives and professional credits.
10. Command or specialist leadership development.
11. Continuing training and qualification renewals throughout service.
12. Retirement or departure closes future obligations while preserving the historical transcript.

Officers do not all follow the same path. A patrol officer may pursue traffic specialism; an investigator may enter Intelligence College; a pilot may pursue flight instructor status; a future commander may attend Command College. NPC officers follow varied pathways directed by the NPC Director.

## 8. NPC Director responsibilities

The NPC Director:
- operates Academy leadership and school heads;
- generates recruit cohorts and NPC enrolments;
- allocates instructors and assessors;
- schedules sessions and examinations;
- records NPC attendance and outcomes;
- creates reasonable variation in NPC performance;
- identifies overdue mandatory training;
- assigns remedial learning and rebooking;
- progresses NPC specialist pathways where justified;
- generates eligible honours nominations after major operations;
- assesses NPC contributions and prepares recommendations;
- arranges award presentations and notifications.

NPC activity should be varied but traceable. The NPC Director must not invent a player's examination pass, qualification, award or graduation without a recorded event.

## 9. Player-facing experience

The player should not operate a large administrative console. A compact command family exposes the institution:

- academy — overview, current status and available schools;
- academy schools — list schools and colleges;
- academy school <school-ref> — school description, programmes and NPC leadership;
- academy courses [school-ref] — available courses;
- academy course <course-ref> — prerequisites, version, schedule and assessment;
- academy transcript — training, qualifications, credits and honours;
- academy progress — recruit, mandatory and specialist pathway progress;
- academy enrol <course-ref> — request enrolment for the player's officer;
- academy schedule — upcoming sessions, examinations and due obligations;
- academy mandatory — due, booked, overdue and remedial learning;
- academy pathway <pathway-ref> — progression requirements and completed stages;
- academy credits — elective credits and distinctions;
- academy honours — referrals, nominations, decisions and issued awards;
- academy award <award-ref> — award criteria and description.

The existing training commands remain valid for underlying course-record operations and NPC/admin actions. The Academy interface calls the existing workflow rather than creating a second training engine.

Administrative actions are performed by appropriate NPC Academy roles or explicit player authority: approve course versions, enrol NPC learners, record attendance, submit assessments, approve graduation, issue qualifications, create honours referrals, record decisions and issue medals.

Every response should explain what happened, what remains, who is responsible and the next available action.

## 10. Integration boundaries

| Blueprint | BP32 relationship |
|---|---|
| BP03 People | Uses canonical person references; creates no duplicate identities. |
| BP04 World/property | Uses existing Academy facility references; creates no parallel property register. |
| BP05 Chief appointment | Provides command education; does not appoint or renew the Chief. |
| BP06 Personnel | Supplies qualification and award evidence to the authoritative personnel record. |
| BP07 Career | Supplies learning evidence for career consideration; does not promote. |
| BP08 Units/deployment | Supplies role-relevant qualification evidence; does not post or deploy. |
| BP09 Equipment/facilities | Uses existing facility/equipment references. |
| BP15 Investigation/chronology | References existing learning examples and operation completion; duplicates no case record. |
| BP25–BP29 Justice | Provides relevant training; changes no arrest, custody, court or correction outcome. |
| BP30 Governance | Uses approval and authority references for course and award decisions. |
| BP31 Standards | Accepts remedial-training referrals; does not decide misconduct findings. |
| BP37 Simulation time | Supplies game time for due dates, validity and sessions. |
| BP38–BP39 Persistence | Own future durable persistence and restart recovery. |
| BP43 Evidence | Supplies reproducible acceptance evidence. |

### Major-operation integration

The operation-owning blueprint emits or exposes a completion reference. BP32 consumes it for an honours referral. This is a small event/reference handoff, not a new operation manager or duplicate operation database.

### Personnel integration

When a qualification or decoration is approved, BP32 produces award evidence and a reference. BP06 or the appropriate personnel interface records it in the officer's service history. BP32 remains the academic/honours source, not a second personnel master.

## 11. Fairness and progression rules

- A recruit who fails receives a clear result and a remedial route.
- A missed mandatory session creates an overdue obligation and rebooking route.
- A failed recurrent assessment creates remedial learning and reassessment.
- A deferred result remains open and visible.
- Prerequisites are explained before enrolment.
- No qualification exists before an authorised award.
- An expired qualification is visibly expired and requires the defined renewal.
- An officer may decline an elective unless it is required for a chosen pathway or role.
- A specialist qualification does not guarantee a specialist posting.
- A medal nomination is not a medal; decision and citation are separate.
- NPC officers follow the same course and award standards as the player's officer.

## 12. Calendar, events and reports

Use simulation ticks to schedule recruit intakes, graduation, recurring mandatory training, specialist cohorts, examinations, Command College programmes, flight assessments, recurrent checks, instructor development, academic review and honours-board meetings.

The calendar remains lightweight. The player sees relevant events and obligations; NPC scheduling uses simple due-date checks rather than timetable optimisation.

The Academy overview shows recruit cohort readiness, player's upcoming and overdue training, current qualifications and expiry, specialist pathway progress, elective credits, pending results, honours referrals and a short NPC activity summary. Department-level NPC reports may show completion rates, overdue obligations, school activity and capacity issues. These are game context, not an HR analytics platform.

## 13. Formal acceptance and supplementary scenario coverage

The official BP32-AT catalogue contains **10 formal criteria** in the streamlined acceptance catalogue: training catalogue; eligibility; enrolment and attendance; assessment; qualification award; competency records; remediation and appeal; instructor/resource capacity; NPC training; and persistence/evidence. All ten passed. The following 14 Academy scenario groups provide detailed coverage mapped to those ten criteria; they are not additional formal sign-off criteria.

1. **Scenario group 01 Institution and schools:** overview exposes Academy leadership and defined schools/colleges.
2. **Scenario group 02 Recruit intake:** a new recruit enters a cohort and receives a structured learning plan.
3. **Scenario group 03 Recruit graduation:** graduation is blocked until mandatory modules, attendance and assessments are satisfied and authorised.
4. **Scenario group 04 Shared course engine:** course versions, enrolment, attendance, completion, assessment and qualification award reuse existing BP32 workflow.
5. **Scenario group 05 Mandatory recurrent learning:** obligations apply across all ranks including Chief and support due, booked, overdue, remedial, rebooked and renewed states.
6. **Scenario group 06 Supervisory and command development:** programmes have visible prerequisites, progress and completion.
7. **Scenario group 07 Intelligence College:** progressive foundation-to-leadership pathway with assessed analytical learning and specialist branches.
8. **Scenario group 08 Specialist schools:** investigations, forensic, traffic, public-order and specialist-operations pathways exist without duplicating operational systems.
9. **Scenario group 09 Aviation and Flight School:** flight pathway, examination, qualification, recurrent check and expiry are represented.
10. **Scenario group 10 Advanced electives and credits:** optional advanced courses record credits and distinctions without automatic career changes.
11. **Scenario group 11 Honours referral:** major-operation completion can create a referral linked to the existing operation reference.
12. **Scenario group 12 Individual award assessment:** nominees are assessed against criteria; presence on an operation alone does not guarantee an award.
13. **Scenario group 13 Medal issue and notification:** approved awards have individual citation, issue record and notification.
14. **Scenario group 14 NPC operation and traceability:** NPC Director operates learners, instructors and assessors; records preserve course version, authority, evidence and in-game time.

Each of the ten official BP32-AT criteria has focused, fast tests. The 14 scenario groups and detailed curriculum checks remain supplementary regression coverage. Do not expand beyond ten formal criteria without an explicit reason.

## 14. Phased implementation

**Phase 1 — Correct the record and preserve the base**
- Reclassify the old compact baseline from COMPLETE to IN PROGRESS.
- Preserve current course registration, enrolment, attendance, completion, assessment and qualification award workflow.
- Record this institutional design as governing BP32 scope.
- Make no production database changes.

**Phase 2 — Academy shell and school catalogue**
- Add Academy overview, school list and school detail.
- Seed schools and programmes as simple catalogue data.
- Reuse existing training records and parser conventions.

**Phase 3 — Recruit School**
- Add recruit cohort, mandatory modules, examination/practical results and graduation gate.
- Connect through existing person/career references only.
- Prevent incomplete recruits being treated as graduates.

**Phase 4 — Mandatory continuing learning**
- Add due dates, recurring obligations, overdue state, rebooking, remedial training and renewal.
- Apply to every rank including Chief.
- Reuse BP37 simulation time and existing attendance/assessment.

**Phase 5 — Leadership and specialist pathways**
- Add Supervisory School and Command College.
- Implement Intelligence College as the flagship deep pathway.
- Add investigations, forensic, traffic, public-order and specialist school catalogues.
- Add Aviation and Flight School with qualification validity and recurrent checks.

**Phase 6 — Electives and credits**
- Add elective enrolment and course credits.
- Add simple diploma/distinction thresholds.
- Do not create a separate credit engine.

**Phase 7 — Honours and Decorations**
- Add award catalogue, major-operation referral, individual nomination, NPC assessment, decision, citation, issue and notification.
- Connect to existing operation completion and personnel service-record references.
- Create no duplicate operation or personnel records.

**Phase 8 — Acceptance and status**
- Run the ten official BP32-AT criteria and the 14 supplementary scenario groups.
- Verify player and NPC flows.
- Reconcile specification, acceptance catalogue, crosswalk and Actions evidence.
- Only then mark expanded BP32 COMPLETE.

## 15. Explicit non-goals

This design does not authorise production Neon uploads, migrations, seeds or writes; Vercel builds or deployments; a multi-user academy platform; a real-world police training compliance product; a separate database or service per school; duplicate personnel, case, operation, property or deployment systems; a complex learning-management system; audio, video, bodycam or mandatory graphical interfaces; automatic promotion, appointment, deployment or operational authority from a course; automatic medals for every operation participant; or excessive acceptance catalogues and long-running tests.

## 16. Completion definition

BP32 is complete only when the expanded Academy is a coherent playable institution: recruits can enter and graduate; all ranks including the Chief have recurring mandatory learning; officers can pursue supervisory, command and specialist pathways; Intelligence College and Aviation/Flight School have meaningful progression; electives award recorded credits; major operations can produce individual honours assessments and issued medals; NPC staff run the institution; and all ten official BP32-AT acceptance criteria pass with evidence.

The earlier compact training workflow is valuable, retained and extended. Completion is supported by the ten official BP32-AT criteria and the linked 55-test evidence.

---

**Design decision:** This document is the governing expanded BP32 design baseline. Implementation is COMPLETE. The ten official BP32-AT criteria and 55 focused tests passed in GitHub Actions run 48598029124.


---

## 17. Expanded curriculum and playable training catalogue — 10 December 2026

The initial Academy content layer is now represented by a data-driven catalogue in
`runtime/bp32_academy_programmes.py`. It remains a single shared course engine,
not a separate engine or service for each school.

### 17.1 Course scale and structure

The catalogue currently contains **210 distinct course entries** across the 14 schools
and offices. Each course carries:
- stable course reference and school owner;
- category: mandatory core, mandatory recurrent, leadership, specialist or elective;
- class level 1–5: Foundation, Practitioner, Advanced, Specialist and Leadership;
- eligible cadre;
- mandatory/elective designation;
- indicative duration in weeks;
- academic credit value;
- delivery style: classroom, seminar, workshop, scenario, field practical or simulator;
- assessment style: knowledge test, practical, scenario review, portfolio or oral board.

Course catalogue entries become real learner records through the existing BP32 engine.
The Academy enrolment command registers the catalogue course version once, then enrols
the learner. Attendance, completion, assessment, qualification award and transcript
credit remain separate stages.

### 17.2 Cadres

The initial cadre register contains 15 learning audiences:
Recruit, Constable, Investigator, Intelligence, Forensic, Traffic, Aviation,
Public Order, Specialist Operations, Supervisor, Middle Command, Senior Command,
Instructor, Assessor and Honours Staff.

Course eligibility is descriptive game curriculum data. It does not appoint an officer
to a cadre, change their rank or grant an operational posting.

### 17.3 Recruit School: twelve-month initial programme

Recruit School now has 24 mandatory course modules and a fixed twelve-month structure:
- **Months 1–6 — Academy phase:** classroom foundations, seminars, workshops,
  simulator practice, written examinations, scenario assessment and supervised
  practical work.
- **Months 7–12 — supervised field phase:** mentored field placements, coached
  observations, patrol and dispatch scenarios, report and evidence exercises,
  community contact, review meetings and final field assessment.

The recruit cannot graduate merely by completing the original short module list.
Graduation requires all 24 course assessments to pass, all six Academy months and
all six field months to be recorded, seven required practical categories to meet
the pass mark, and an authorised graduation decision.

The seven practical gates are communication, radio, patrol, incident response,
reporting, driving simulation and an integrated final exercise. Failed practicals
can be reassessed; the latest recorded result controls the gate. The programme is
designed to represent a year of game progression without requiring the player to
wait through twelve real-world months.

### 17.4 Simulator and practical activity

The first practical catalogue contains:
- 100 range-simulator scenarios, spanning baseline accuracy, consistency,
  simulated judgement, target identification in a safe game scenario, decision
  discipline, low-light and moving-target simulators, team communication,
  stress management and qualification assessment.
- 100 drone/sUAS simulator scenarios, spanning simulator checks, navigation,
  weather judgement, endurance planning, observation and note quality, mapping,
  simulated search-area coverage, lost-link response, privacy/data handling and
  post-flight review.

Each scenario has a stable reference, level, title and indicative duration.
Player results are scored from 0–100 and recorded with NPC instructor attribution,
in-game tick and player notes. A score of 70 is a pass; lower scores are recorded
for remedial practice. These are abstract fictional game exercises, not real-world
flight or weapons instructions.

### 17.5 Career-long mandatory learning

Ten mandatory recurrent requirement families are catalogued. The shared obligation
workflow supports:
- audience matching, including every rank and separate supervisor/executive/specialist
  requirements;
- due and overdue state;
- booking and rebooking;
- pass and renewal with a new due month;
- failed assessment and remedial-required state;
- deferred assessment and later booking;
- attempt history.

The Chief is included in the all-ranks requirements and has an additional executive
command/governance requirement. The Academy reports training state; it does not
silently suspend an officer or remove operational authority.

### 17.6 Electives and credits

A learner may enrol on a catalogue course, complete the shared training workflow,
pass assessment and receive an authorised qualification. The Academy can then add
the course's published credits to that officer's transcript. Duplicate credit claims
against the same learner record are rejected. Credits and distinctions do not
automatically promote or post an officer.

### 17.7 Honours and decorations

A nomination is linked to one operation and one named NPC/player nominee. The
Honours Office records award class and reason, then requires separate contribution
and criteria scores from an assessor. Both scores must reach 70 before a nomination
can be recommended. A recommendation is not an award: issue still requires an
authority and an individual citation. An officer's mere presence on an operation
does not qualify them automatically.

### 17.8 Accepted implementation boundary

Implemented and verified in the game runtime:
- 14-school institutional catalogue and 210 course entries;
- 15 cadres, five class levels, five course categories, delivery and assessment metadata;
- ten recurrent mandatory requirement families, including every rank and Chief;
- due, overdue, booked, remedial, deferred and renewed training states;
- 24 mandatory Recruit School modules, month-by-month twelve-month plan, six Academy months, six supervised field months, seven practical gates and authorised graduation;
- BP07 career-handoff reference on successful recruit graduation;
- 100 range and 100 drone simulator exercises;
- catalogue enrolment, attendance, completion, assessment, qualification and transcript credit through the shared BP32 engine;
- five-level specialist pathway prerequisites and learner pathway display;
- individual operation-linked honours referral, contribution/criteria assessment, authorised medal issue and individual Academy notification;
- NPC staff, school timetables, monthly NPC Director cycles and 13 representative NPC learners progressing through the shared training engine, including failure and remedial retry.

**Formal acceptance:** BP32-AT-01–BP32-AT-10 all pass. The dedicated scenario suite and existing BP32 regression suites completed **55/55 tests successfully** in GitHub Actions run [48598029124](https://github.com/Joshuaogri/saltwater/actions/runs/48598029124). Evidence is recorded in docs/implementation/test-evidence/BP32-EXPANDED-ACADEMY-ACCEPTANCE-RUN-0001.md.

The Academy is an in-session game system. It does not create a second database or claim durable restart persistence. BP06 retains ownership of the personnel qualification register; BP07 retains promotion/career decisions; BP08 retains unit posting; BP37 owns simulation time; BP38/BP39 own durable records and recovery; BP41 owns department-wide notification delivery. BP32 provides exact qualification evidence, a BP07 handoff reference and an Academy-local award notification.

These ownership boundaries do not block BP32 completion. They prevent BP32 from duplicating other blueprints' systems.

### 17.9 NPC Director activity and five-level pathway progression

The Academy has a game-native NPC staff register covering commandant and deputy,
school directors, registrar, chief instructor, honours director, school instructors,
assessors, flight instructors and drone-simulator instructors. The NPC Director
runs a repeatable monthly Academy cycle report covering recruit teaching, serving-rank
CPD, specialist practicals, moderated examinations and remedial rebooking. A cycle
is idempotent for its month and does not create duplicate activity when inspected
again. School timetables allocate course sessions and NPC instructors.

Specialist course enrolment uses a five-level prerequisite rule: a learner must hold
at least one qualification at the preceding level in the same school before enrolling
at the next level. The player can inspect a person's pathway to see completed levels,
locked/unlocked levels, course qualifications and earned credits. This applies to
Intelligence, Aviation and the other specialist colleges while retaining the same
shared course and qualification engine.


### 17.10 Formal acceptance coverage

The 14 supplementary Academy scenario checks are maintained in
`tests/pkg001/test_bp32_acceptance.py`. It is intentionally separate from the
larger detailed curriculum regression suite. The formal checks cover the Academy
and schools, recruit intake and graduation gate, shared course engine, all-rank
mandatory learning, leadership programmes, Intelligence College, specialist schools,
Aviation, elective credits, honours referral, individual award assessment, medal
issue/notification and NPC Director operation. A supplementary practical-catalogue
check verifies the 100 range and 100 drone simulator scenarios.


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
materialised. NPC learner progress, eligibility, course results, recruit cohorts and monthly cycle
idempotency are snapshotted through the existing BP38 RecordStore interface. The
default adapter is in-memory; the existing PostgresRecordStore can be injected for
durable saves. No production Neon connection is configured.


### 17.11 Twelve-month Recruit School calendar

The Recruit School cohort record exposes the full month-by-month plan rather than
only a pair of counters.

| Month | Phase | Principal focus |
|---:|---|---|
| 1 | Academy | Induction, public service, ethics, standards and teamwork |
| 2 | Academy | Law, powers, rights, responsibilities and decision-making |
| 3 | Academy | Communication, de-escalation, safeguarding and victim care |
| 4 | Academy | Radio, dispatch, patrol observation and traffic foundations |
| 5 | Academy | Reports, evidence awareness, scene preservation and investigation |
| 6 | Academy | First response, driving awareness, range/drone awareness and final Academy board |
| 7 | Field | Field induction, mentor assignment and observation shifts |
| 8 | Field | Supervised public contact and community engagement |
| 9 | Field | Supervised patrol, dispatch, radio and road safety |
| 10 | Field | Incident response, scene preservation and evidence |
| 11 | Field | Witness care, interview foundations, safeguarding and case files |
| 12 | Field | Integrated supervised service, mentor recommendation and final field board |

Each month has a defined practical or review. The game advances the programme by
simulation months, so a player can progress without real-world waiting.


## Final BP32 completion record

**Status: COMPLETE**

- Formal acceptance: BP32-AT-01–BP32-AT-10 — 10/10 PASS.
- Focused verification: 55/55 tests PASS.
- Evidence: [GitHub Actions run 48598029124](https://github.com/Joshuaogri/saltwater/actions/runs/48598029124).
- Evidence record: docs/implementation/test-evidence/BP32-EXPANDED-ACADEMY-ACCEPTANCE-RUN-0001.md.

The completed scope is the approved single-player Saltwater Academy simulation.
All other learners, instructors, assessors and Academy officials are NPCs operated
by the NPC Director. No production Neon write or Vercel operation was performed.


## 18. Final completion record

**Status: COMPLETE**  
**Acceptance evidence:** GitHub Actions run 48598029124.  
**Formal acceptance:** BP32-AT-01–BP32-AT-10 — 10/10 PASS.  
**Focused tests:** 55/55 PASS.

The Academy's approved single-player game scope is implemented. It has 210 courses,
14 schools/offices, 15 cadres, five levels, mandatory recurrent learning for every
rank including Chief, a twelve-month recruit programme, 200 range/drone simulator
scenarios, specialist progression, transcript credits, individual honours and
NPC Director-driven monthly learner activity.

Recruit graduation records a BP07 career-handoff reference; it does not make a
promotion or posting decision. Academy award notifications are recorded locally.
The default game runtime uses the in-memory BP38 RecordStore adapter; the same
interface supports the existing PostgresRecordStore for durable saves and recovery.
No production Neon writes, migrations, imports or seeds, and no Vercel operation
were performed.


## 19. 200-family university-scale Academy curriculum

The Academy now has 20 departments and 200 populated skill families. Every
family has a distinct title, cadre, purpose, curriculum topics, practical focus,
assessment method and ten staged scenario briefs. Each family also has five actual
versioned BP32 courses, one at each level, giving 1,000 new skill courses and
1,210 total courses when added to the original 210. Each skill course has four
syllabus modules with a lesson, learning outcome and assignment, for 4,000
levelled teaching blocks. Scenario progression runs
from foundation diagnostic, guided workshop and instructor demonstration through
individual practical, NPC team exercise, complication round, peer quality review,
applied case study, advanced assessment and faculty capstone. This adds 2,000
skill scenarios; the original 100 range and 100 drone scenarios remain unchanged,
for 2,200 practical scenarios overall. Five levels are
available: Foundation, Practitioner, Advanced, Specialist and Leadership.

The departments are Recruit Foundations; Patrol and Community; Communications
and Dispatch; Driving and Transport; Physical Education and Human Performance;
Emergency Response and Rescue; Detective and Investigations; Forensic and
Scientific; Intelligence Analysis; Intelligence Research and Governance; Digital
Investigations; Traffic and Road Safety; Public Safety and Events; Aviation and
Remote Systems; Marine and Port Policing; Safeguarding and Victim Care; Leadership
and Management; Law, Ethics and Professional Standards; Specialist Support and
Technical Services; University Studies and Research; and Academy Administration
and Registrar. This list currently contains 21 named labels because Recruit
Foundations is separately counted from the 20 department groups in the code only
when school labels are expanded; the authoritative count is 20 department groups
and 200 families.

### Physical education and game progression

The physical education school includes a Saltwater Jogging League, interval and
sprint track, Academy Aquatics, Strength Hall, Jump and Coordination Studio,
Obstacle Challenge, Mobility and Recovery Studio, virtual cycling, team sport
league, trail and hill endurance, core stability and whole-person wellbeing.
NPC cohort standings, distance points, technique stars, badges, medals, streaks,
personal bests and teamwork rewards make activity playable. Scoring rewards
controlled technique, sustainable pacing, recovery and sportsmanship; unsafe
extreme challenges are not rewarded.

### University-style delivery and bureaucracy

The weekly schedule runs Monday to Saturday. It includes muster and weekly
objectives, lectures, seminars, tutorials, practical laboratories, specialist
simulators, research and library time, physical education, assessments, debriefs,
mentoring, remedial clinics and optional enrichment. The Saturday programme is
optional and supports clubs, sport, catch-up and instructor office hours.

Institutional roles include Academy Commandant, Deputy Commandant, Academic
Registrar, deans for Recruit, Professional, Intelligence, Specialist and Physical
Education studies, Heads of School, Faculty Board, Examination Board, Student
Support Office, Library and Research Office, and Honours and Graduation Office.
These are NPC-run game offices. The existing BP32 engine remains responsible for
course enrolment, attendance, completion, assessment and qualification records;
the new catalogue does not create parallel registries or a second engine.

### Intelligence College

The Intelligence College is designed as a demanding graduate-level analytical
institution. It teaches intelligence requirements, source reliability, structured
analytic reasoning, link and relationship analysis, patterns and trends, timelines,
geospatial and financial analysis, threat/harm assessment, strategic forecasting,
information quality, bias challenge, confidence and uncertainty, product design,
executive briefings, information governance and oversight. Students work with
fictional case packs and generated NPC material, defend competing explanations,
record gaps and caveats, and brief simulated senior command. The curriculum aims
for elite academic depth without teaching covert operational methods.

### Recruit and career-long education

The existing 24-module, twelve-month recruit programme remains six months at the
Academy followed by six months supervised field learning. The new families are
electives and specialist routes across the career, not an expectation that every
recruit completes all 200. Eligibility, prerequisites, cadre, level, timetable,
instructor capacity and facility availability determine enrolment. Existing range
and drone banks remain 100 scenarios each.


## 20. Expansion verification

The 200-family expansion passed focused GitHub Actions verification:
[run 48603278107](https://github.com/Joshuaogri/saltwater/actions/runs/48603278107).
Compilation passed and all 64 BP32 tests passed in 0.084 seconds. The evidence
record is
[BP32-200-FAMILY-ACADEMY-EXPANSION-VERIFICATION-0001](../implementation/test-evidence/BP32-200-FAMILY-ACADEMY-EXPANSION-VERIFICATION-0001.md).

Verified counts: 200 skill families, 1,000 levelled skill courses, 4,000
course syllabus modules, 2,000 new skill scenarios, 2,200 total practical
scenarios including the retained range/drone banks, 12 fitness programmes,
a six-day university timetable and 14 governance offices. The new skill
courses use the original BP32 enrolment, attendance, completion, assessment
and qualification engine. Fitness sessions award XP, points, personal bests,
streaks and badges. No production Neon upload or Vercel operation.
