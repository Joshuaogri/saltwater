# BP-32 — Training and Development

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PENDING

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
