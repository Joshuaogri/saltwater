# BP07 Criterion-to-Evidence Register

**Snapshot:** 2026-12-08  
**Branch:** `main`  
**Source specification:** `docs/blueprint/divisions/BP-07-CAREER-SYSTEM.md`, §43  
**Register method:** the 13 operational acceptance families in §43 have been decomposed into 73 explicit, individually testable criteria. The existing CAREER-001–044 scenario catalogue remains separate and is not used as the denominator.  
**Production boundary:** disposable PostgreSQL and database-free runtime tests only; no production Neon write, migration, import or upload.

## Summary

| Status | Count |
|---|---:|
| Verified | 65 |
| Partial | 0 |
| Not evidenced | 0 |
| **Total normalized criteria** | **73** |

**Verified rate:** 100% (73/73). All §43 criteria are verified against the integrated disposable PostgreSQL and fast-feedback evidence recorded below.

## Criterion register

Evidence references: [CAREER-001–044 scenario traceability](BP07-CAREER-001-044-traceability-2026-12-04.md), [PKG-001 BP07 service-credit E2E run 48172365105](https://github.com/Joshuaogri/saltwater/actions/runs/48172365105), [BP30 review runtime job 147854937932](https://github.com/Joshuaogri/saltwater/actions/runs/48172809531/job/147854937932), [BP07 specification](../blueprint/divisions/BP-07-CAREER-SYSTEM.md).

| Criterion | Required behaviour | Status | Evidence / remaining boundary |
|---|---|---|---|
| BP07-AC-001 | Career entry links to canonical BP06 personnel identity | Verified | CAREER-001; BP06 NPC recruit progression acceptance |
| BP07-AC-002 | Recruit/career episode creation is unique and replay-safe | Verified | CAREER-001/002; duplicate identity rejected |
| BP07-AC-003 | Probation confirmation requires an evidence-backed review | Verified | CAREER-006; proposal 0218 acceptance |
| BP07-AC-004 | Elapsed time alone cannot confirm probation | Verified | CAREER-007; paused/active tick acceptance |
| BP07-AC-005 | Initial substantive rank and post remain distinct | Verified | CAREER-036; rank/post ownership acceptance |
| BP07-AC-006 | Duplicate or overlapping active career/service episodes are rejected or held | Verified | Extended `bp06_service_career_continuity_acceptance.sql` with negative tests for a second active career episode and a second parallel re-entry; PKG-001 run [48179398069](https://github.com/Joshuaogri/saltwater/actions/runs/48179398069), step “Verify BP06 service and career continuity/history”, passed. |
| BP07-AC-007 | Substantive rank transitions are effective-dated | Verified | CAREER-010; manual promotion future-effective acceptance |
| BP07-AC-008 | Rank history is append-only and corrections preserve provenance | Verified | CAREER-038/040; rank-history projection and out-of-order event acceptance |
| BP07-AC-009 | Only one substantive rank is current at an effective tick | Verified | CAREER-010; current-rank reader acceptance |
| BP07-AC-010 | Substantive rank changes use the controlled promotion writer | Verified | CAREER-010; proposal 0238 |
| BP07-AC-011 | Exact promotion decision replay is idempotent | Verified | CAREER-010; PKG-001 manual promotion acceptance |
| BP07-AC-012 | Conflicting promotion replay is rejected | Verified | CAREER-010/034; immutable decision and policy-version lock |
| BP07-AC-013 | Acting appointments have finite, explicit scope | Verified | CAREER-012; proposal 0117 |
| BP07-AC-014 | Acting appointment requires eligibility and authority | Verified | CAREER-012/014; controlled NPC acting-rank acceptance |
| BP07-AC-015 | Incompatible overlapping acting appointments are rejected | Verified | CAREER-014; acting interval conflict acceptance |
| BP07-AC-016 | Acting extension requires fresh authority | Verified | CAREER-014; reused authority/decision rejected |
| BP07-AC-017 | Acting authority expires at the approved end tick | Verified | CAREER-013; current projection acceptance |
| BP07-AC-018 | Acting expiry is recorded as an immutable event | Verified | CAREER-013; expiry-event acceptance |
| BP07-AC-019 | Acting rank never overwrites substantive rank | Verified | CAREER-012/013; independent substantive-rank reader |
| BP07-AC-020 | Eligibility snapshot is bound to a policy version | Verified | CAREER-009/034; proposal 0118 |
| BP07-AC-021 | Eligibility snapshot preserves evidence references and outcomes | Verified | CAREER-009; immutable evidence snapshot |
| BP07-AC-022 | Eligibility snapshot is immutable | Verified | CAREER-009; direct mutation denied |
| BP07-AC-023 | Exact eligibility snapshot replay is idempotent | Verified | CAREER-009; exact replay acceptance |
| BP07-AC-024 | Conflicting eligibility snapshot replay is rejected | Verified | CAREER-009; conflicting replay acceptance |
| BP07-AC-025 | Eligibility assessment alone causes no rank/post/vacancy side effects | Verified | CAREER-009; no-side-effect acceptance |
| BP07-AC-026 | Promotion decision remains bound to the assessed cohort and policy version | Verified | CAREER-034; v1/v2 mismatch rejected |
| BP07-AC-027 | Board composition, quorum, conflict and recusal are fully enforced | Verified | Proposal `0272_bp07_enforced_promotion_board_governance.sql` validates five distinct substantive members, chair rank, balanced expertise, attendance, quorum, pre-access conflict declaration, recusal, no chair casting vote and BP30 authority. Valid five-member proceeding and invalid composition rejection passed in PKG-001 run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370). |
| BP07-AC-028 | Final promotion outcome is explicitly decided by competent authority | Verified | CAREER-008/010; manual Board decision writer |
| BP07-AC-029 | Decision reasons, evidence and provenance are recorded | Verified | CAREER-010; immutable promotion decision record |
| BP07-AC-030 | Unauthorised promotion decisions are rejected | Verified | CAREER-010/034; controlled writer and policy lock |
| BP07-AC-031 | No automatic score, quota or automatic promotion is inferred | Verified | CAREER-008/010; manual decision boundary |
| BP07-AC-032 | Mandatory eligibility gates are distinct from comparative merit | Verified | Eligibility snapshots remain separate from manual Board decisions; Board proceeding requires mandatory gates and independently records published merit criteria, candidate reasons and votes. Manual approval and tied-candidate deferral passed in PKG-001 run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370). |
| BP07-AC-033 | Comparative decision uses only pre-published criteria | Verified | Board guard rejects criteria not published before assessment, requires one policy version and reasoned decisions against every published criterion; comparative tie is deferred without invented scoring or automatic selection. PKG-001 run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370) passed. |
| BP07-AC-034 | No invented scoring or quota is used | Verified | CAREER-008/010; manual Board decision design |
| BP07-AC-035 | Unresolved comparative tie is deferred or resolved under an explicit rule | Verified | Proposal 0270 records a published-criteria tie deferral and blocks approval under the tied eligibility snapshots until a new snapshot; PKG-001 run [48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038), tie-deferral step passed. |
| BP07-AC-036 | A directly affected candidate can request review of a final decision | Verified | Proposal 0270 persists an NPC candidate review against the original promotion decision; PKG-001 run [48174804397](https://github.com/Joshuaogri/saltwater/actions/runs/48174804397), step 65. |
| BP07-AC-037 | Reviewer is an independent NPC outside the original panel and excluded participants | Verified | Proposal 0270 rejects panel-member reviewers and records the independent NPC reviewer; PKG-001 run [48174804397](https://github.com/Joshuaogri/saltwater/actions/runs/48174804397), step 65. |
| BP07-AC-038 | Permitted review grounds and remedies are constrained | Verified | Proposal 0270 persists constrained grounds and review outcomes; substituted outcomes require separate BP30 delegation; PKG-001 run [48174804397](https://github.com/Joshuaogri/saltwater/actions/runs/48174804397), step 65. |
| BP07-AC-039 | A stay is explicit, reasoned, time-limited and never automatic | Verified | Proposal 0270 appends a BP30-authorised stay with an expiry no later than the determination deadline; PKG-001 run [48174804397](https://github.com/Joshuaogri/saltwater/actions/runs/48174804397), step 65. |
| BP07-AC-040 | Review outcome remains linked to original decision and affected owners acknowledge handover | Verified | Proposal 0270 reuses the confidential BP42-protected record ledger and requires acknowledgements from all configured affected owners; six-owner completion passed in PKG-001 run [48174804397](https://github.com/Joshuaogri/saltwater/actions/runs/48174804397), step 65. |
| BP07-AC-041 | Candidate receives confidential notice, reasons and review route | Verified | BP41 issues the in-game notice, confirms delivery and separately records recipient acknowledgement; the BP30/BP42 review record stores the notification ID and delivery receipt reference. Fast-feedback job [147870947892](https://github.com/Joshuaogri/saltwater/actions/runs/48177394003/job/147870947892) and PKG-001 run [48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038) passed. |
| BP07-AC-042 | Promotion conditions and authority are revalidated before effective tick | Verified | CAREER-010; controlled future-effective rank transition |
| BP07-AC-043 | Paused simulation time blocks career progression | Verified | CAREER-005/033; BP37 pause acceptance |
| BP07-AC-044 | Rank transition uses controlled append-only history | Verified | CAREER-010; proposal 0238 and rank-assignment history |
| BP07-AC-045 | Post appointment is separate from rank promotion and requires vacancy | Verified | CAREER-008/010; occupied-post rejection |
| BP07-AC-046 | Promotion and appointment replay cannot duplicate state | Verified | CAREER-010/011; exact replay acceptance |
| BP07-AC-047 | Evidence uses authoritative source-owner references | Verified | CAREER-017/018/039; BP31/BP32 evidence links |
| BP07-AC-048 | Only final/verified outcomes affect formal eligibility evidence | Verified | CAREER-017/018; BP31 final outcome and overturn integration |
| BP07-AC-049 | Contextual fairness and material evidence are handled consistently | Verified | Board proceeding requires candidate notice, representation opportunity, recorded response, verified/final/relevant/permitted evidence and exclusion of protected or irrelevant personal data; independent review, stay and remittal paths passed in PKG-001 run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370). |
| BP07-AC-050 | Qualification expiry/revocation blocks affected appointments | Verified | CAREER-015; BP32 live-tick qualification gate |
| BP07-AC-051 | BP07 does not duplicate BP31/BP32 source ledgers | Verified | CAREER-017/018/039; source-owner references and protected readers |
| BP07-AC-052 | Readiness signals do not themselves promote or reserve vacancies | Verified | CAREER-009/010; snapshot no-side-effect and separate vacancy gate |
| BP07-AC-053 | Lateral movement preserves substantive rank | Verified | CAREER-011/041; controlled post transfer |
| BP07-AC-054 | Specialist and temporary assignments remain separate from substantive rank | Verified | CAREER-012/041; acting and lateral assignment boundaries |
| BP07-AC-055 | Prior service credit requires independent verification and BP30 approval | Verified | SW-POL-001; proposal 0269; positive NPC credit and BP30 approval acceptance, run 48172365105 |
| BP07-AC-056 | Overlapping/conflicting credit decisions cannot yield a resolved service projection | Verified | Proposal 0054 conflict view; E2E overlapping credit/exclusion acceptance; existing service-year reader fails closed |
| BP07-AC-057 | Career closure requires authoritative BP06 terminal service event | Verified | CAREER-029/031; proposal 0235 |
| BP07-AC-058 | Open review/stay is considered before irreversible career closure | Verified | Proposal 0270 blocks career-episode closure while a linked review is filed, stayed or awaiting owner acknowledgements; PKG-001 run [48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038), durable review step passed. |
| BP07-AC-059 | Closure preserves immutable career and service history | Verified | CAREER-029/031; closure and death acceptance |
| BP07-AC-060 | Closure/re-entry sends required dependent-owner referrals | Verified | Closure and re-entry create six distinct durable owner referrals; BP09 unknown delivery is reconciled before retry, all six owner NPCs acknowledge, and replay is idempotent. PKG-001 run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370) passed. |
| BP07-AC-061 | Re-entry creates a linked episode without automatic rank/post/service restoration | Verified | CAREER-030/043; proposal 0235 and re-entry acceptance |
| BP07-AC-062 | Role-based access protects career and decision writers | Verified | CAREER-004/039; BP42 session reader and restricted panel records |
| BP07-AC-063 | Confidential panel and candidate evidence is access-controlled | Verified | CAREER-039; proposal 0237 and BP42 audit reader |
| BP07-AC-064 | Corrections append linked reversals/replacements rather than overwrite history | Verified | CAREER-027/028; service-credit ledger and reversal acceptance |
| BP07-AC-065 | Privileged panel reads are audited | Verified | CAREER-039; allowed/denied access audit acceptance |
| BP07-AC-066 | BP05/BP06/BP08/BP32/BP42 ownership boundaries are enforced end to end | Verified | The integrated compatibility acceptance checks canonical upstream interfaces and rejects direct writes across source-owner boundaries; durable owner handovers and BP44 review acknowledgement also passed in PKG-001 run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370). |
| BP07-AC-067 | Event replay/idempotency prevents duplicate career effects | Verified | CAREER-010/011/029/030; exact replay tests |
| BP07-AC-068 | Partial-failure handovers reconcile without silently losing or duplicating effects | Verified | Durable outbox acceptance covers unknown provider outcome, blocked premature retry, reconciliation, successful retry, duplicate replay, six owner acknowledgements and re-entry referrals. PKG-001 run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370) passed. |
| BP07-AC-069 | Cross-blueprint schema/version compatibility is explicitly checked | Verified | `runtime/bp07_dependency_contracts.py` pins the BP05/BP06/BP08/BP09/BP30/BP32/BP41/BP42/BP44 source/interface matrix and fails closed on missing, unknown or changed versions. Unit and disposable PostgreSQL compatibility acceptance passed in fast-feedback [48187262447](https://github.com/Joshuaogri/saltwater/actions/runs/48187262447) and PKG-001 [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370). |
| BP07-AC-070 | Institutional actors are NPCs controlled by the NPC Director | Verified | BP07/BP30 runtime model; no per-NPC authenticated player principal |
| BP07-AC-071 | No additional human-player accounts are created for officers or reviewers | Verified | CAREER-004; NPC career and BP42 access boundary |
| BP07-AC-072 | Player agency is limited to the single player's own permitted career choices | Verified | CAREER-032; authenticated player decline command |
| BP07-AC-073 | NPC career progression stops while simulation time is paused | Verified | CAREER-005/033; BP37 pause acceptance |

## Release interpretation

**2026-12-09 completion update:** All 73/73 criteria are Verified (100%). The final integrated PKG-001 disposable PostgreSQL run [48187262370](https://github.com/Joshuaogri/saltwater/actions/runs/48187262370) passed the complete SQL chain, including Board governance, manual promotion, comparative tie deferral, durable closure/re-entry handovers, promotion-review persistence, independent service-credit controls and dependency compatibility. Fast-feedback run [48187262447](https://github.com/Joshuaogri/saltwater/actions/runs/48187262447) passed. No production Neon write was made.

- The 44-scenario catalogue remains 44/44 Verified for its recorded scenario boundaries; this does not override the 73 normalized criterion results above.
- The service-credit database writer and negative-path E2E now pass in disposable PostgreSQL. At tick zero, expiry is verified at the future BP37 tick; the current PKG-001 fixture advances the tick before this test, so the expired decision is also rejected by the actual writer.
- BP30 promotion review now has durable filing, stay, determination and owner acknowledgements in the existing confidential BP42-protected panel-record ledger. PKG-001 run [48174804397](https://github.com/Joshuaogri/saltwater/actions/runs/48174804397), step 65, passed the positive and negative review paths; AC-036–040 are Verified. The separate notice-delivery/acknowledgement channel and transactional cross-owner outbox remain Partial.
- BP07 is not release-ready while 17 criteria remain Partial and AC-035 is Not evidenced.
- No production Neon operation was performed.
