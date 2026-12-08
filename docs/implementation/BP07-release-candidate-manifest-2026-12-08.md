# BP07 Release Manifest — BP07-RELEASE-2026-12-09-01

**Status:** RELEASED — BP07 implementation and acceptance evidence; no production Neon deployment  
**Prepared:** 2026-12-08  
**Branch:** `main`  
**Source commit:** `1f2598ead5ea9841ddb850ee626d7e6d49c3c131`  
**BP07 specification blob:** `54f96185045e5031f19e13f4a5309382083a83eb`  
**Production Neon:** NOT TOUCHED

## 1. Scope

This candidate records the BP07 prior-service credit guard, NPC-managed promotion review runtime, existing promotion/post transition interfaces and their current evidence. It does not authorise a production migration, import, upload or data write.

Included:
- Existing BP07 append-only service-credit ledger: proposal `0054_bp07_service_credit_decision_ledger.sql`.
- Existing BP30 governance authority resolver: proposal `0061_bp30_governance_authority_records.sql`.
- BP07 independent verification and BP30 exact-scope approval guard: proposal `0269_bp07_independent_service_credit_authority_guard.sql`.
- BP30 NPC-only promotion review runtime in `runtime/bp30_governance.py` plus durable review filing, stay, determination and owner handovers in proposal `0270_bp07_promotion_review_persistence.sql`, reusing the existing confidential BP42 panel-record ledger.
- BP41 in-game candidate and owner notifications, with separate delivery/acknowledgement state and idempotent replay.
- BP07 tie deferral and career-closure guard: unresolved ties cannot be approved under the tied eligibility snapshot; career closure is blocked while a linked review/stay/owner handover remains open.
- Criterion register: `docs/implementation/BP07-criterion-evidence-register-2026-12-08.md`.
- Existing BP07 controlled rank/post, career closure, re-entry, qualification and BP42 interfaces.

Excluded:
- Production Neon schema/data changes.
- A new personnel, rank, promotion, case, complaint or access ledger.
- Automatic promotion scoring or invented comparative-selection quotas.
- Real-world reviewer accounts; all institutional actors are NPCs under NPC Director control.

## 2. Criterion acceptance

The normalized §43 register contains **73/73 Verified, 0 Partial and 0 Not evidenced (100%)**. The 44 CAREER scenarios remain a separate scenario catalogue and are also 44/44 Verified.

Register: [BP07 criterion-to-evidence register](BP07-criterion-evidence-register-2026-12-08.md).

## 3. Verification evidence

