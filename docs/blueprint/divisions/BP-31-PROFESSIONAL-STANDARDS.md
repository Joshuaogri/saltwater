# BP-31 — Professional Standards

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PENDING

## Simple operating model

BP31 records complaints and conduct concerns, screens and accepts matters, links allegations and source records, records findings, and records a separate institutional outcome. The player is the only human player. The NPC Director controls NPC complainants, investigators, reviewers and standards decision-makers.

## Ownership

- BP03 owns person identity.
- BP06 owns personnel records.
- BP07 owns career and appointment consequences.
- BP11/BP12 own dispatch and operational incident records.
- BP15/BP16 own criminal cases and investigations.
- BP19 owns interview records; BP23 owns exhibit custody.
- BP30 owns institutional governance and policy.
- BP31 owns professional-standards matters, allegations, findings and standards outcomes.
- BP32 owns training; BP33 owns HR/employment; BP37 owns simulation time; BP38/BP39 own future persistence.

## Compact workflow

1. Receive a complaint or internal referral as a matter.
2. Add one or more allegation references and link source records without copying or changing them.
3. Screen, accept, refer or close the matter.
4. Investigate and submit it for review.
5. Record a finding for each allegation: SUBSTANTIATED, NOT_SUBSTANTIATED or INCONCLUSIVE.
6. Record a separate outcome: NO_ACTION, GUIDANCE, REFERRAL_TO_DISCIPLINE or REMEDIAL_RECOMMENDATION.

## Rules

- An allegation is not a finding; a finding is not a disciplinary sanction.
- A referral does not automatically change an officer's personnel or career record.
- Findings must cite source references already linked to the matter.
- Original source records remain owned by their source divisions.
- No automatic guilt inference, hidden-truth access, unsolicited investigative hints or off-screen progression.
- All NPC actions are controlled by the NPC Director; player and NPC Director actions are attributed.
- Text-only, append-only event history, unique event IDs and monotonic simulation ticks.
- No Neon writes or database persistence in this compact runtime baseline.
