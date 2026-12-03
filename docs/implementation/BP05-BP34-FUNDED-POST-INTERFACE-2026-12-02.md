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

- `budget_version`, `appropriation`, `allocation`, `source_supersession_event`, `commitment`, `commitment_event`, `commitment_replacement_event`, `expenditure`, `expenditure_reversal_event`, and `police_post_funding`.
- `record_source_supersession(...)` records an authorised, immutable replacement link for a budget version, appropriation or allocation; `resolve_source_supersession(...)` follows that lineage at a requested simulation tick. The funded-post assessment resolves all three references through this effective-time lineage. Replacement commitments are created against the replacement allocation; the original commitment is not silently transferred.
- `record_commitment_replacement(...)` links a separately authorised replacement commitment to a fully released original obligation. `resolve_commitment_replacement(...)` makes the replacement visible to funded-post assessment only from its effective tick; the original commitment and lifecycle history remain immutable.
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
40. **C02-40 — Finance source supersession:** budget-version, appropriation and allocation replacements require matching BP30 authority and preserve immutable original source records.
41. **C02-41 — Supersession effective time and lineage:** pre-effective queries retain the original reference; queries at/after the replacement tick resolve the replacement, and a cycle or second replacement from the same source is rejected.
42. **C02-42 — Parent compatibility:** replacement appropriation/allocation references must preserve required purpose, cost-centre and parent-period compatibility.
43. **C02-43 — Superseded funding assessment:** a new funding decision and commitment against replacement sources resolves as funded using the replacement budget, appropriation and allocation references; old commitments are not silently reparented.
44. **C02-44 — Commitment restatement:** a replacement commitment must identify the same originating obligation and cannot be linked until the original is fully cancelled, reduced or settled at the replacement tick.
45. **C02-45 — Commitment replacement history:** pre-effective queries retain the original commitment; at/after the replacement tick, the funded-post reader returns the replacement reference while the original amount and lifecycle events remain unchanged. Exact replay is idempotent and replacement events are append-only.

### Reuse of BP34 acceptance assertions

The following BP34 assertions are required source-side evidence for the cross-division tests: AT-025 (budget/appropriation/allocation/commitment/actual distinction), AT-026/027 (atomic commitment and concurrency), AT-028/029 (overrun/exception control), AT-032 (appropriation effective period), AT-033 (existing liability preservation), AT-174 (commitment release only on cancellation/reduction/settlement), and AT-179 (authority effective at decision time). They remain BP34-owned assertions; AC-C02 additionally proves the BP05 consumer contract.

## 7. Implementation evidence and remaining boundary

