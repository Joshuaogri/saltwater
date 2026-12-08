# BP07 Release Candidate Manifest — RC-BP07-2026-12-08-01

**Status:** NOT RELEASED — disposable QA evidence package only  
**Prepared:** 2026-12-08  
**Branch:** `main`  
**Source commit:** `69c85b708df9e29aaeab689b4b732da4863cf192`  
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

The normalized §43 register contains 73 criteria:
- 65 Verified
- 8 Partial
- 0 Not evidenced

Verified rate: 89.0%. This is not a release pass. The 44 CAREER scenarios remain a separate scenario catalogue and are not substituted for the criterion denominator.

Register: [BP07 criterion-to-evidence register](BP07-criterion-evidence-register-2026-12-08.md).

## 3. Verification evidence

| Evidence | Result | Scope |
|---|---|---|
| [PKG-001 disposable PostgreSQL run 48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038) | **Success** | Passed valid credit, missing/revoked/expired BP30 rejection, verifier/proposer/approver/subject separation, self-approval rejection, overlapping credit/exclusion conflict detection, comparative tie deferral, durable review/stay/determination, six-owner handover, immutable history and review-gated career closure. |
| [PKG-001 disposable PostgreSQL run 48179398069](https://github.com/Joshuaogri/saltwater/actions/runs/48179398069) | **In progress at manifest update; BP06 service/career continuity step passed** | Added negative proof that a second active career episode and a second parallel re-entry cannot be created for the same NPC. Do not count full PKG-001 as passed until the run completes. |
| [BP30 fast-feedback governance job 147854937932](https://github.com/Joshuaogri/saltwater/actions/runs/48172809531/job/147854937932) | **Success** | Tested NPC-only review filing, notice reference, deadline checks, reviewer independence, permitted grounds/remedies, explicit stay, determination window, and BP05/BP06/BP08/BP32/BP42/BP44 handover acknowledgements. |
| [BP30/BP41 fast-feedback job 147870947892](https://github.com/Joshuaogri/saltwater/actions/runs/48177394003/job/147870947892) | **Success** | Tested confirmed in-game review notice delivery before filing, recipient acknowledgement, owner notifications and idempotent replay. |
| [BP44/quality fast-feedback job](https://github.com/Joshuaogri/saltwater/actions/runs/48172809531) | **Success** | Existing quality/change-control regression group passed. |
| [BP07 44-scenario traceability](BP07-CAREER-001-044-traceability-2026-12-04.md) | **44/44 scenario rows verified** | Scenario evidence only; not the criterion denominator. |

The BP07 SQL acceptance runs in a disposable PostgreSQL service. Its test transactions roll back all synthetic credit decisions, verification records, promotion review events, tie fixtures and governance authority records.

## 4. NPC operational procedure

- NPC Director routes an affected NPC candidate's review and appoints an independent NPC reviewer.
- A player may request review only of the player's own decision; NPC Director cannot file in place of the player.
- Filing deadline is 10 in-game calendar days after delivered notice; BP37 provides the absolute tick.
- Determination target is 15 in-game calendar days after filing.
- Filing does not automatically stay a promotion. A reasoned, authorised stay has an explicit expiry.
- Permitted outcomes are uphold, correct a record/process error, remit to a newly constituted Board, or substitute only with explicit BP30 delegation.
- The review runtime never directly changes rank, post, qualification, unit membership or access records.
- Affected BP05/BP06/BP08/BP32/BP42/BP44 owners must acknowledge the linked handover before the runtime case closes.

**Integration boundary:** BP30 review filing, stay, determination and owner acknowledgements are durable in the existing confidential BP42-protected panel-record ledger. BP41 delivers in-game notices and records recipient acknowledgement separately from delivery; notification IDs and delivery receipt references are stored in the review record. The BP41 provider receipt itself remains in-memory, and a transactional delivery-to-review/cross-owner outbox remains Partial. The durable BP07 review record stores the BP41 notification ID and delivery receipt reference. The compact Python runtime is an in-memory game interface; the database acceptance is disposable QA only.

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

The BP30 review ledger persists six-owner acknowledgements. BP41 notifications are idempotent in-game; durable provider receipts and a transactional retry/reconciliation outbox remain open.

## 6. Migration and rollback record

- Proposal `0269` is additive and depends on the existing BP06 service engagement, BP07 ledger, BP30 governance records and runtime tick.
- Proposal `0270` is additive and reuses the existing BP07 confidential promotion-panel record table, BP30 authority resolver and BP42 audited session reader; it creates no second promotion/review/personnel ledger.
- It was exercised only in the disposable PKG-001 PostgreSQL workflow.
- The workflow transaction/database is disposable; test fixtures are rolled back.
- No production migration identifier was applied and no production schema version changed.
- No production backup or recovery point was created or restored.
- If a future authorised production deployment is considered, BP44 must first approve a source-hash-bound change record, exact migration order, expected row impact, backup/recovery point and a forward-fix/compensating migration. Immutable career/verification/decision records must not be deleted or rewritten.
- The additive guard's future production rollback path is a BP44-approved forward corrective migration or controlled trigger replacement; do not edit already-applied migration history.

## 7. Release blockers

This candidate is **not releasable** while:
1. 8 criteria remain Partial; no criterion in the current 73-criterion register is Not evidenced.
2. Durable BP41 provider-receipt persistence and an atomic delivery-to-review/cross-owner outbox remain open; in-game delivery/acknowledgement references and six-owner acknowledgements are recorded.
3. Review/stay state is integrated with the career-closure gate: proposal 0270 blocks closure while a review, stay or required owner handover remains open. The broader BP08/BP09/BP32/BP42 closure-referral reconciliation remains Partial.
4. Full Board composition/quorum/recusal and comparative-selection acceptance remain partial.
5. Full BP07 dependency compatibility and partial-failure reconciliation are not complete.
6. BP44 release approval and a durable release record have not been recorded.

## 8. Approval

- BP07 technical evidence: recorded above.
- BP44 change-control review: pending.
- BP44 release approval: not granted.
- Production Neon approval: not requested and not granted.
- Release status: **NOT RELEASED**.

This manifest is a traceable QA/release-candidate record, not a claim that BP07 is complete or deployed.
