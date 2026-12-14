# BP18 — streamlined criterion evidence register

**Branch:** `main`  
**Formal denominator:** 12 criteria (BP17–BP44 streamlined catalogue)  
**Disposition:** **12/12 VERIFIED FOR BP18 SCOPE**  
**Implementation rule:** retain existing working code; use existing owner interfaces; do not add new mechanisms or expand the catalogue.

| Criterion | Result | Existing implementation and passing evidence |
|---|---|---|
| BP18-AT-01 Person identity | PASS | BP03 canonical-person/unresolved references; exact-source PostgreSQL lookup binds only an existing BP03 row and fails closed without creating a person. PKG-001 run `48438132800`, step 127. |
| BP18-AT-02 Role separation | PASS | Controlled POI/suspect/accused/adjudicated-offender vocabulary and separate case-specific role records; focused regressions 01–02, 07–08. |
| BP18-AT-03 Evidence-based basis | PASS | Required source references, documented basis, confidence, limitations and scope; association/protected-trait-only basis rejected; focused regression 03. |
| BP18-AT-04 Status transitions | PASS | Validated, chronological, append-only role transitions and correction events; focused regressions 04, 11–12; durable correction replay in PKG-001 run `48438132800`, step 127. |
| BP18-AT-05 Alternative explanations | PASS | Contradictory/exculpatory alternatives append without overwriting the original basis; BP38 successor version and replay verified in PKG-001 run `48438132800`, step 127. |
| BP18-AT-06 Identity resolution | PASS | Exact-source BP03 binding; unresolved identities remain separate and are never auto-merged; wrong-source/no-match paths fail closed. PKG-001 run `48438132800`, step 127; focused regressions 06, 17–18. Alias matching and identity reconciliation remain BP03-owned. |
| BP18-AT-07 Cross-case separation | PASS | Same BP03 person can have separate BP18 records in two cases without duplication or status propagation; PKG-001 run `48438132800`, step 127. |
| BP18-AT-08 Investigative and legal boundaries | PASS | BP18 references case/person and links only matching BP27-authorised charges and actual final BP28 verdicts; wrong-person/case/charge links rejected. PKG-001 run `48438132800`, step 127. BP16/BP19/BP25 retain their existing workflow ownership. |
| BP18-AT-09 Disclosure and access | PASS | Case-scoped allow-list view, restricted-record denial and BP42 per-field default-deny/deny-overrides behaviour; focused regressions 09, 13, 16 and PKG-001 run `48438132800`, step 127. BP40/BP41/BP42 retain application-wide output enforcement. |
| BP18-AT-10 No hidden-truth leakage | PASS | BP18 views contain no generator truth, culprit ranking or hidden-relevance fields; BP42 exact player-only `bingo` and NPC reveal denial gate passed in PKG-001 run `48438132800`, step 127. |
| BP18-AT-11 Audit and persistence | PASS | BP38 typed PostgreSQL records, append-only corrections, idempotent replay, BP39 checkpoint count/digest/version-chain validation and physical disposable PostgreSQL backup/restore passed in PKG-001 run `48438132800`, step 127. |
| BP18-AT-12 Evidence | PASS | 18 focused BP18 regressions; fast-feedback run `48438132838` passed; disposable PostgreSQL run `48438132800` passed, including six BP18 integration tests and restore checks. |

## Completion decision

**BP18: VERIFIED — 12/12 criteria for the compact single-player game scope.**

This closes BP18 without introducing new features, criteria, services, approval layers or production database changes. Responsibilities explicitly assigned to BP03, BP16, BP19, BP25, BP27, BP28, BP38, BP39, BP40, BP41, BP42 and BP43 remain with those blueprints; BP18 consumes their existing references and interfaces rather than rebuilding them.

**Neon:** no production write, migration, seed or import performed.