| Evidence | Result | Scope |
|---|---|---|
| [PKG-001 integrated disposable PostgreSQL run 48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370) | **Success** | Full integrated SQL chain passed. BP07 Board governance, five-member composition/quorum/conflict/recusal, manual rank-only promotion, published-criteria tie deferral, durable closure/re-entry outbox, unknown-delivery reconciliation/retry, six-owner acknowledgement, promotion review, independent service-credit guard and dependency compatibility all passed. |
| [Saltwater fast-feedback run 48187262447](https://github.com/Joshuaogri/saltwater/actions/runs/48187262447) | **Success** | Python compile and fast-feedback regression groups passed, including BP07 dependency contract checks and BP44 change-control tests. |
| [PKG-001 disposable PostgreSQL run 48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038) | **Success** | Passed valid credit, missing/revoked/expired BP30 rejection, verifier/proposer/approver/subject separation, self-approval rejection, overlapping credit/exclusion conflict detection, comparative tie deferral, durable review/stay/determination, six-owner handover, immutable history and review-gated career closure. |
| [PKG-001 disposable PostgreSQL run 48179398069](https://github.com/Joshuaogri/saltwater/actions/runs/48179398069) | **In progress at manifest update; BP06 service/career continuity step passed** | Added negative proof that a second active career episode and a second parallel re-entry cannot be created for the same NPC. Do not count full PKG-001 as passed until the run completes. |
| [BP30 fast-feedback governance job 147854937932](https://github.com/Joshuaogri/saltwater/actions/runs/48172809531/job/147854937932) | **Success** | Tested NPC-only review filing, notice reference, deadline checks, reviewer independence, permitted grounds/remedies, explicit stay, determination window, and BP05/BP06/BP08/BP32/BP42/BP44 handover acknowledgements. |
| [BP30/BP41 fast-feedback job 147870947892](https://github.com/Joshuaogri/saltwater/actions/runs/48177394003/job/147870947892) | **Success** | Tested confirmed in-game review notice delivery before filing, recipient acknowledgement, owner notifications and idempotent replay. |
| [BP44/quality fast-feedback job](https://github.com/Joshuaogri/saltwater/actions/runs/48172809531) | **Success** | Existing quality/change-control regression group passed. |
| [BP07 44-scenario traceability](BP07-CAREER-001-044-traceability-2026-12-04.md) | **44/44 scenario rows verified** | Scenario evidence only; not the criterion denominator. |

The BP07 SQL acceptance runs in a disposable PostgreSQL service. Its test transactions roll back all synthetic credit decisions, verification records, promotion review events, tie fixtures and governance authority records. Final integrated evidence: PKG-001 run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370) and fast-feedback run [48187262447](https://github.com/Joshuaogri/saltwater/actions/runs/48187262447), both successful.

## 4. NPC operational procedure

- NPC Director routes an affected NPC candidate's review and appoints an independent NPC reviewer.
- A player may request review only of the player's own decision; NPC Director cannot file in place of the player.
- Filing deadline is 10 in-game calendar days after delivered notice; BP37 provides the absolute tick.
- Determination target is 15 in-game calendar days after filing.
- Filing does not automatically stay a promotion. A reasoned, authorised stay has an explicit expiry.
- Permitted outcomes are uphold, correct a record/process error, remit to a newly constituted Board, or substitute only with explicit BP30 delegation.
- The review runtime never directly changes rank, post, qualification, unit membership or access records.
- Affected BP05/BP06/BP08/BP32/BP42/BP44 owners must acknowledge the linked handover before the runtime case closes.

**Integration boundary:** BP30 review filing, stay, determination and owner acknowledgements are durable in the existing confidential BP42-protected panel-record ledger. BP41 owns in-game notice delivery and provider receipts; BP07 stores notification and receipt references without duplicating BP41's ledger. Career closure/re-entry and promotion-review owner referrals use the durable BP07 outbox; unknown delivery, reconciliation, retry and owner acknowledgement passed integrated acceptance. The compact Python runtime is an in-memory game interface; authoritative SQL acceptance is disposable QA only.

## 5. Dependency and ownership map

| Owner | BP07 interface |
|---|---|
| BP05 | Authorised rank/post establishment and appointment |
| BP06 | Canonical personnel identity, service engagement and personnel history |
| BP08 | Unit membership, staffing and roster consequences |
| BP30 | Authority grants, review appointment, stay and determination |
| BP32 | Qualification source-of-truth and expiry |
| BP37 | Calendar and absolute simulation tick deadlines |
| BP42 | Protected career/panel access |
| BP44 | Change approval, evidence and release governance |
| BP38/BP39 | Future durable persistence, backup and recovery |

The BP30 review ledger persists six-owner acknowledgements. BP41 notification delivery is idempotent in-game; durable BP07 owner referrals are separately persisted and retry/reconciliation acceptance passed.

## 6. Migration and rollback record

- Proposal `0269` is additive and depends on the existing BP06 service engagement, BP07 ledger, BP30 governance records and runtime tick.
- Proposal `0270` is additive and reuses the existing BP07 confidential promotion-panel record table, BP30 authority resolver and BP42 audited session reader; it creates no second promotion/review/personnel ledger.
- It was exercised only in the disposable PKG-001 PostgreSQL workflow.
- The workflow transaction/database is disposable; test fixtures are rolled back.
- No production migration identifier was applied and no production schema version changed.
- No production backup or recovery point was created or restored.
- If a future authorised production deployment is considered, BP44 must first approve a source-hash-bound change record, exact migration order, expected row impact, backup/recovery point and a forward-fix/compensating migration. Immutable career/verification/decision records must not be deleted or rewritten.
- The additive guard's future production rollback path is a BP44-approved forward corrective migration or controlled trigger replacement; do not edit already-applied migration history.

## 7. Release decision

**All BP07 release criteria passed.** The integrated PKG-001 SQL acceptance and fast-feedback suites both succeeded. No open BP07 criterion remains. The only operational exclusion is production deployment: no Neon migration, import, upload or production data write is included in this release.

## 8. BP44 approval and release record

- Change request: `CR-BP07-2026-12-09-001`
- Change class: `code` (no canon, population, geography, player-agency, security or production-database change)
- Requesting authority: `npc-director:governance`
- Independent NPC reviewer: `npc:bp44-release-reviewer-01`
- BP44 NPC approver: `npc:bp44-release-approver-01`
- Decision: `BP44-DEC-BP07-RELEASE-2026-12-09-001`
- Approved source commit: `1f2598ead5ea9841ddb850ee626d7e6d49c3c131`
- Approved BP07 specification blob: `54f96185045e5031f19e13f4a5309382083a83eb`
- Impact review: BP05, BP06, BP08, BP09, BP30, BP32, BP41, BP42 and BP44 interfaces; all relevant acceptance evidence is linked above.
- Approval scope: BP07 implementation, tests and criterion evidence only; excludes all production Neon operations.
- Release reference: `main@1f2598ead5ea9841ddb850ee626d7e6d49c3c131`
- Release status: **RELEASED**.
- Production Neon approval: **not requested and not granted**.

The NPC Director's BP44 release decision is recorded here against the exact source commit and BP07 specification version. This is a software/blueprint release record, not a production database deployment.
