# BP-28 — Courts and Outcomes

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PASSED — compile and `fast-courts-and-outcomes` job in GitHub Actions run [48554122904](https://github.com/Joshuaogri/saltwater/actions/runs/48554122904)

## Simple operating model

BP28 receives a charge filing from BP27, lists and records a hearing, records how submitted material is treated, and stores the court's decision and any order. The NPC Director controls judges and court staff. The player remains the only human player.

## Ownership

- BP27 owns legal referrals, charge decisions and party filings.
- BP28 owns court proceedings, hearings, judicial material treatment, verdicts and court orders.
- BP26 implements police custody consequences of applicable orders.
- BP29 owns sentence execution and supervision.
- BP23/BP24 remain authoritative for exhibits and forensic source records.

## Compact workflow

1. Receive a BP27 filing only when its status is FILED.
2. Register the court proceeding and link the original case, person and charge references.
3. List a hearing; record it as HELD, ADJOURNED or CANCELLED.
4. Record source material references and court treatment: RECEIVED, ADMITTED, LIMITED, EXCLUDED or DISPUTED.
5. Record a judicial outcome: GUILTY, NOT_GUILTY, DISMISSED or UNRESOLVED.
6. Issue separate court orders for BAIL, REMAND, RELEASE, SENTENCE or OTHER. A sentence requires a GUILTY verdict and gets its own sentence reference.

## Rules

- A charge is not a verdict; a verdict is not sentence execution.
- Court records never rewrite BP27 filings or source evidence.
- No hidden-truth access, automatic conviction, real-world legal identity checks, media or off-screen progression.
- All events have unique IDs, actor attribution and monotonic in-game ticks.
- Only the player or NPC Director acts; all NPC judges and court staff are NPC Director-controlled.
- Text-first and lightweight. No database persistence or Neon writes; durable storage remains BP38/BP39.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.

## Player-facing compact implementation

The existing BP28 runtime is connected to the text-first player interface through the `court` command. The implementation reuses the BP28 domain functions and BP27 legal referral records; it adds no new service or database.

- `court list` and `court show <proceeding-id>`
- `court receive <proceeding-id> <legal-referral-id> <filing-ref>` — accepts only a BP27 referral already marked `FILED` with a charge and court reference.
- `court hearing <proceeding-id> <hearing-ref> "<reason>"`
- `court hear <proceeding-id> <HELD|ADJOURNED|CANCELLED> "<reason>"`
- `court material <proceeding-id> <source-ref> <RECEIVED|ADMITTED|LIMITED|EXCLUDED|DISPUTED> "<reason>"`
- `court verdict <proceeding-id> <GUILTY|NOT_GUILTY|DISMISSED|UNRESOLVED> <decision-ref> "<reason>"`
- `court order <proceeding-id> <order-ref> <BAIL|REMAND|RELEASE|SENTENCE|OTHER> <sentence-ref|-> "<reason>"`

NPC Director actors record court-clerk receipt and judge-controlled hearing outcomes, material treatment, verdicts and orders. Sentence orders require a guilty verdict. Court records retain references to BP27 filings and source material rather than copying or rewriting them. Records are in-session only; no durable persistence or Neon write is claimed.

Focused coverage is in `tests/pkg001/test_bp28_courts_outcomes.py` and `tests/pkg001/test_bp28_player_interface.py`. Both suites passed in the `fast-courts-and-outcomes` job in GitHub Actions run [48554122904](https://github.com/Joshuaogri/saltwater/actions/runs/48554122904); the compile job also passed. The overall workflow failed in unrelated jobs, which does not invalidate the successful BP28 focused job.\n\n**Status: COMPLETE — compact single-player gameplay scope.** The player-facing court workflow, BP27 filing handoff, hearing, material treatment, verdict and order path are implemented and focused tests pass. Records remain in-session; durable persistence, Neon changes and broader shared-platform integrations are not claimed.
