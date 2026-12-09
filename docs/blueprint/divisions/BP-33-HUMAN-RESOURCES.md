# BP-33 — Human Resources

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PENDING

## Simple operating model

BP33 records employment administration, approved leave and actual attendance. It references existing BP03 people and BP04 employers; it does not create duplicate people or employer records. The player controls their own officer's choices. The NPC Director handles NPC employers, managers and HR staff.

## Ownership

- BP03 owns people and population accounting.
- BP04 owns employers, businesses and workplaces.
- BP05 owns police posts, rank and authority.
- BP06 owns police personnel dossiers; BP07 owns police career decisions.
- BP08 owns duty rosters, assignments and deployment.
- BP10 owns field activity.
- BP32 owns police training and qualifications.
- BP34 owns payroll calculations, benefits accounting and ledger posting.
- BP37 owns simulation time; BP38/BP39 own future durable storage.

## Compact workflow

1. Reference an existing employment record.
2. Record an authorised leave decision with category, policy and simulation-time interval.
3. Cancel approved leave only with a recorded authority; retain the original decision.
4. Record actual attendance against a planned shift, including status and actual times.
5. Mark attendance reported, verified, disputed or unverified.
6. Expose verified attendance as an input to BP34; BP33 never calculates or posts pay.

## Rules

- Approved leave changes availability; declined leave does not.
- Leave intervals use simulation ticks and do not progress while the game is paused.
- Actual attendance does not rewrite BP08's planned roster or imply operational deployment.
- Reported attendance is not automatically verified or payable.
- Employment, leave and attendance records reference existing person/employment IDs.
- Every action has a unique event ID, player/NPC Director attribution and monotonic simulation tick.
- No off-screen progression, hidden-truth access, unsolicited investigation hints, media or real-world identity checks.
- No Neon writes, migrations, imports or uploads. Durable persistence remains within the later canonical records work.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
