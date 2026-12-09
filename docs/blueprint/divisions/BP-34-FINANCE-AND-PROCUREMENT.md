# BP-34 — Finance and Procurement

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PENDING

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
- No Neon writes, migrations, imports or uploads. Durable persistence remains within later canonical records work.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **12 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
