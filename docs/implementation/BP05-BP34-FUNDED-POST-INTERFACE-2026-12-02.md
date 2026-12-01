# BP05–BP34 funded-post interface contract

**Date:** 2026-12-02  
**Status:** Approved implementation contract derived from the user-approved BP31–BP34 design baselines  
**Primary criterion:** BP05 AC-C02  
**Owners:** BP05 (authorised post and structural status), BP34 (financial source and funding decision), BP30 (delegation/approval authority), BP44 (controlled configuration/change)  
**Execution boundary:** Disposable PostgreSQL only until separately authorised; no production Neon changes.

## 1. Purpose and scope

This contract closes the ownership ambiguity for whether an authorised police post has valid financial cover. BP05 remains the authoritative owner of the post, position, component, organisational status and post lifecycle. BP34 remains the authoritative owner of budgets, budget lines, appropriations, allocations, commitments, expenditure controls and financial source evidence. BP30 supplies the institutional approval/delegation context.

The interface must not create a second finance ledger in BP05. It must not treat a vacant post as automatically funded, or a filled post as proof of funding. Funding and structural status are orthogonal facts.

This is a bounded cross-division contract, not approval to implement all of BP34's public finance, payroll, tax, procurement or banking scope.

## 2. Authoritative concepts

### BP05-owned post facts

- Stable `post_id` and `position_id`.
- Structural lifecycle status: `vacant`, `filled`, `frozen`, or `abolished`.
- Effective interval and immutable post-status history.
- Component, position and authorised establishment source.
- The post's funding requirement reference, where configured.

### BP34-owned financial facts

- Budget and immutable budget version.
- Budget line / cost-centre allocation.
- Appropriation authority, purpose, amount ceiling and effective interval.
- Allocation and remaining available capacity after recognised expenditure and existing commitments.
- Commitment reference and its originating obligation.
- Funding-control decision, source watermark and policy/configuration version.

BP05 may store opaque, stable BP34 source identifiers and the result of an effective-time funding assessment. It may not calculate or mutate BP34 balances, commitments, appropriations or expenditure.

### BP30-owned authority facts

- Approval/delegation identity, scope, limits and effective interval.
- Approval or exception decision reference where the BP34 policy requires it.

## 3. Required interface shape

The cross-division read contract for one post at one simulation tick must return:

| Field | Meaning |
|---|---|
| `post_id` | Canonical BP05 authorised-post identity |
| `as_of_tick` | Simulation tick for the assessment |
| `funding_state` | `funded`, `unfunded`, `funding_pending`, or `funding_suspended` |
| `funding_decision_ref` | Stable BP34 decision/source reference |
| `budget_version_ref` | BP34 budget version used |
| `appropriation_ref` | BP34 appropriation supporting the post |
| `allocation_ref` | BP34 allocation/budget-line reference |
| `commitment_ref` | BP34 commitment, where the policy requires one |
| `authority_ref` | BP30 approval/delegation reference where required |
| `effective_from_tick` / `effective_to_tick` | Effective interval; open end is explicit |
| `source_watermark` | BP34 source version/watermark used |
| `policy_version` | Version of the funding-control policy |
| `reason_code` | Machine-readable reason for the result |
| `recorded_by` / `recorded_at_tick` | Attributable decision provenance |

The disposable implementation establishes these BP34 source objects in `sw_finance`:

- `budget_version`, `appropriation`, `allocation`, `commitment`, `commitment_event`, `expenditure`, and `police_post_funding`.
- `assess_police_post_funding(post_id, as_of_tick)` is the read-only cross-division assessment.
- `create_commitment(...)` serialises on the allocation row, checks BP30 authority and effective periods, and rejects over-capacity commitments.
- `release_commitment(...)` records an authorised, append-only `RELEASED` event. Capacity is restored from the event's effective tick; the original commitment is not updated or deleted.
- Commitment creation and release share the allocation-row lock, so competing operations are serialised. Idempotency references prevent duplicate source records/events.

