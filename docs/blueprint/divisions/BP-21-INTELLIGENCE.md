# BP-21 — Intelligence

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation status:** COMPACT_EXECUTABLE_BASELINE  
**Verification status:** PENDING_AUTOMATED_WORKFLOW

## Simple game model

BP21 stores intelligence reports, separate evaluations, analytical summaries and controlled dissemination. The user is the only human player; the existing NPC Director controls all NPC roles.

- Receive a report with its source reference, origin reference (if known), handling restriction and receipt tick.
- Assess source reliability separately from the credibility of the information. Every grade records its framework, caveat, actor and time.
- Link BP10/BP11/BP17/BP19/BP20 and other records by reference only. A link does not prove corroboration.
- Create an analytical product from exact item references. Preserve alternative explanations, confidence, gaps and limitations.
- Disseminate with an explicit recipient, purpose and restrictions.
- Supersede or withdraw an item without deleting its prior version.

## Ownership and safeguards

- BP15 owns cases; BP16 owns investigative tasks; BP18 owns suspect/offender roles; BP20 owns surveillance observations; BP23 owns exhibits. BP21 never takes over these records.
- Intelligence is not evidence, fact, proof, guilt or a court finding. It never automatically creates cases, tasks, suspects, warrants or arrests.
- Source reliability and information credibility are separate. Repeated copies of one originating claim are not automatically independent corroboration.
- Preserve uncertainty, conflicting accounts, caveats and exculpatory explanations.
- No demographic or sensitive characteristic is a suspicion proxy. No automatic guilt or risk score, suspect ranking or next-step recommendation.
- BP14 hidden occurrence truth is inaccessible. No intelligence product or metadata may leak the culprit; only the exact standalone `bingo` trigger can reveal hidden truth.
- No audio/video or binary storage. No background processing while the player is absent.
- BP38/BP39 own durable storage; this compact baseline is database-free. No Neon writes or migrations.

## Implementation and tests

- Runtime: `runtime/bp21_intelligence.py`
- Focused tests: `tests/pkg001/test_bp21_intelligence.py` (9 tests)
- Test group added to `.github/workflows/saltwater-fast-feedback.yml`.

Detailed source identity compartmentation, versioned grading configuration, access-control enforcement, formal review/retention, intelligence requirements/tasking, large-scale collation, and persistent BP38/BP39 integration remain with their owning blueprints. This is a compact executable baseline, not a claim that every original BP21 design criterion is complete.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