The BP34 source-side implementation and its disposable acceptance tests are committed on `main`. The latest integrated BP05 acceptance is [workflow 47107339301](https://github.com/Joshuaogri/saltwater/actions/runs/47107339301) on commit `c38a54e02125dd975c5cb31e83b9ad2624624c3e` — **passed**. The paired [Python regression workflow 47107339269](https://github.com/Joshuaogri/saltwater/actions/runs/47107339269) also **passed**.

The integrated disposable acceptance covers:
- BP34 funded-post source and effective-time assessment, including partial-reduction effects on BP05 funding cover.
- Controlled budget-version, appropriation and allocation approval, exact replay, period containment, ceiling rejection, unauthorised approval rejection, append-only protection and denial of direct game-role table inserts.
- Immutable commitment release, cancellation, partial reduction and settlement; historical outstanding balances, idempotent replay, over-release rejection, unauthorised action rejection and append-only integrity.
- Future-dated event chronology: later-effective events may be recorded first, but subsequently inserted earlier-effective events must preserve the outstanding-balance ceiling at every affected tick.
- Funding exception expiry, BP30 authority suspension/reactivation/permanent revocation, source outage/degradation/recovery, historical source-watermark preservation, expenditure controls and commitment/expenditure concurrency.
- **Expenditure reversal:** a BP30-authorised, append-only partial/full reversal event linked to the original expenditure; exact replay; rejection of unauthorised and cumulative over-reversal; unchanged original amount; effective-tick netting in funding assessment, commitment capacity and expenditure capacity; and capacity restored only from the reversal's effective tick.
- **Finance-source supersession:** controlled BP30-authorised replacement links for budget versions, appropriations and allocations; effective-tick lineage lookup; immutable originals; exact replay; rejection of unauthorised, duplicate and cyclic replacements; parent-period compatibility; and a funded-post assessment using replacement source references with a newly authorised commitment on the replacement allocation.
- **Commitment restatement:** an append-only replacement link requires the original obligation to be fully released, preserves the original commitment and its lifecycle events, enforces same-obligation identity, supports exact replay, and makes the replacement commitment visible to the funded-post assessment only from its effective tick.

The test-fixture corrections preserve BP30's permanent-revocation rule and isolate the grant-lifecycle test from the baseline funding authority.

- **Unified financial audit trace — implemented and disposable-tested:** proposal `0104_bp34_financial_audit_trace.sql` adds the read-only `sw_finance.bp34_financial_audit_trace` view. It normalises budget-version, appropriation, allocation, commitment creation/lifecycle/replacement, expenditure recognition/reversal, funding decision/exception, source-health and source-supersession records into one trace with event and subject references, effective tick, actor, authority decision, source reference, source watermark, policy version, idempotency key and recorded timestamp where each source provides them. Commitment-creation actor attribution is resolved from its linked BP30 governance decision. The view is granted to `sw_game_readonly`; command and public roles receive no view access, and source tables remain unexposed to game roles.
- The audit-trace acceptance assertions and the complete BP05 disposable workflow passed in [run 47111598803](https://github.com/Joshuaogri/saltwater/actions/runs/47111598803) on commit `20a8fb726a51fdc0f15181e54f8d10724284716a`.
- **Cross-domain correlation links — implemented and disposable-tested:** proposal `0105_bp34_financial_correlation_links.sql` adds `financial_correlation_link`, associating immutable financial events under an explicit correlation ID without modifying source events or balances. The writer validates that the target exists in the audit trace, that its effective tick matches, and that BP30 grants the actor `CORRELATE_FINANCIAL_RECORDS` authority scoped to that correlation ID. Event links are unique, append-only and idempotent; the audit trace exposes optional `correlation_id` separately from `idempotency_key`. Acceptance covers grouping an expenditure reversal and a commitment replacement, exact replay, unauthorised linking, nonexistent target rejection, and append-only protection. The complete BP05 disposable workflow passed in [run 47112992032](https://github.com/Joshuaogri/saltwater/actions/runs/47112992032) on commit `33eb79558d72bf76dd0e66922d2f2db4201c4026`. A correlation ID is a deliberate grouping assertion, not proof that linked events were committed atomically.
- **Transaction-scoped correlation — implemented and disposable-tested:** proposal `0106_bp34_transactional_correlation_context.sql` adds `begin_financial_correlation_context(...)` and AFTER INSERT triggers on all 12 covered BP34 source/event tables. The triggers create immutable correlation links in the same PostgreSQL transaction as each source event; therefore the event and link commit or roll back together. Existing finance writer signatures and balances are unchanged. One transaction may have only one correlation context; the link writer validates BP30 authority separately at each event's effective tick. Use the context inside an explicit SQL transaction around source-writer calls; separate transactions do not share it. Acceptance proves automatic cross-domain linking for source-health and expenditure-reversal events, exact context replay, and rejection of a second conflicting context. The complete BP05 disposable workflow passed in [run 47115019727](https://github.com/Joshuaogri/saltwater/actions/runs/47115019727) on commit `864932f9e15f25f914f414f1dbd7d83d95906d69`.
- **Commitment creation idempotency — implemented and disposable-tested:** proposal `0107_bp34_commitment_idempotency.sql` adds an immutable `commitment.idempotency_key` and unique partial index. The ten-argument `create_commitment(...)` overload requires a caller-supplied key; exact replay returns the original record, while conflicting reuse of either the commitment reference or key is rejected before capacity is consumed. The existing nine-argument interface remains compatible and now delegates new records through the keyed writer using a deterministic `legacy:commitment:<reference>` key. Existing pre-migration commitment rows remain immutable and may retain a null key; no historical values are fabricated. The unified audit trace exposes the key where present. Acceptance proves explicit-key creation, exact replay, conflicting-key rejection, one-row persistence, audit-trace visibility, and deterministic keys through the legacy interface. The complete BP05 disposable workflow passed in [run 47166939429](https://github.com/Joshuaogri/saltwater/actions/runs/47166939429) on commit `6dcecd9a0efa97ec6b3f660140c19dc79558d927`; the paired [Python regression workflow 47166939318](https://github.com/Joshuaogri/saltwater/actions/runs/47166939318) also passed.
- **BP05 funded-post consumer projection — implemented and disposable-tested:** proposal `0108_bp05_funded_post_consumer_projection.sql` adds `sw_police.read_post_funding_assessment(post_id, as_of_tick)`. It returns the structural post status separately from BP34's effective-tick funding state, the resolved budget/appropriation/allocation/commitment references, and the funding-decision and resolved-commitment actor, authority, source, idempotency and correlation provenance. It is a `STABLE SECURITY DEFINER` reader; command and read-only roles can execute it but receive no direct financial source-table access. Acceptance compares its values against BP34's source assessment and audit trace, and verifies the role boundary and reader volatility. The complete BP05 disposable workflow passed in [run 47167804519](https://github.com/Joshuaogri/saltwater/actions/runs/47167804519) on commit `56f32a47b9b08921206b557c20dc221644b60d33`; the paired [Python regression workflow 47167804226](https://github.com/Joshuaogri/saltwater/actions/runs/47167804226) also passed.

No production Neon migration, seed, import or write occurred.

**AC-C02 remains Partial.** The passing workflow now establishes tested expenditure reversals, effective-dated budget/appropriation/allocation supersession and commitment restatement, including historical funded-post resolution. The BP05 consumer projection and its provenance/read-only boundary are now verified. The broader correction contract remains incomplete for other BP34 financial correction cases and the remaining AC-C02 criterion-level evidence. Do not promote AC-C02 to Verified until those requirements are evidenced. Do not promote AC-C02 to Verified until those remaining requirements are evidenced.

## 8. Implementation sequence

1. **Budget version, appropriation and allocation correction — implemented and disposable-tested:** `source_supersession_event`, `record_source_supersession(...)` and `resolve_source_supersession(...)` now provide immutable, BP30-authorised, idempotent, effective-dated replacement lineage. The writer checks source type, same-owner/currency budget continuity, appropriation purpose, allocation cost centre, replacement parent periods and cycles. `assess_police_post_funding(...)` resolves the effective budget, appropriation and allocation. Acceptance verifies historical lookup, unauthorised and cyclic rejection, append-only protection, and a funded replacement-source path with a newly authorised commitment.
2. **Commitment correction — implemented and disposable-tested:** the existing authorised lifecycle events cancel/reduce/settle the original obligation; `record_commitment_replacement(...)` then links a separately authorised replacement with the same obligation identity. The replacement cannot be linked until the original outstanding balance is zero at the effective tick. The reader resolves the replacement only from that tick, preserving the original commitment and all release events.
3. **Expenditure correction — implemented and disposable-tested:** the proposal defines an append-only reversal event and BP30-authorised writer, with idempotency, cumulative-reversal ceiling, original-record preservation and effective-tick netting in assessment and both capacity writers. The latest full BP05 disposable workflow includes these tests.
4. **Remaining historical resolver and capacity:** retain the tested commitment restatement/lineage and budget/appropriation/allocation resolver; finish any remaining correction cases and verify historical results under concurrent writers.
5. **Consumer boundary — implemented and disposable-tested:** `sw_police.read_post_funding_assessment(...)` returns BP05 structural state separately from BP34 funding state, effective resolved finance references and funding/commitment provenance. Its role boundary and source-table isolation are tested. Remaining work is the other AC-C02 correction scenarios and criterion-level evidence; keep AC-C02 Partial until those are complete.

The finance source remains a proposal/disposable-test implementation; no production BP34 tables or data are assumed. AC-C02 remains partial. No production Neon writes, migrations, seeds, imports or bulk updates are included.