Amounts are integer minor units with an opaque `currency_ref`; no Saltwater currency or accounting basis has been selected. Source tables are not directly writable by game/read-only roles; controlled writer functions are granted only to the command role, while the assessment is read-only.

## 4. Funding decision rules

A post is `funded` only where BP34 returns a valid, approved and effective funding decision that identifies the applicable budget version, appropriation and allocation, confirms available capacity after existing commitments and recognised expenditure, and supplies any required BP30 authority reference.

A post is `unfunded` where no eligible funding coverage exists or available capacity is insufficient.

A post is `funding_pending` where the source is incomplete, awaiting approval, unresolved or unavailable. Missing evidence must never be interpreted as funded.

A post is `funding_suspended` where a valid source decision suspends or freezes financial cover. The structural post status remains a separate BP05 fact.

Funding assessment must use simulation-effective time, not wall-clock time. Historical assessments remain reproducible against the original source watermark and policy version. A later funding decision does not rewrite prior history.

The contract does not assume a currency, amount, pay scale, fiscal period, budget threshold or funding duration. Those remain governed by approved BP34 configuration and versioned source records.

## 5. Structural status interaction

| BP05 post status | Funding state | Required interpretation |
|---|---|---|
| vacant | funded | Authorised vacant post with valid funding cover |
| vacant | unfunded / pending / suspended | Vacant post; funding limitation separately visible |
| filled | funded | Occupied post with valid funding cover; appointment eligibility remains independently enforced |
| filled | unfunded / pending / suspended | Funding exception; do not silently erase or terminate an existing appointment |
| frozen | any funding state | No new appointment; preserve funding and historical facts |
| abolished | any funding state | No new appointment; close/reconcile funding obligations through BP34; never delete history |

A funding-state change alone must not create, fill, freeze, abolish or vacate a post. A post-status change alone must not create or release a BP34 commitment. The owning writer must record the appropriate event and cross-reference the other domain's decision where required.

## 6. Acceptance scenarios for AC-C02

These are distinct assertions. Shared setup may be reused, but assertions must not be removed or collapsed.

