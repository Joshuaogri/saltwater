# BP-32 — Training and Development

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Status:** COMPLETE — compact single-player gameplay scope
**Automated verification:** PASSED — BP32 domain and player-interface tests, plus compile, in GitHub Actions run `48557408804`

## Simple operating model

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

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.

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
