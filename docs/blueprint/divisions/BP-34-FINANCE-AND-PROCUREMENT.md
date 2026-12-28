# BP-34 — Finance and Procurement

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Status:** COMPLETE — compact single-player gameplay scope
**Automated verification:** PASSED — BP34 finance domain and player-interface tests, plus compile, in GitHub Actions run `48558137996`
**Production Neon persistence (2026-12-28):** BP34 migrations 0024 and 0025 are installed through the BP38 canonical record store. Three restricted finance record types are registered; `PostgresFinanceStore` is composed into the authenticated player command runtime. Guarded installation and BP39 checkpoint workflow `52339767866` passed. No finance records were seeded.

## Simple operating model

BP34 provides the basic financial ledger and budget controls. It records balanced journals in integer minor currency units and tracks approved budgets and spending commitments. The player controls their own financial decisions where applicable; the NPC Director handles NPC finance staff and institutions.

## Ownership

- BP03 owns canonical people; BP04 owns businesses, suppliers and organisations.
- BP30 owns governance approvals and delegated authority.
- BP33 supplies approved employment, leave and attendance inputs.
- BP06/BP07 supply police personnel and pay entitlement facts.
- BP34 owns accounting, payroll calculation/posting, budgets, commitments and procurement financial records.
- BP09 owns physical assets and inventory.
- BP28 owns court orders and fines; BP34 records resulting financial transactions.
- BP37 owns simulation time; BP38/BP39 own future durable storage.

## Compact workflow

1. Register an approved budget with currency, amount, authority and effective simulation-time interval.
2. Record spending commitments against that budget, checking the available balance and matching currency.
3. Close a commitment explicitly as SETTLED or CANCELLED.
4. Post financial journals only when debit and credit totals balance.
5. Preserve source, authority, actor and simulation-time references for every record.

## Rules

- Amounts are integer minor currency units; no floating-point accounting.
- A journal must balance before it can be recorded.
- Commitments cannot exceed the approved budget or use a different currency.
- A commitment cannot be silently reopened or overwritten after settlement/cancellation.
- Payroll, tax, procurement approvals and payments consume authoritative source decisions; BP34 does not invent employment, court or governance authority.
- BP34 does not change physical inventory or asset custody.
- All actions are attributable to the player or NPC Director; no off-screen progression or hidden-truth access.
- Finance records now persist through BP38's production canonical record store under the BP34 finance contracts. The three finance record types are installed; no sample budgets, commitments or journals were seeded.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **12 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.

## Player-facing compact finance workflow

The existing BP34 runtime is connected to the text-first player interface through `finance`. NPC Director finance staff manage approved budgets, commitments and accounting journals.

- `finance list`
- `finance budget <budget-ref> <currency> <approved-minor> <authority-ref> <effective-from-tick> <effective-to-tick|->`
- `finance budget-show <budget-ref>`
- `finance commit <commitment-ref> <budget-ref> <amount-minor> <currency> <source-ref> <authority-ref>`
- `finance commit-show <commitment-ref>`
- `finance close <commitment-ref> <SETTLED|CANCELLED> <authority-ref>`
- `finance journal <journal-ref> <currency> <source-ref> <authority-ref> <account:debit:credit[,account:debit:credit]> "<reason>"`
- `finance journal-show <journal-ref>`

Amounts are integer minor units. Commitments must fit the active budget and match its currency. Open and settled commitments consume budget; cancelled commitments release the reservation. A journal is recorded only when its debit and credit totals balance. Every journal retains its source, authority, actor and simulation tick. BP34 does not alter physical inventory or asset custody.

Focused verification run `48558137996` passed compilation and both BP34 domain/player-interface suites. Production canonical-store contracts were installed and verified in run `52339767866`; no finance records were seeded.