1. **C02-01 — Funded vacant post:** a vacant post with valid BP34 budget version, appropriation, allocation, available capacity and required authority resolves to funded.
2. **C02-02 — No funding evidence:** an otherwise valid vacant post with no funding decision resolves to unfunded or pending, never funded.
3. **C02-03 — Insufficient capacity:** an appropriation/allocation with no remaining capacity after existing commitments cannot fund another post.
4. **C02-04 — Expired appropriation:** a decision outside its effective interval cannot fund the post at the queried simulation tick.
5. **C02-05 — Frozen post:** a funded but structurally frozen post remains frozen and cannot receive a new appointment.
6. **C02-06 — Abolished post:** an abolished post cannot be newly funded for future appointments; open financial obligations are referred to BP34 for controlled settlement/release.
7. **C02-07 — Filled post funding reduction:** reduced or suspended cover does not silently delete the post, appointment or financial history; an authorised resolution is required.
8. **C02-08 — Historical query:** a query before a funding change returns the original effective decision and source watermark.
9. **C02-09 — Replay/idempotency:** replaying the same funding decision does not duplicate BP05 funding history or BP34 commitments.
10. **C02-10 — Concurrent capacity:** concurrent post-funding assessments cannot reserve the same remaining budget capacity twice; atomic commitment control is BP34-owned.
11. **C02-11 — Authority failure:** expired, suspended, out-of-scope or insufficient BP30 delegation prevents a funding approval/exception.
12. **C02-12 — Source unavailable:** missing or unavailable BP34 evidence yields pending/unverified, not funded.
13. **C02-13 — Provenance:** every result records actor/system, simulation tick, source IDs, policy version, watermark and correlation/idempotency reference.
14. **C02-14 — Domain separation:** BP05 cannot write budget, appropriation, allocation, commitment, payment or ledger records.
15. **C02-15 — Structural/funding separation:** changing funding state cannot mutate post status; changing post status cannot mutate financial source records.
16. **C02-16 — Commitment release history:** an authorised release is recorded as a separate immutable event, exact replay is idempotent, and historical assessment respects the release effective tick.
17. **C02-17 — Restored capacity:** a released commitment stops reserving allocation capacity from its effective tick, allowing a new commitment only within the resulting available balance.
18. **C02-18 — Appropriation expiry and historical query:** a post is funded immediately before an appropriation's exclusive end tick, becomes unfunded at that tick, and remains funded when the earlier historical tick is queried again.
19. **C02-19 — Frozen post:** an otherwise funded post in frozen status resolves to `funding_suspended`.
20. **C02-20 — Abolished post:** an abolished post resolves to `unfunded`, not to an active or suspended funded establishment.
21. **C02-21 — Unauthorised funding decision:** a funding source whose decision actor does not match the authorised BP30 approver fails closed as `funding_pending`.
22. **C02-22 — BP30 authority lifecycle:** suspension disables a funding decision at its effective tick, reactivation restores it, and revocation disables it permanently.
23. **C02-23 — Explicit funding exception:** an exception requires a separate BP30 decision scoped to the post and is exposed as `funding_exception`, never as `funded`.
24. **C02-24 — Exception expiry:** an exception ceases to apply at its exclusive end tick; historical queries before expiry retain the exception.
25. **C02-25 — Exception replay and integrity:** exact replay is idempotent, an unauthorised actor/action is rejected, and exception source records are append-only.
26. **C02-26 — Exception without funding source:** an authorised exception is still visible for a known post when no underlying funding decision exists; the result remains `funding_exception`, never `funded`.
27. **C02-27 — Source-health evidence:** a funding decision cannot resolve to funded without an effective-dated `available` observation for its source domain.
28. **C02-28 — Source outage:** an `unavailable` source observation moves an otherwise funded post to `funding_pending` with an explicit outage reason; prior historical ticks retain the earlier state.
29. **C02-29 — Degraded source:** a `degraded` source observation fails closed as `funding_pending` with a distinct reason.
30. **C02-30 — Source recovery:** a later `available` observation restores normal assessment from its effective tick, without rewriting prior history.
31. **C02-31 — Missing source-health evidence:** absent source status is distinct from outage and fails closed as `funding_pending`.
32. **C02-32 — Controlled expenditure:** expenditure recognition requires BP30 authority scoped to the target allocation and an effective budget/appropriation/allocation period.
33. **C02-33 — Expenditure idempotency:** exact replay returns the original expenditure; conflicting references and duplicate source transactions are rejected.
34. **C02-34 — Expenditure capacity:** commitments plus recognised expenditure cannot exceed allocation capacity; an over-capacity expenditure is rejected.
35. **C02-35 — Expenditure authority and integrity:** unauthorised expenditure is rejected and recorded expenditure is append-only.
36. **C02-36 — Expenditure assessment:** recognised expenditure is included in the effective-tick funded-post capacity calculation.
37. **C02-37 — Cross-writer concurrency:** commitment and expenditure writers serialise on the same allocation lock; simultaneous competing requests cannot over-reserve the allocation.
38. **C02-38 — Source-status chronology:** source-status events must advance effective time; retrograde observations are rejected.
39. **C02-39 — Source-status history integrity:** source-status records are append-only, and a later recovery does not rewrite the earlier outage interval in historical queries.

### Reuse of BP34 acceptance assertions

The following BP34 assertions are required source-side evidence for the cross-division tests: AT-025 (budget/appropriation/allocation/commitment/actual distinction), AT-026/027 (atomic commitment and concurrency), AT-028/029 (overrun/exception control), AT-032 (appropriation effective period), AT-033 (existing liability preservation), AT-174 (commitment release only on cancellation/reduction/settlement), and AT-179 (authority effective at decision time). They remain BP34-owned assertions; AC-C02 additionally proves the BP05 consumer contract.

## 7. Implementation evidence and remaining boundary

