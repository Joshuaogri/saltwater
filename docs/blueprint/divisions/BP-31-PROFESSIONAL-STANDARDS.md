# BP-31 — Professional Standards

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Status:** COMPLETE — compact single-player gameplay scope
**Automated verification:** PASSED — BP31 domain and player-interface tests, plus compile, in GitHub Actions run `48556931074`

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


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.

## Player-facing compact workflow

The existing BP31 runtime is now connected to the text-first player interface through `standards`. The player can file a complaint or internal referral and link allegation/source references; NPC Director-controlled standards staff handle screening, investigation, review, findings and outcomes.

- `standards list` and `standards show <matter-id>`
- `standards create <matter-id> <COMPLAINT|INTERNAL_REFERRAL> <subject-ref[,subject-ref]> "<reason>"`
- `standards allegation <matter-id> <allegation-ref> "<reason>"`
- `standards source <matter-id> <source-ref> "<reason>"`
- `standards status <matter-id> <SCREENING|ACCEPTED|REFERRED|CLOSED|INVESTIGATING|REVIEW|DECIDED> "<reason>"`
- `standards finding <matter-id> <allegation-ref> <SUBSTANTIATED|NOT_SUBSTANTIATED|INCONCLUSIVE> <source-ref[,source-ref]> "<rationale>" "<reason>"`
- `standards outcome <matter-id> <NO_ACTION|GUIDANCE|REFERRAL_TO_DISCIPLINE|REMEDIAL_RECOMMENDATION> <authority-ref> "<reason>"`

The workflow preserves the distinction between allegation, finding and outcome; a finding must cite source references already linked to the matter. It reuses the existing BP31 runtime and simulation clock. No duplicate service or database was added.

Focused verification run `48556931074` passed compilation and both BP31 domain/player-interface suites. The compact completion is in-session only; durable restart persistence, Neon writes, and automatic changes to personnel or career records are not claimed. Those downstream owners retain their own authority.
