# BP-27 — Legal Processes

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PASSED — GitHub Actions run [48552608594](https://github.com/Joshuaogri/saltwater/actions/runs/48552608594), job `fast-legal-processes` (both BP27 test modules passed).

## Simple operating model

BP27 handles the short legal workflow between a police case and court. The player may submit a referral. NPC legal staff, controlled by the NPC Director, may authorise a charge, decline it or defer the decision. An authorised charge can be sent to BP28.

## Ownership

- BP15 owns the police case.
- BP18 owns suspect/person roles.
- BP25 owns arrest and warrant decisions.
- BP26 owns operational custody and detention.
- BP27 owns legal referrals, charge decisions and disclosure source references.
- BP28 alone owns courts, hearings, judicial rulings, verdicts and court orders.
- BP23/BP24 remain owners of exhibits and forensic reports.

## Compact workflow

1. Create a legal referral linked to an existing case, person, offence and source references.
2. Submit the referral for NPC legal review.
3. NPC legal staff record one outcome: CHARGE, NO_CHARGE or DEFER.
4. An authorised charge receives a separate charge reference.
5. Add disclosure references to exact source versions; BP27 does not copy source material.
6. File an authorised charge with BP28 using a court and filing reference.

## Rules

- A referral or charge is not a finding of guilt.
- Arrest does not automatically create a charge.
- No charge, defer and charge are distinct outcomes.
- All actions record a unique event ID, actor and monotonic in-game tick.
- Only the player or NPC Director may act; all NPC legal roles are NPC Director-controlled.
- No hidden-truth access, real-world legal identity checks, audio/video, automatic prosecution or off-screen progression.
- Text-first, lightweight and reference-only. No database persistence or Neon writes; durable storage remains BP38/BP39.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.


## Completion record

**Status: COMPLETE — compact single-player gameplay scope.** The existing legal referral, NPC decision, disclosure-reference and court-filing workflow is implemented and its focused tests pass. This does not claim durable restart persistence, full disclosure scheduling/redaction, or production Neon changes; broader shared-platform work remains deferred.
