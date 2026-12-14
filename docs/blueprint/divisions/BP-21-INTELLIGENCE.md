# BP-21 — Intelligence

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation status:** PARTIAL  
**Verification status:** FAST_FEEDBACK_PASSED — 30/30 jobs on `main`

## Simple game model

BP21 stores intelligence reports, separate evaluations, analytical summaries and controlled dissemination. The user is the only human player; the existing NPC Director controls all NPC roles.

- Receive a report with its source reference, origin reference (if known), handling restriction and receipt tick.
- Assess source reliability separately from the credibility of the information.
- Link BP10/BP11/BP17/BP19/BP20 and other records by reference only. A link does not prove corroboration.
- Create an analytical product from exact item references, preserving confidence, explanation, caveat, gaps and limitations.
- Disseminate with an explicit recipient, purpose and restrictions.
- Supersede or withdraw an item without deleting its prior version.

## Player commands

The existing player interface exposes:

- `intelligence list` and `intelligence show <item-or-product-id>`
- `intelligence receive` to register a report
- `intelligence evaluate` to record source reliability or information credibility separately
- `intelligence link` to attach a reference
- `intelligence product` to create an analytical product from selected reports
- `intelligence disseminate` to record a recipient, purpose and restrictions
- `intelligence supersede` and `intelligence withdraw` to preserve report history

These commands reuse `runtime/bp21_intelligence.py` through `runtime/player_interface.py`; no new engine or database schema was introduced. Current player-interface item, product and dissemination collections are in-session only. They do not establish restart recovery or durable BP38/BP39 persistence. The player product command accepts the original single-hypothesis form or multiple alternatives in the explanation field using `ID|CONFIDENCE|EXPLANATION|CAVEAT;...`; each alternative remains separate in the displayed product.

## Ownership and safeguards

- BP15 owns cases; BP16 owns investigative tasks; BP18 owns suspect/offender roles; BP20 owns surveillance observations; BP23 owns exhibits. BP21 does not take over these records.
- Intelligence is not evidence, fact, proof, guilt or a court finding. It does not automatically create cases, tasks, suspects, warrants or arrests.
- Source reliability and information credibility are separate. Repeated copies of one originating claim are not automatically independent corroboration.
- Preserve uncertainty, conflicting accounts, caveats and exculpatory explanations.
- No demographic or sensitive characteristic is a suspicion proxy. No automatic guilt or risk score, suspect ranking or next-step recommendation.
- BP14 hidden occurrence truth is inaccessible. Intelligence must not leak the culprit; only the exact standalone `bingo` trigger can reveal hidden truth.
- No audio/video or binary storage. No background processing while the player is absent.
- BP38/BP39 own durable storage. This player-facing baseline currently uses in-session collections; no Neon writes or migrations were performed.

## Implementation and verification

- Runtime: `runtime/bp21_intelligence.py`
- Player interface: `runtime/player_interface.py`
- Focused runtime tests: `tests/pkg001/test_bp21_intelligence.py`
- Player command/parser tests: `tests/pkg001/test_player_interface.py` and `tests/pkg001/test_player_commands.py`
- GitHub Actions fast-feedback run **48544511948** on commit `d58936fe7f766d294a1d9445cc3caaf05aba4a2b` completed successfully: **40/40 jobs passed**, including `compile`, `fast-intelligence` and `fast-player-interface`.
- The separate BP11 disposable PostgreSQL acceptance run **48544511970** also passed on that commit. It is not a BP21 PostgreSQL persistence test.

## Remaining completion gaps

BP21 remains **PARTIAL**, not complete. The current evidence does not demonstrate BP42 access-control integration, durable BP38/BP39 persistence and restart recovery, BP43 criterion-level evidence, cross-blueprint hidden-truth non-leakage, independent-origin/corroboration controls, full analytical source-version pinning, delivery-result capture,  These are the remaining gaps to resolve in the simplest practical way; do not rebuild the working baseline.

---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. Catalogue reduction does not itself establish implementation, test, verification or persistence completion. BP43 evidence remains required.