The BP34 source-side implementation and its disposable acceptance tests are committed on `main`. The BP05 disposable workflow run [46765707995](https://github.com/Joshuaogri/saltwater/actions/runs/46765707995) has passed:
- BP34 funded-post source and effective-time assessment.
- Immutable commitment release, idempotent replay, post-funding reassessment and restored capacity.
- Competing 300,000-unit commitment requests against a 500,000-unit allocation: exactly one request succeeds and the other is rejected.

The appropriation-expiry and historical-query assertions passed in [workflow 46766048821](https://github.com/Joshuaogri/saltwater/actions/runs/46766048821). Frozen/abolished post states, unauthorised funding decisions and BP30 grant suspension/reactivation/revocation passed in [workflow 46767086579](https://github.com/Joshuaogri/saltwater/actions/runs/46767086579). The explicit time-limited funding-exception writer passed in [workflow 46767280958](https://github.com/Joshuaogri/saltwater/actions/runs/46767280958), including expiry, historical visibility, idempotent replay, unauthorised requests, append-only integrity and exception-only posts. Source outage/degradation/recovery, missing source-health evidence, chronology, append-only source status and historical outage preservation passed in [workflow 46768474214](https://github.com/Joshuaogri/saltwater/actions/runs/46768474214). The authority-controlled expenditure writer passed in [workflow 46767976144](https://github.com/Joshuaogri/saltwater/actions/runs/46767976144); cross-writer concurrency also passed in [workflow 46768184131](https://github.com/Joshuaogri/saltwater/actions/runs/46768184131), confirming commitment and expenditure writers serialise against the same allocation row. These results establish a bounded source-side slice; they do not close AC-C02 or all BP34 acceptance assertions. Broader finance lifecycle, including cancellation, adjustment, settlement and historical provenance, remains open. Controlled approval writers for budget versions, appropriations and allocations were added in proposal `0102`. The BP34 acceptance step passed in [full BP05 workflow 46772709910](https://github.com/Joshuaogri/saltwater/actions/runs/46772709910): authorised creation, exact replay, parent-period containment, appropriation ceiling rejection, unauthorised approval rejection, append-only protection and denial of direct game-role table inserts. A follow-up corrected the allocation ceiling check to consider all allocation start boundaries within the proposed effective interval; that acceptance step passed in [workflow 46772790859](https://github.com/Joshuaogri/saltwater/actions/runs/46772790859), whose full run remains in progress. Proposal `0103` adds immutable, BP30-authorised commitment cancellation, partial reduction and settlement events with positive released amounts, idempotency, effective-time ordering, cumulative release ceilings and shared allocation-row serialisation. The lifecycle acceptance passed in [full BP05 workflow 46773612443](https://github.com/Joshuaogri/saltwater/actions/runs/46773612443), covering full cancellation, partial reduction, partial settlement, historical outstanding balances, exact replay, over-release rejection, unauthorised action rejection and append-only integrity. The follow-up consumer assertion that a partial reduction lowers BP05 funded-post cover is still under verification; the implementation now calculates the remaining commitment amount at the queried tick and emits an explicit insufficient-balance reason. These results do not close AC-C02. Further adjustment/correction, future-event chronology stress and broader historical-provenance cases remain open.

## 8. Implementation sequence

1. Verify the new partial-commitment consumer assessment and add future-dated event chronology/concurrency acceptance.
2. Implement the remaining financial adjustment/correction and settlement reconciliation rules, preserving original transactions and liability history.
3. Complete the BP05 read-only adapter and effective-time funding history using the interface fields above.
4. Extend authority checks across remaining BP34 lifecycle writers and broader historical-provenance cases.
5. Run every AC-C02 scenario in a fresh disposable PostgreSQL database with BP05 and BP34 sources applied in dependency order, then record evidence before changing AC-C02 from partial to verified.

The finance source remains a proposal/disposable-test implementation; no production BP34 tables or data are assumed. AC-C02 remains partial. No production Neon writes, migrations, seeds, imports or bulk updates are included.
